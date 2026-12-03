import XCTest
@testable import ReadinessCoach

/// A plans API whose replies the test controls: each call can wait on a gate
/// and fail on demand.
private final class FakePlanAPI: PlanAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var _stored: [PlannedSessionDTO]
    private var _fail = false
    private var _hold = false
    private var _gate: CheckedContinuation<Void, Never>?
    private var _patches: [PlanPatch] = []
    private var _deleted: [String] = []

    init(_ plans: [PlannedSessionDTO]) { _stored = plans }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    var fail: Bool { get { locked { _fail } } set { locked { _fail = newValue } } }
    var hold: Bool { get { locked { _hold } } set { locked { _hold = newValue } } }
    var isWaiting: Bool { locked { _gate != nil } }
    var patches: [PlanPatch] { locked { _patches } }
    var deleted: [String] { locked { _deleted } }

    func release() {
        let gate = locked { () -> CheckedContinuation<Void, Never>? in
            defer { _gate = nil }
            return _gate
        }
        gate?.resume()
    }

    private func pass() async throws {
        if hold { await withCheckedContinuation { gate in locked { _gate = gate } } }
        if fail { throw APIError.http(status: 500, code: nil) }
    }

    func plans(from: String, to: String) async throws -> [PlannedSessionDTO] {
        try await pass()
        return locked { _stored.filter { $0.date >= from && $0.date <= to } }
    }

    func createPlan(_ plan: NewPlan) async throws -> PlannedSessionDTO {
        try await pass()
        let created = PlannedSessionDTO(id: "new", date: plan.date, title: plan.title, minutes: plan.minutes,
                                        effort: plan.effort, movedFrom: nil, kept: false)
        locked { _stored.append(created) }
        return created
    }

    func updatePlan(id: String, _ patch: PlanPatch) async throws -> PlannedSessionDTO {
        locked { _patches.append(patch) }
        try await pass()
        let saved = locked { () -> PlannedSessionDTO? in
            guard let index = _stored.firstIndex(where: { $0.id == id }) else { return nil }
            _stored[index] = patch.applied(to: _stored[index])
            return _stored[index]
        }
        guard let saved else { throw APIError.http(status: 404, code: nil) }
        return saved
    }

    func deletePlan(id: String) async throws {
        locked { _deleted.append(id) }
        try await pass()
        locked { _stored.removeAll { $0.id == id } }
    }
}

private func plan(_ id: String, _ date: String, _ effort: PlanEffort = .hard, minutes: Int = 50,
                  title: String = "Intervals", movedFrom: String? = nil, kept: Bool = false) -> PlannedSessionDTO {
    PlannedSessionDTO(id: id, date: date, title: title, minutes: minutes, effort: effort, movedFrom: movedFrom, kept: kept)
}

private func today(_ readiness: Double = 58, _ decision: Decision = .maintain, date: String = "2026-11-14") -> TodayDTO {
    let pillar = PillarScore(score: 70, drivers: [])
    return TodayDTO(
        date: date, readiness: readiness, decision: decision, calibrating: false,
        pillars: Pillars(sleep: pillar, recovery: pillar, load: pillar),
        overridesApplied: [], confidence: "high", missing: [], sleepPending: nil,
        advisor: AdvisorNote(decision: decision, why: [], prescription: "", ifIgnored: "", source: "template")
    )
}

final class PosterTrainTests: XCTestCase {
    private let day = "2026-11-14" // a Saturday

    // MARK: Patch

