import CryptoKit
import Foundation

enum APIError: LocalizedError {
    case notConfigured
    case invalidURL
    case http(status: Int, code: String?)
    case rateLimited(retryAfter: TimeInterval?)
    case transport(Error)
    case decoding(Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "API URL, token, and user ID must be set in Settings."
        case .invalidURL:
            return "The API URL is not valid."
        case let .http(status, code):
            if let code, !code.isEmpty {
                return "Server error (\(status)): \(code)"
            }
            return "Server returned status \(status)."
        case let .rateLimited(retryAfter):
            guard let retryAfter, retryAfter > 0 else {
                return "The server is rate-limiting uploads. Sync will resume shortly."
            }
            let minutes = max(1, Int((retryAfter / 60).rounded(.up)))
            return "The server is rate-limiting uploads. Try again in about \(minutes) min."
        case let .transport(error):
            return error.localizedDescription
        case .decoding:
            return "The server response could not be read."
        }
    }
}

/// Result of a conditional read: a new body (with its `ETag`) or a 304.
enum Fetch<T> {
    case fresh(T, etag: String?)
    case notModified
}

/// The device's local calendar day and UTC offset at one instant. A read sends
/// both, so a request asks about the day it started on even if it lands after
/// midnight or a time zone change.
struct LocalDay: Hashable {
    let date: String
    let utcOffsetMinutes: Int

    static func current(now: Date = Date()) -> LocalDay {
        LocalDay(date: APIClient.deviceLocalDate(now: now), utcOffsetMinutes: APIClient.tzOffsetMinutes(now: now))
    }
}

protocol ReadAPI {
    func today(on day: LocalDay, etag: String?) async throws -> Fetch<TodayDTO>
    func body(days: Int, on day: LocalDay, etag: String?) async throws -> Fetch<BodyResponse>
    func sleep(days: Int, on day: LocalDay, etag: String?) async throws -> Fetch<SleepDetailResponse>
    func train(days: Int, on day: LocalDay, etag: String?) async throws -> Fetch<TrainResponse>
    func history(days: Int, on day: LocalDay, etag: String?) async throws -> Fetch<ReadinessHistoryResponse>
}

/// Planned sessions on the Train tab.
protocol PlanAPI {
    func plans(from: String, to: String) async throws -> [PlannedSessionDTO]
    func createPlan(_ plan: NewPlan) async throws -> PlannedSessionDTO
    func updatePlan(id: String, _ patch: PlanPatch) async throws -> PlannedSessionDTO
    func deletePlan(id: String) async throws
}

/// Thin async client for the Readiness Coach API. All `/v1` routes require a
/// bearer token; the deterministic decision is owned by the backend.
struct APIClient {
    let baseURL: URL
    let token: String
    let userId: String
    let session: URLSession

    init(baseURL: URL, token: String, userId: String, session: URLSession = APIClient.liveSession) {
        self.baseURL = baseURL
        self.token = token
        self.userId = userId
        self.session = session
    }

    /// Which server, account, and credential a client calls with. The token is
    /// kept only as a SHA-256 digest, so an identity can be compared and passed
    /// around without carrying the secret.
    struct Identity: Hashable {
        let baseURL: URL
        let userId: String
        let tokenDigest: Data
    }

    var identity: Identity {
        Identity(baseURL: baseURL, userId: userId, tokenDigest: Data(SHA256.hash(data: Data(token.utf8))))
    }

    /// `.apiUnauthorized` user-info key for the `Identity` whose request got the 401.
    static let identityKey = "identity"

    private static let decoder = JSONDecoder()
    private static let encoder = JSONEncoder()
    static let readTimeout: TimeInterval = 15
    private static let writeTimeout: TimeInterval = 60
    static let liveSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = readTimeout
        config.timeoutIntervalForResource = 300
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    // MARK: Reads

    func today(on day: LocalDay = .current(), etag: String?) async throws -> Fetch<TodayDTO> {
        try await read("v1/today", query: dateQuery(day), etag: etag)
    }

