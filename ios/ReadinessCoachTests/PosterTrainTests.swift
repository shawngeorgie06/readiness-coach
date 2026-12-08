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

    /// Puts a row on the server as if another request had saved it.
    func seed(_ plan: PlannedSessionDTO) { locked { _stored.append(plan) } }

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

    /// Reads the server when asked, like a real GET; a held reply is that snapshot.
    func plans(from: String, to: String) async throws -> [PlannedSessionDTO] {
        let snapshot = locked { _stored.filter { $0.date >= from && $0.date <= to } }
        try await pass()
        return snapshot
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
    func testACreateTheLoadAlreadySawIsListedOnce() async {
        let api = FakePlanAPI([plan("p", day)])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")

        api.hold = true
        let create = Task { await book.create(NewPlan(date: day, title: "Tempo", minutes: 40, effort: .hard)) }
        await waitUntil { api.isWaiting }
        api.hold = false
        // The server saved it and a refresh saw it before the POST answered.
        api.seed(PlannedSessionDTO(id: "new", date: day, title: "Tempo", minutes: 40, effort: .hard, movedFrom: nil, kept: false))
        await book.load(from: day, to: "2026-11-20")
        api.release()
        _ = await create.value
        XCTAssertEqual(book.plans.map(\.id), ["new", "p"])

        // A refresh with a change in flight on that row used to trap here.
        api.hold = true
        let keep = Task { await book.keep(book.plans[0]) }
        await waitUntil { api.isWaiting }
        api.hold = false
        await book.load(from: day, to: "2026-11-20")
        api.release()
        await keep.value
        XCTAssertEqual(book.plans.map(\.id), ["new", "p"])
    }

    @MainActor
    func testALateCreateReplyDoesntUndoNewerEdits() async {
        let api = FakePlanAPI([])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")
        let saved = PlannedSessionDTO(id: "new", date: day, title: "Tempo", minutes: 40, effort: .hard, movedFrom: nil, kept: false)

        // A refresh shows the saved plan and the user keeps it before the POST answers.
        api.hold = true
        let create = Task { await book.create(NewPlan(date: day, title: "Tempo", minutes: 40, effort: .hard)) }
        await waitUntil { api.isWaiting }
        api.hold = false
        api.seed(saved)
        await book.load(from: day, to: "2026-11-20")
        await book.keep(book.plans[0])
        api.release()
        _ = await create.value
        XCTAssertEqual(book.plans.map(\.id), ["new"])
        XCTAssertTrue(book.plans[0].kept)

        // Or removes it: the late reply mustn't bring it back.
        await book.remove(book.plans[0])
        api.hold = true
        let again = Task { await book.create(NewPlan(date: day, title: "Tempo", minutes: 40, effort: .hard)) }
        await waitUntil { api.isWaiting }
        api.hold = false
        api.seed(saved)
        await book.load(from: day, to: "2026-11-20")
        await book.remove(book.plans[0])
        api.release()
        _ = await again.value
        XCTAssertTrue(book.plans.isEmpty)
    }

    @MainActor
    func testALoadThatStartedBeforeAChangeCantUndoIt() async {
        let api = FakePlanAPI([plan("p", day), plan("r", day, .easy)])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")

        api.hold = true
        let stale = Task { await book.load(from: day, to: "2026-11-20") }
        await waitUntil { api.isWaiting }
        api.hold = false
        await book.move(book.plans.first { $0.id == "p" }!, from: day, to: "2026-11-15")
        await book.remove(book.plans.first { $0.id == "r" }!)
        XCTAssertTrue(book.pending.isEmpty)
        // The held GET read the server before both changes landed.
        api.release()
        await stale.value
        XCTAssertEqual(book.plans, [plan("p", "2026-11-15", movedFrom: day)], "no revert, no resurrection")

        // A fresh load afterwards takes the server's word again.
        await book.load(from: day, to: "2026-11-20")
        XCTAssertEqual(book.plans, [plan("p", "2026-11-15", movedFrom: day)])
    }

    @MainActor
    func testAFailedRemovePutsBackOnlyThatRow() async {
        let api = FakePlanAPI([plan("p", day)])
        let book = PlanBook(api: api)
        await book.load(from: day, to: "2026-11-20")

        api.hold = true
        let remove = Task { await book.remove(book.plans[0]) }
        await waitUntil { api.isWaiting }
        api.hold = false
        let created = await book.create(NewPlan(date: "2026-11-16", title: "Tempo", minutes: 40, effort: .hard))
        XCTAssertTrue(created)
        api.fail = true
        api.release()
        await remove.value
        XCTAssertEqual(book.plans.map(\.id).sorted(), ["new", "p"], "the new session stays")
        XCTAssertNotNil(book.error)
    }

    @MainActor
    func testSwitchingAccountsMidSaveLeavesTheNewOneFree() async {
        let old = FakePlanAPI([])
        let book = PlanBook()
        book.use(old, identity: "a")
        old.hold = true
        let create = Task { await book.create(NewPlan(date: day, title: "Tempo", minutes: 40, effort: .hard)) }
        await waitUntil { old.isWaiting }
        XCTAssertTrue(book.isCreating)

        let new = FakePlanAPI([])
        book.use(new, identity: "b")
        XCTAssertFalse(book.isCreating)
        XCTAssertFalse(book.isLoading)
        let saved = await book.create(NewPlan(date: day, title: "Easy", minutes: 30, effort: .easy))
        XCTAssertTrue(saved)
        old.hold = false
        old.release()
        let stale = await create.value
        XCTAssertFalse(stale, "the old account's reply is dropped")
        XCTAssertEqual(book.plans.map(\.title), ["Easy"])
    }

    @MainActor
    func testAFirstLoadFailureStaysUntilALoadWorks() async {
        let api = FakePlanAPI([plan("p", day)])
        let book = PlanBook(api: api)
        api.fail = true
        await book.load(from: day, to: "2026-11-20")
        XCTAssertTrue(book.loadFailed)
        book.clearError()
        XCTAssertTrue(book.loadFailed, "dismissing doesn't pretend plans loaded")
        api.fail = false
        await book.load(from: day, to: "2026-11-20")
        XCTAssertFalse(book.loadFailed)
        api.fail = true
        await book.load(from: day, to: "2026-11-20")
        XCTAssertFalse(book.loadFailed, "a later failure keeps what loaded")
        XCTAssertNotNil(book.error)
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

    func testAKeptHardSessionCanStillMoveOnAnEasyDay() {
        let kept = PlannedSessionDTO(id: "k", date: day, title: "Intervals", minutes: 50, effort: .hard, movedFrom: nil, kept: true)
        XCTAssertFalse(TrainPlanState.needsCall(kept, decision: .maintain))
        XCTAssertTrue(TrainPlanState.canReschedule(kept, decision: .maintain))
        XCTAssertFalse(TrainPlanState.canReschedule(kept, decision: .push))
        XCTAssertFalse(TrainPlanState.canReschedule(plan("e", day, .easy), decision: .recover))
    }

    func testTheChartScalesToTheTallestStack() {
        let utc = TimeZone(identifier: "UTC")!
        let first = plan("a", day, minutes: 120)
        let second = plan("b", day, minutes: 120)
        let chart = TrainChart(today: day, workouts: [], history: [], todayReadiness: 58,
                               plans: [first, second], state: .kept(first, to: "2026-11-15"), timeZone: utc)
        // Today stacks the other 120 planned minutes under the focused 120.
        XCTAssertEqual(chart.scaleMinutes, 240)

        let moved = plan("a", "2026-11-15", minutes: 120, movedFrom: day)
        let later = plan("c", "2026-11-15", minutes: 90)
        let movedChart = TrainChart(today: day, workouts: [], history: [], todayReadiness: 58,
                                    plans: [moved, later], state: .moved(moved), timeZone: utc)
        // The landing day holds the moved session on top of what was there.
        XCTAssertEqual(movedChart.scaleMinutes, 210)
    }

    func testTwoHardSessionsKeepTheCardOnTheOneActedOn() {
        let a = plan("a", day, title: "Intervals")
        let b = plan("b", day, title: "Hills")
        XCTAssertEqual(TrainPlanState.of(plans: [a, b], today: day, decision: .recover), .suggest(a, to: "2026-11-15"))

        // Moving one keeps its Undo on the card; the other gets a row of its own.
        let movedA = plan("a", "2026-11-15", title: "Intervals", movedFrom: day)
        let afterMove = TrainPlanState.of(plans: [b, movedA], today: day, decision: .recover, prefer: "a")
        XCTAssertEqual(afterMove, .moved(movedA))
        XCTAssertEqual(TrainPlanState.of(plans: [b, movedA], today: day, decision: .recover), .moved(movedA),
                       "after a relaunch too")
        XCTAssertEqual(TrainPosterModel.otherToday([b, movedA], today: day, state: afterMove), [b])
        XCTAssertTrue(TrainPlanState.needsCall(b, decision: .recover))
        XCTAssertFalse(TrainPlanState.needsCall(b, decision: .push))
        XCTAssertEqual(TrainPlanState.moveTarget(for: b, plans: [b, movedA], today: day), "2026-11-16",
                       "doesn't stack on the day the first one went to")

        // Keeping one keeps the card on it, with the other still reachable.
        var keptA = a
        keptA.kept = true
        XCTAssertEqual(TrainPlanState.of(plans: [keptA, b], today: day, decision: .recover, prefer: "a"),
                       .kept(keptA, to: "2026-11-15"))
        XCTAssertEqual(TrainPlanState.of(plans: [keptA, b], today: day, decision: .recover),
                       .suggest(b, to: "2026-11-15"), "without a focus, the one still needing a call leads")
        let kept = TrainPlanState.kept(keptA, to: "2026-11-15")
        XCTAssertEqual(TrainPosterModel.otherToday([keptA, b], today: day, state: kept), [b])

        // Undo puts it back on today with its suggestion.
        XCTAssertEqual(TrainPlanState.of(plans: [a, b], today: day, decision: .recover, prefer: "a"),
                       .suggest(a, to: "2026-11-15"))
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
        XCTAssertTrue(chart.accessibilitySummary.contains("Last 7 days: 45 easy, 15 hard, 30 without heart rate."),
                      chart.accessibilitySummary)

        let moved = plan("p", "2026-11-15", movedFrom: day)
        let movedChart = TrainChart(today: day, workouts: [], history: [], todayReadiness: 58,
                                    plans: [moved, later], state: .moved(moved), timeZone: utc)
        XCTAssertTrue(movedChart.accessibilitySummary.contains("Planned: Sunday 50 min, Tuesday 45 min."),
                      movedChart.accessibilitySummary)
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
        // The empty card's title says it; no detail line repeats it.
        XCTAssertNil(TrainPosterModel.cardDetail(.none, today: score))
        XCTAssertEqual(TrainPosterModel.duration(125), "2h 05m")
        XCTAssertEqual(TrainPosterModel.duration(45), "45 min")
        XCTAssertEqual(TrainPosterModel.comingUp([focus, moved, plan("far", "2026-11-21")], today: day), [moved])
    }
}