    func testPatchSendsOnlyItsFieldsAndAnExplicitNullToClearAMove() throws {
        func json(_ patch: PlanPatch) throws -> [String: Any] {
            let data = try JSONEncoder().encode(patch)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let move = try json(PlanPatch(date: "2026-11-15", movedFrom: day, kept: false))
        XCTAssertEqual(move["date"] as? String, "2026-11-15")
        XCTAssertEqual(move["movedFrom"] as? String, day)
        XCTAssertEqual(move["kept"] as? Bool, false)

        let undo = try json(PlanPatch(date: day, clearMovedFrom: true))
        XCTAssertEqual(Set(undo.keys), ["date", "movedFrom"])
        XCTAssertTrue(undo["movedFrom"] is NSNull, "undo sends null, not nothing")

        XCTAssertEqual(try json(PlanPatch(kept: true)).keys.sorted(), ["kept"])

        let moved = plan("p", "2026-11-15", movedFrom: day)
        XCTAssertEqual(PlanPatch(date: day, clearMovedFrom: true).applied(to: moved), plan("p", day))
    }

    // MARK: PlanBook

    @MainActor
    private func waitUntil(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTFail("Timed out", file: file, line: line)
    }

    @MainActor
    func testMoveShowsAtOnceThenKeepsTheServersCopy() async {
        let api = FakePlanAPI([plan("p", day)])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")
        XCTAssertEqual(book.plans.map(\.date), [day])

        api.hold = true
        let move = Task { await book.move(book.plans[0], from: day, to: "2026-11-15") }
        await waitUntil { api.isWaiting }
        XCTAssertEqual(book.plans.first?.date, "2026-11-15", "moves before the server answers")
        XCTAssertEqual(book.plans.first?.movedFrom, day)
        XCTAssertTrue(book.pending.contains("p"))

        api.hold = false
        api.release()
        await move.value
        XCTAssertFalse(book.pending.contains("p"))
        XCTAssertEqual(book.plans, [plan("p", "2026-11-15", movedFrom: day)])
        XCTAssertNil(book.error)

        await book.undoMove(book.plans[0])
        XCTAssertEqual(book.plans, [plan("p", day)])
        XCTAssertEqual(api.patches.last, PlanPatch(date: day, clearMovedFrom: true))
    }

    @MainActor
    func testAFailedChangeRollsBackAndSaysSo() async {
        let api = FakePlanAPI([plan("p", day)])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")
        api.fail = true

        await book.move(book.plans[0], from: day, to: "2026-11-15")
        XCTAssertEqual(book.plans, [plan("p", day)])
        XCTAssertNotNil(book.error)

        await book.remove(book.plans[0])
        XCTAssertEqual(book.plans, [plan("p", day)], "a failed remove puts it back")

        api.fail = false
        await book.keep(book.plans[0])
        XCTAssertEqual(book.plans.first?.kept, true)
        XCTAssertNil(book.error, "the next success clears the notice")
    }

    @MainActor
    func testALoadDuringAChangeKeepsTheChange() async {
        let api = FakePlanAPI([plan("p", day)])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")

        api.hold = true
        let move = Task { await book.move(book.plans[0], from: day, to: "2026-11-15") }
        await waitUntil { api.isWaiting }
        api.hold = false
        // The server still has the old day; the pending move wins.
        await book.load(from: day, to: "2026-11-20")
        XCTAssertEqual(book.plans.first?.date, "2026-11-15")
        api.release()
        await move.value
        XCTAssertEqual(book.plans.first?.date, "2026-11-15")
    }

    @MainActor
    func testAnotherAccountStartsEmpty() async {
        let book = PlanBook()
        book.use(FakePlanAPI([plan("p", day)]), identity: "a")
        await book.load(from: day, to: day)
        XCTAssertEqual(book.plans.count, 1)
        book.use(FakePlanAPI([]), identity: "b")
        XCTAssertTrue(book.plans.isEmpty)
        XCTAssertNil(book.loadedRange)
    }

    @MainActor
    func testStoreOffersThePlansAPIOnlyForAPIsThatHaveIt() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rc-train-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(cache: ResourceDiskCache(directory: directory))
        let client = APIClient(baseURL: URL(string: "https://example.test")!, token: "t", userId: "u1")
        store.activate(userId: "u1", api: client)
        let first = store.planAccount?.id
        XCTAssertNotNil(first)
        store.activate(userId: "u1", api: client)
        XCTAssertEqual(store.planAccount?.id, first, "same account, same id")
        store.activate(userId: "u2", api: APIClient(baseURL: URL(string: "https://example.test")!, token: "t", userId: "u2"))
        XCTAssertNotEqual(store.planAccount?.id, first)
        store.reset()
        XCTAssertNil(store.planAccount)
    }