    func body(days: Int, on day: LocalDay = .current(), etag: String?) async throws -> Fetch<BodyResponse> {
        try await read("v1/body", query: daysQuery(days, day), etag: etag)
    }

    func sleep(days: Int, on day: LocalDay = .current(), etag: String?) async throws -> Fetch<SleepDetailResponse> {
        try await read("v1/sleep", query: daysQuery(days, day), etag: etag)
    }

    func train(days: Int, on day: LocalDay = .current(), etag: String?) async throws -> Fetch<TrainResponse> {
        try await read("v1/train", query: daysQuery(days, day), etag: etag)
    }

    func history(days: Int, on day: LocalDay = .current(), etag: String?) async throws -> Fetch<ReadinessHistoryResponse> {
        try await read("v1/history", query: daysQuery(days, day), etag: etag)
    }

    // MARK: Writes

    /// 5,000 samples is roughly 600KB of JSON -- comfortably inside the 50MB
    /// the server allows on /v1/sync, and five times fewer round trips than the
    /// old 1,000. A first sync after reinstall is round-trip bound, not
    /// bandwidth bound, so this is what makes it finish in minutes not hours.
    private static let syncChunkSize = 5_000
    private static let syncRequestTimeout: TimeInterval = 120
    /// Cool-offs shorter than this are worth waiting out inline. A longer one
    /// means the rate-limit window is exhausted, so stop and resume next sync
    /// rather than sitting in the foreground for minutes.
    private static let maxInlineRateLimitWait: TimeInterval = 30

    /// Splits a Health payload into requests small enough to retry cheaply
    /// and sparse enough to stay under the `/v1` rate limit.
    ///
    /// Samples go out oldest-first so a partial upload is resumable: once a chunk
    /// is accepted, everything at or before its last `startAt` is stored. Workouts
    /// ride the first request so they are never stranded behind samples that
    /// failed to send — the resume watermark advances past them either way.
    func syncChunks(_ payload: SyncPayload) -> [SyncPayload] {
        guard !payload.isEmpty else { return [] }
        // DateFormatting.iso emits fixed-width UTC, so lexical order is time order.
        let ordered = payload.samples.sorted { $0.startAt < $1.startAt }
        let groups = ordered.chunked(into: Self.syncChunkSize)
        guard !groups.isEmpty else {
            return [SyncPayload(userId: payload.userId, samples: [], workouts: payload.workouts)]
        }
        return groups.enumerated().map { index, samples in
            SyncPayload(
                userId: payload.userId,
                samples: samples,
                workouts: index == 0 ? payload.workouts : []
            )
        }
    }

    /// Sends one chunk, riding out a brief rate-limit
    /// cool-off. Anything longer is thrown so the caller can bank its progress.
    func syncChunk(_ payload: SyncPayload) async throws -> SyncResult {
        do {
            return try await postSync(payload)
        } catch let APIError.rateLimited(retryAfter) {
            guard let retryAfter, retryAfter <= Self.maxInlineRateLimitWait else {
                throw APIError.rateLimited(retryAfter: retryAfter)
            }
            try await Task.sleep(nanoseconds: UInt64(max(0, retryAfter) * 1_000_000_000))
            return try await postSync(payload)
        }
    }

    private func postSync(_ payload: SyncPayload) async throws -> SyncResult {
        let (data, _) = try await withTransportRetry {
            try await requestData(
                path: "v1/sync",
                method: "POST",
                query: [],
                body: payload,
                timeout: Self.syncRequestTimeout
            )
        }
        return try decode(data)
    }

    func ask(question: String, date: String? = nil, history: [CoachTurnDTO] = []) async throws -> AskResponse {
        let body = AskRequest(
            userId: userId, question: question, date: date ?? Self.deviceLocalDate(),
            history: history.isEmpty ? nil : history
        )
        return try await send("v1/coach/ask", method: "POST", body: body)
    }

