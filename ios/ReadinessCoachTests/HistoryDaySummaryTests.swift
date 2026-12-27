import XCTest
@testable import ReadinessCoach

final class HistoryDaySummaryTests: XCTestCase {
    private func point(_ date: String, _ readiness: Double, _ decision: Decision,
                       sleep: Double = 70, recovery: Double = 78, load: Double = 64,
                       calibrating: Bool = false) -> ReadinessPoint {
        ReadinessPoint(date: date, readiness: readiness, decision: decision,
                       sleepScore: sleep, recoveryScore: recovery, loadScore: load, calibrating: calibrating)
    }

    // MARK: Day summary

    func testDaySummaryCopiesTheSavedPointVerbatim() {
        let summary = DaySummary(point("2026-10-03", 72.4, .maintain, sleep: 61, recovery: 83, load: 55, calibrating: true))
        XCTAssertEqual(summary.date, "2026-10-03")
        XCTAssertEqual(summary.readiness, 72.4)
        XCTAssertEqual(summary.decision, .maintain)
        XCTAssertEqual(summary.score(.recovery), 83)
        XCTAssertEqual(summary.score(.sleep), 61)
        XCTAssertEqual(summary.score(.load), 55)
        XCTAssertTrue(summary.calibrating)
        XCTAssertEqual(summary.id, "2026-10-03")
    }

    /// An override can lower the call below the score's band; the summary
    /// must show the saved call, not a greener one recomputed from the score.
    func testVerdictFollowsTheSavedDecisionNotTheScore() {
        let summary = DaySummary(point("2026-10-03", 80, .maintain))
        XCTAssertEqual(summary.verdictBand, .mid)
        XCTAssertEqual(DaySummary(point("2026-10-03", 80, .recover)).verdictBand, .low)
    }

    func testDaySummarySpeaksScoreDecisionAndRealWeights() {
        let summary = DaySummary(point("2026-10-03", 72, .maintain, calibrating: true))
        XCTAssertTrue(summary.accessibilityLabel.contains("Readiness 72 of 100. Decision: Maintain."))
        XCTAssertTrue(summary.accessibilityLabel.contains("Calibrating"))
        XCTAssertEqual(summary.pillarAccessibilityLabel(.recovery), "Recovery 78 of 100, 40 percent of readiness")
        XCTAssertEqual(summary.pillarAccessibilityLabel(.sleep), "Sleep 70 of 100, 35 percent of readiness")
        XCTAssertEqual(summary.pillarAccessibilityLabel(.load), "Load 64 of 100, 25 percent of readiness")
    }

    func testDaySummarySaysWhenAMissingReadingHeldTheCallBack() {
        func note(_ readiness: Double, _ decision: Decision, hrv: Double?, pulse: Double?,
                  calibrating: Bool = false, strain: Double? = 0) -> String? {
            var day = point("2026-10-03", readiness, decision, calibrating: calibrating)
            day.hrvMs = hrv
            day.restingHrBpm = pulse
            day.strain = strain
            return DaySummary(day).note
        }
        XCTAssertEqual(note(92, .maintain, hrv: 60, pulse: nil), "No resting pulse reading for this day, so it couldn't be Push")
        XCTAssertEqual(note(92, .maintain, hrv: nil, pulse: nil), "No HRV or resting pulse reading for this day, so it couldn't be Push")
        XCTAssertEqual(note(92, .maintain, hrv: nil, pulse: 52, calibrating: true),
                       "No HRV reading for this day, so it couldn't be Push\nCalibrating — your baseline was still forming")
        // The score alone made these calls, nothing was missing, or an older response didn't say.
        XCTAssertNil(note(68, .maintain, hrv: 60, pulse: nil))
        XCTAssertNil(note(92, .recover, hrv: 60, pulse: nil))
        XCTAssertNil(note(92, .maintain, hrv: 60, pulse: 52))
        XCTAssertNil(note(92, .maintain, hrv: nil, pulse: nil, strain: nil))
    }

    /// The summary is read-only by construction: it can't reach the network,
    /// the store or the coach.
    func testDaySummaryViewHasNoNetworkStoreOrCoachAccess() throws {
        let source = try String(contentsOf: viewsDirectory.appendingPathComponent("DaySummaryView.swift"), encoding: .utf8)
        for forbidden in ["makeClient", "APIClient", "AppStore", "SyncService", "AppSettings",
                          "EnvironmentObject", "@Environment(", ".ask(", "today(", "refresh(", "URLSession"] {
            XCTAssertFalse(source.contains(forbidden), "DaySummaryView.swift references \(forbidden)")
        }
    }

    /// History reads the store's cached range and refreshes through it; it
    /// never builds its own client or asks the coach.
    func testHistoryReadsOnlyThroughTheStore() throws {
        let source = try String(contentsOf: viewsDirectory.appendingPathComponent("TrendsView.swift"), encoding: .utf8)
        for forbidden in ["makeClient", "APIClient", "URLSession", ".ask(", "AdvisorNote"] {
            XCTAssertFalse(source.contains(forbidden), "TrendsView.swift references \(forbidden)")
        }
        XCTAssertTrue(source.contains("store.history[days]"))
    }

    // MARK: History model

    func testSelectionFallsBackToTheLatestDay() {
        let points = [point("2026-10-01", 60, .maintain), point("2026-10-02", 80, .push)]
        XCTAssertEqual(HistoryModel.selected(nil, in: points)?.date, "2026-10-02")
        XCTAssertEqual(HistoryModel.selected("2026-10-01", in: points)?.date, "2026-10-01")
        // A day from another range is not shown in this one.
        XCTAssertEqual(HistoryModel.selected("2026-07-01", in: points)?.date, "2026-10-02")
        XCTAssertNil(HistoryModel.selected(nil, in: []))
    }

    func testSteppingStaysInsideTheRange() {
        let points = [point("2026-10-01", 60, .maintain), point("2026-10-02", 80, .push), point("2026-10-03", 45, .recover)]
        XCTAssertEqual(HistoryModel.step(from: "2026-10-02", by: 1, in: points), "2026-10-03")
        XCTAssertEqual(HistoryModel.step(from: "2026-10-03", by: 1, in: points), "2026-10-03")
        XCTAssertEqual(HistoryModel.step(from: "2026-10-01", by: -1, in: points), "2026-10-01")
        XCTAssertEqual(HistoryModel.step(from: "missing", by: -1, in: points), "2026-10-03")
    }

    /// Each range option is spoken by its own day count, not one shared name.
    func testRangeOptionsHaveDistinctSpokenLabels() throws {
        XCTAssertEqual([7, 30, 90].map(HistoryModel.rangeLabel), ["7 days", "30 days", "90 days"])
        let source = try String(contentsOf: viewsDirectory.appendingPathComponent("TrendsView.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains(".accessibilityLabel(\"History range\")"))
    }

    private var viewsDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("ReadinessCoach/Views")
    }
}