    // MARK: State

    func testAHardPlanOnALowDaySuggestsTheNextFreeDay() {
        let plans = [plan("p", day), plan("q", "2026-11-15", minutes: 40)]
        let state = TrainPlanState.of(plans: plans, today: day, decision: .maintain)
        XCTAssertEqual(state, .suggest(plans[0], to: "2026-11-16"), "Sunday already has a hard one")
        XCTAssertEqual(TrainPlanState.of(plans: plans, today: day, decision: .push), .planned(plans[0]))
        XCTAssertEqual(TrainPlanState.of(plans: plans, today: day, decision: nil), .planned(plans[0]),
                       "no score, no suggestion")

        var kept = plans
        kept[0].kept = true
        XCTAssertEqual(TrainPlanState.of(plans: kept, today: day, decision: .recover), .kept(kept[0], to: "2026-11-16"))
    }

    func testAMovedPlanIsTheStoryUntilTodayHasAnother() {
        let moved = plan("p", "2026-11-15", movedFrom: day)
        XCTAssertEqual(TrainPlanState.of(plans: [moved], today: day, decision: .maintain), .moved(moved))
        XCTAssertEqual(TrainPlanState.of(plans: [moved], today: "2026-11-15", decision: .push), .planned(moved))

        let easy = plan("e", day, .easy, title: "Easy spin")
        XCTAssertEqual(TrainPlanState.of(plans: [easy], today: day, decision: .recover), .planned(easy))
        XCTAssertEqual(TrainPlanState.of(plans: [], today: day, decision: .recover), .none)
    }

    func testEveryDayAheadBusyFallsBackToTomorrow() {
        let mine = plan("p", day)
        let busy = (1...6).map { plan("b\($0)", TrainDays.add($0, to: day)) }
        XCTAssertEqual(TrainPlanState.moveTarget(for: mine, plans: [mine] + busy, today: day), "2026-11-15")
    }

    // MARK: Chart

    private func workout(_ start: String, minutes: Double, zones: [Double]?) throws -> WorkoutDTO {
        let zoneJSON = zones.map { "[" + $0.map { String($0) }.joined(separator: ",") + "]" } ?? "null"
        let json = """
        {"id":"\(start)","sport":"running","startAt":"\(start)","endAt":"\(start)","durationMin":\(minutes),
         "avgHrBpm":140,"maxHrBpm":170,"calories":300,"strain":10,"hrZonesMin":\(zoneJSON)}
        """
        return try JSONDecoder().decode(WorkoutDTO.self, from: Data(json.utf8))
    }

    func testChartSplitsMinutesByEffortAndLeavesTheFocusPlanOut() throws {
        let utc = TimeZone(identifier: "UTC")!
        let workouts = [
            try workout("2026-11-13T07:00:00Z", minutes: 60, zones: [10, 20, 15, 10, 5]),
            try workout("2026-11-13T18:00:00Z", minutes: 30, zones: nil),
            try workout("2026-11-15T07:00:00Z", minutes: 30, zones: nil), // after today: ignored
        ]
        let focus = plan("p", day)
        let later = plan("q", "2026-11-17", .easy, minutes: 45)
        let history = [ReadinessPoint(date: "2026-11-13", readiness: 66, decision: .maintain,
                                      sleepScore: 70, recoveryScore: 70, loadScore: 70, calibrating: false)]
        let state = TrainPlanState.suggest(focus, to: "2026-11-15")
        let chart = TrainChart(today: day, workouts: workouts, history: history, todayReadiness: 58,
                               plans: [focus, later], state: state, timeZone: utc)

        XCTAssertEqual(chart.days.count, 28)
        XCTAssertEqual(chart.days[chart.todayIndex].date, day)
        let friday = chart.days[chart.todayIndex - 1]
        XCTAssertEqual(friday.easy, 45)
        XCTAssertEqual(friday.hard, 15)
        XCTAssertEqual(friday.unzoned, 30)
        XCTAssertEqual(friday.readiness, 66)
        XCTAssertTrue(chart.hasUnzoned)
        XCTAssertEqual(chart.days[chart.todayIndex].readiness, 58)
        XCTAssertEqual(chart.days.map(\.done).reduce(0, +), 90)
        XCTAssertEqual(chart.days[chart.todayIndex].planned, 0, "the focus plan is drawn by the move, not twice")
        XCTAssertEqual(chart.days[chart.todayIndex + 3].planned, 45)
        XCTAssertEqual(chart.focus, .init(minutes: 50, hard: true, from: chart.todayIndex, to: chart.todayIndex + 1, ghost: true))
        XCTAssertEqual(chart.weekLabels, ["Oct 24", "Oct 31", "Nov 7", "Nov 14"])
        XCTAssertTrue(chart.accessibilitySummary.contains("Readiness today 58."))
    }