    /// Exchanges an Apple identity token for a backend session. This endpoint
    /// deliberately has no bearer because it creates the bearer session.
    func signInWithApple(
        identityToken: String,
        fullName: String?,
        claimUserId: String?,
        claimToken: String?
    ) async throws -> AuthResponse {
        let body = AppleAuthRequest(
            identityToken: identityToken,
            fullName: fullName,
            claimUserId: claimUserId,
            claimToken: claimToken
        )
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/auth/apple"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Self.encoder.encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.http(status: -1, code: nil)
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw APIError.http(status: http.statusCode, code: Self.errorCode(from: data))
        }
        return try decode(data)
    }

    /// Verifies the base URL + token reach a working backend for this user.
    func testConnection() async throws {
        // /health needs no auth but confirms the origin.
        var health = URLRequest(url: baseURL.appendingPathComponent("health"))
        health.timeoutInterval = 8
        _ = try await session.data(for: health)
        // Today confirms the token is accepted. A brand-new user that hasn't
        // synced yet legitimately has no Today (404 user_not_found) — that still
        // proves the URL + token are correct, so count it as a successful test.
        do {
            _ = try await today(etag: nil)
        } catch APIError.http(status: 404, code: "user_not_found") {
            return
        }
    }

    // MARK: Planned sessions

    func plans(from: String, to: String) async throws -> [PlannedSessionDTO] {
        let (data, _) = try await withTransportRetry {
            try await requestData(
                path: "v1/plans", method: "GET",
                query: [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to)],
                body: Optional<SyncPayload>.none, timeout: Self.readTimeout
            )
        }
        let response: PlansResponse = try decode(data)
        return response.data
    }

    func createPlan(_ plan: NewPlan) async throws -> PlannedSessionDTO {
        try await send("v1/plans", method: "POST", body: plan)
    }

    func updatePlan(id: String, _ patch: PlanPatch) async throws -> PlannedSessionDTO {
        let segment = try Self.pathSegment(id)
        return try await send("v1/plans/\(segment)", method: "PATCH", body: patch)
    }

    func deletePlan(id: String) async throws {
        let segment = try Self.pathSegment(id)
        _ = try await requestData(
            path: "v1/plans/\(segment)", method: "DELETE", query: [], body: Optional<SyncPayload>.none
        )
    }

    /// Server ids are cuids. An id with anything outside the URL-safe set is
    /// refused, so it can't add path segments. The URL is not escaped here,
    /// because `appendingPathComponent` escapes it again.
    static func pathSegment(_ id: String) throws -> String {
        guard !id.isEmpty, id != ".", id != "..",
              id.unicodeScalars.allSatisfy(Self.idCharacters.contains)
        else { throw APIError.invalidURL }
        return id
    }

    private static let idCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~"
    )

    /// Deletes the user and all associated health data (GDPR-style erase).
    func deleteAccount() async throws {
        _ = try await requestData(path: "v1/user", method: "DELETE", query: [], body: Optional<SyncPayload>.none)
    }

    // MARK: - Internals

    private func dateQuery(_ day: LocalDay) -> [URLQueryItem] {
        [
            URLQueryItem(name: "date", value: day.date),
            URLQueryItem(name: "tz", value: String(day.utcOffsetMinutes)),
        ]
    }

    /// The device's UTC offset in minutes (local − UTC; EDT = −240). The server
    /// anchors each night's noon-to-noon window in this offset so a late wake-up
    /// isn't split across day buckets regardless of the server's own timezone.
    static func tzOffsetMinutes(now: Date = Date()) -> Int {
        TimeZone.current.secondsFromGMT(for: now) / 60
    }

    /// The device's current calendar day (user's local timezone) as YYYY-MM-DD.
    /// The server otherwise defaults "today" to its own UTC date, which rolls a
    /// day ahead in the evening for users west of UTC — scoring a night that
    /// hasn't happened yet (e.g. showing 0.9h of sleep at 11pm). Sending the
    /// device's local day keeps "today" aligned with the user's actual day.
    static func deviceLocalDate(now: Date = Date()) -> String {
        localDateFormatter.timeZone = TimeZone.current
        return localDateFormatter.string(from: now)
    }

    private static let localDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func daysQuery(_ days: Int, _ day: LocalDay) -> [URLQueryItem] {
        [URLQueryItem(name: "days", value: String(days))] + dateQuery(day)
    }

    /// Conditional GET. The ETag goes back verbatim in `If-None-Match`; a 304
    /// has no body so it maps to `.notModified`.
    private func read<T: Decodable>(_ path: String, query: [URLQueryItem], etag: String?) async throws -> Fetch<T> {
        let (data, http) = try await withTransportRetry {
            try await requestData(
                path: path, method: "GET", query: query, body: Optional<SyncPayload>.none,
                timeout: Self.readTimeout, ifNoneMatch: etag
            )
        }
        if http.statusCode == 304 { return .notModified }
        return .fresh(try decode(data), etag: http.value(forHTTPHeaderField: "ETag"))
    }

    /// One immediate retry, only for transport failures (no sleep, no wake-up ping).
    private func withTransportRetry<R>(_ work: () async throws -> R) async throws -> R {
        do {
            return try await work()
        } catch let APIError.transport(error) {
            // A cancelled load (tab switch, refresh superseded) must not fire a second request.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError { throw APIError.transport(error) }
            return try await work()
        }
    }

    private func send<Body: Encodable, T: Decodable>(_ path: String, method: String, body: Body) async throws -> T {
        let (data, _) = try await requestData(path: path, method: method, query: [], body: body)
        return try decode(data)
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error)
        }
    }

    private func requestData<Body: Encodable>(
        path: String,
        method: String,
        query: [URLQueryItem],
        body: Body?,
        timeout: TimeInterval? = nil,
        ifNoneMatch: String? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )
        var items = query
        // userId travels as a query param on reads/deletes; POST bodies carry it too.
        items.append(URLQueryItem(name: "userId", value: userId))
        components?.queryItems = items
        guard let url = components?.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout ?? Self.writeTimeout
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method == "GET" { request.cachePolicy = .reloadIgnoringLocalCacheData }
        if let ifNoneMatch { request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try Self.encoder.encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.http(status: -1, code: nil)
        }
        if http.statusCode == 304, ifNoneMatch != nil { return (data, http) }
        guard (200 ..< 300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                NotificationCenter.default.post(name: .apiUnauthorized, object: nil, userInfo: [Self.identityKey: identity])
            }
            if http.statusCode == 429 {
                throw APIError.rateLimited(retryAfter: Self.retryAfterSeconds(http))
            }
            throw APIError.http(status: http.statusCode, code: Self.errorCode(from: data))
        }
        return (data, http)
    }

    /// `Retry-After` is either a delta in seconds or an HTTP date. express-rate-limit
    /// sends seconds; parse both so a proxy in front of it can't confuse us.
    private static func retryAfterSeconds(_ response: HTTPURLResponse) -> TimeInterval? {
        guard
            let raw = response.value(forHTTPHeaderField: "Retry-After")?
                .trimmingCharacters(in: .whitespaces),
            !raw.isEmpty
        else { return nil }
        if let seconds = TimeInterval(raw) { return max(0, seconds) }
        guard let date = httpDateFormatter.date(from: raw) else { return nil }
        return max(0, date.timeIntervalSinceNow)
    }

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter
    }()

    /// Pulls the `error` field from a JSON error body when present.
    private static func errorCode(from data: Data) -> String? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        if let string = object["error"] as? String { return string }
        return nil
    }
}

extension APIClient: ReadAPI {}
extension APIClient: PlanAPI {}

extension Notification.Name {
    /// Posted when an authenticated /v1 call returns 401 (session expired/invalid),
    /// with the request's `APIClient.Identity` under `APIClient.identityKey`.
    static let apiUnauthorized = Notification.Name("apiUnauthorized")
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return isEmpty ? [] : [self] }
        var chunks: [[Element]] = []
        chunks.reserveCapacity((count + size - 1) / size)
        var start = startIndex
        while start < endIndex {
            let end = index(start, offsetBy: size, limitedBy: endIndex) ?? endIndex
            chunks.append(Array(self[start ..< end]))
            start = end
        }
        return chunks
    }
}