    // MARK: Motion

    func testMoveShrinksFirstLandsWithABounceAndDrawsTheArrowLast() {
        XCTAssertEqual(TrainMotion.frame(0), .init(shrink: 0, land: 0, arrow: 0, ghost: 1))
        XCTAssertEqual(TrainMotion.frame(1), .init(shrink: 1, land: 1, arrow: 1, ghost: 0))

        let early = TrainMotion.frame(0.1)
        XCTAssertGreaterThan(early.shrink, 0)
        XCTAssertEqual(early.land, 0, "the new bar waits for the old one to start going")
        XCTAssertEqual(early.arrow, 0)

        let peak = stride(from: 0.0, through: 1.0, by: 0.005).map(TrainMotion.spring).max() ?? 0
        XCTAssertGreaterThan(peak, 1, "overshoots")
        XCTAssertLessThan(peak, 1.4)

        XCTAssertEqual(TrainMotion.frame(0.5).arrowHead, 0, "the head waits for the end of the line")
        XCTAssertEqual(TrainMotion.frame(1).arrowHead, 1)
    }

    // MARK: Copy

    func testCopyReadsTodaysScoreAndNeverForecastsOrPrescribesNumbers() {
        let focus = plan("p", day)
        let moved = plan("p", "2026-11-15", movedFrom: day)
        var kept = focus
        kept.kept = true
        let states: [TrainPlanState] = [.none, .suggest(focus, to: "2026-11-15"), .moved(moved),
                                        .kept(kept, to: "2026-11-15"), .planned(focus)]
        let score = today(58)
        for state in states {
            let texts = [TrainPosterModel.lede(state, today: score), TrainPosterModel.lede(state, today: nil),
                         TrainPosterModel.headline(state).spoken, TrainPosterModel.cardDetail(state, today: score) ?? ""]
                + TrainPosterModel.keptRules
            for text in texts {
                for banned in ["will be", "tomorrow's score", "forecast", "predict", "bpm", "/km", "watts", "%"] {
                    XCTAssertFalse(text.localizedCaseInsensitiveContains(banned), "\(state.kind): \(text)")
                }
                let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                XCTAssertTrue(numbers.allSatisfy { $0 == 58 }, "only today's score is quoted: \(text)")
            }
        }
        XCTAssertEqual(TrainPosterModel.headline(.suggest(focus, to: "2026-11-15")).spoken, "Save the hard one for Sunday.")
        XCTAssertEqual(TrainPosterModel.moveChip(moved), "SAT → SUN")
        XCTAssertNil(TrainPosterModel.moveChip(focus))
        XCTAssertEqual(TrainPosterModel.duration(125), "2h 05m")
        XCTAssertEqual(TrainPosterModel.duration(45), "45 min")
        XCTAssertEqual(TrainPosterModel.comingUp([focus, moved, plan("far", "2026-11-21")], today: day), [moved])
    }
}
