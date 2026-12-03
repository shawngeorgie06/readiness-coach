import XCTest
@testable import ReadinessCoach

final class PosterRecoveryTests: XCTestCase {
    // MARK: Copy

    func testHeadlineFollowsTheScoreBand() {
        XCTAssertEqual(RecoveryPosterModel.headline(score: 82).highlight, "fresh")
        XCTAssertEqual(RecoveryPosterModel.headline(score: 60).highlight, "steady")
        XCTAssertEqual(RecoveryPosterModel.headline(score: 44).highlight, "tired")
    }

    func testLedeUsesDriverDetailThenTextAndFallsBackToTheSummary() {
        let t = today(drivers: [
            Driver(text: "HRV low", detail: " HRV is under your usual range. "),
            Driver(text: "Resting HR up.", detail: nil),
            Driver(text: "  ", detail: nil),
        ])
        XCTAssertEqual(RecoveryPosterModel.lede(t), "HRV is under your usual range. Resting HR up.")
        XCTAssertEqual(RecoveryPosterModel.lede(today(drivers: [])), Pillar.recovery.summary + ".")
    }

    func testStreakTitleNeedsTwoDaysAndCapsAtAWeek() {
        XCTAssertNil(RecoveryPosterModel.streakTitle(0))
        XCTAssertNil(RecoveryPosterModel.streakTitle(1))
        XCTAssertEqual(RecoveryPosterModel.streakTitle(2), "Two days off your usual.")
        XCTAssertEqual(RecoveryPosterModel.streakTitle(6), "Six days off your usual.")
        XCTAssertEqual(RecoveryPosterModel.streakTitle(7), "All week off your usual.")
    }

    // MARK: Readings

    func testReadingsPreferTheLatestValueAndFilterByType() {
        let rows = [
            row("hrv_sdnn", "2026-10-23", avg: 50, latest: 44),
            row("hrv_sdnn", "2026-10-24", avg: 52, latest: nil),
            row("resting_heart_rate", "2026-10-24", avg: 58, latest: 57),
        ]
        let hrv = RecoveryReadings(metric: .hrv, rows: rows, baselines: nil, scoredDay: nil)
        XCTAssertEqual(hrv.value(on: "2026-10-23"), 44)
        XCTAssertEqual(hrv.value(on: "2026-10-24"), 52, "older payloads without latest use the mean")
        XCTAssertNil(hrv.value(on: "2026-10-22"))
        let rhr = RecoveryReadings(metric: .restingHr, rows: rows, baselines: nil, scoredDay: nil)
        XCTAssertEqual(rhr.value(on: "2026-10-24"), 57)
    }

    func testOffMeansTheWorseSideOfTheBand() {
        let band = NeutralBandDTO(low: 48, high: 55)
        XCTAssertTrue(RecoveryBand.isOff(48, metric: .hrv, band: band), "at the low edge counts, like the server")
        XCTAssertFalse(RecoveryBand.isOff(60, metric: .hrv, band: band), "high HRV is not off")
        XCTAssertTrue(RecoveryBand.isOff(56, metric: .restingHr, band: band))
        XCTAssertFalse(RecoveryBand.isOff(55, metric: .restingHr, band: band))
        XCTAssertFalse(RecoveryBand.isOff(40, metric: .restingHr, band: band), "low resting HR is not off")
    }

    func testTheServersCallWinsOnItsScoredDay() {
        let rows = [row("hrv_sdnn", "2026-10-23", avg: 47), row("hrv_sdnn", "2026-10-24", avg: 47)]
        // Server says today is within; the band alone would say off.
        let baselines = baselines(hrv: baseline(today: 47, band: (48, 55), position: .within))
        let readings = RecoveryReadings(metric: .hrv, rows: rows, baselines: baselines, scoredDay: "2026-10-24")
        XCTAssertFalse(readings.isOff(on: "2026-10-24"))
        XCTAssertTrue(readings.isOff(on: "2026-10-23"), "past days use today's band")
        XCTAssertFalse(readings.isOff(on: "2026-10-22"), "no reading is never off")
    }

    func testWithoutABandNothingIsOffButTheScoredDay() {
        let rows = [row("resting_heart_rate", "2026-10-23", avg: 70), row("resting_heart_rate", "2026-10-24", avg: 70)]
        let baselines = baselines(restingHr: baseline(today: 70, band: nil, position: .above))
        let readings = RecoveryReadings(metric: .restingHr, rows: rows, baselines: baselines, scoredDay: "2026-10-24")
        XCTAssertTrue(readings.isOff(on: "2026-10-24"))
        XCTAssertFalse(readings.isOff(on: "2026-10-23"))
    }

    // MARK: Trend

    func testTrendEndsOnTheDayKeepsGapsAndLabelsWeeks() {
        let rows = [row("hrv_sdnn", "2026-10-20", avg: 50), row("hrv_sdnn", "2026-10-22", avg: 46), row("hrv_sdnn", "2026-10-24", avg: 41)]
        let readings = RecoveryReadings(
            metric: .hrv, rows: rows,
            baselines: baselines(hrv: baseline(today: 41, band: (48, 55), position: .below)),
            scoredDay: "2026-10-24"
        )
        let trend = RecoveryTrend(readings: readings, endingOn: "2026-10-24")
        XCTAssertEqual(trend.days.count, 30)
        XCTAssertEqual(trend.days.first?.date, "2026-09-25")
        XCTAssertEqual(trend.days.last?.date, "2026-10-24")
        XCTAssertEqual(trend.days.last?.value, 41)
        XCTAssertTrue(trend.hasData)
        XCTAssertTrue(trend.hasGaps)
        XCTAssertTrue(trend.hasOffDays)
        XCTAssertEqual(trend.days.filter(\.isOff).map(\.date), ["2026-10-22", "2026-10-24"])
        XCTAssertEqual(trend.bandLabel, "Your usual 48–55 ms")
        XCTAssertEqual(trend.offLabel, "Below usual")
        XCTAssertEqual(trend.axisLabels.map(\.index), [0, 7, 14, 21, 29])
        XCTAssertEqual(trend.axisLabels.last?.text, "Today")
        XCTAssertEqual(trend.axisLabels.first?.text, "Sep 25")
        XCTAssertTrue(trend.accessibilitySummary.contains("today 41 milliseconds, below usual"), trend.accessibilitySummary)
        XCTAssertTrue(trend.accessibilitySummary.contains("2 days below usual"), trend.accessibilitySummary)
    }

    func testEmptyTrendHasNoDataOrBand() {
        let readings = RecoveryReadings(metric: .restingHr, rows: [], baselines: nil, scoredDay: nil)
        let trend = RecoveryTrend(readings: readings, endingOn: "2026-10-24")
        XCTAssertFalse(trend.hasData)
        XCTAssertFalse(trend.hasGaps)
        XCTAssertNil(trend.bandLabel)
        XCTAssertEqual(trend.offLabel, "Above usual")
        XCTAssertEqual(trend.accessibilitySummary, "Resting heart rate, last 30 days, no readings yet.")
    }

    func testGeometryPutsTheBandUnderTheLabelsAndSplitsRunsAtGaps() {
        let rows = [row("hrv_sdnn", "2026-10-21", avg: 50), row("hrv_sdnn", "2026-10-22", avg: 46), row("hrv_sdnn", "2026-10-24", avg: 41)]
        let readings = RecoveryReadings(
            metric: .hrv, rows: rows,
            baselines: baselines(hrv: baseline(today: 41, band: (48, 55), position: .below)),
            scoredDay: "2026-10-24"
        )
        let trend = RecoveryTrend(readings: readings, endingOn: "2026-10-24")
        let geometry = RecoveryTrendGeometry(trend: trend, size: CGSize(width: 330, height: 132))
        XCTAssertEqual(geometry.runs.map(\.count), [2, 1])
        XCTAssertEqual(geometry.offPoints.count, 1, "the last day gets the end marker instead")
        XCTAssertNotNil(geometry.end)
        let band = try! XCTUnwrap(geometry.band)
        XCTAssertLessThan(band.minY, band.maxY)
        XCTAssertEqual(geometry.bandLabels.map(\.text), ["55", "48"])
        XCTAssertLessThanOrEqual(band.maxX, 330 - RecoveryTrendGeometry.labelLane)
        // Off days sit under the band for HRV.
        XCTAssertGreaterThan(geometry.end!.y, band.maxY)
        XCTAssertTrue(geometry.endLabelBelow)
    }

    // MARK: Week

    func testWeekIsSevenDaysOldestFirstAndStreakCountsBackFromTheNewestReading() {
        let hrvRows = ["2026-10-19": 52.0, "2026-10-20": 47, "2026-10-21": 45, "2026-10-22": 43, "2026-10-23": 42]
            .map { row("hrv_sdnn", $0.key, avg: $0.value) }
        let hrv = RecoveryReadings(
            metric: .hrv, rows: hrvRows,
            baselines: baselines(hrv: baseline(today: nil, band: (48, 55), position: nil)),
            scoredDay: "2026-10-24"
        )
        let rhr = RecoveryReadings(metric: .restingHr, rows: [], baselines: nil, scoredDay: nil)
        let week = RecoveryWeekRow.week(hrv: hrv, restingHr: rhr, endingOn: "2026-10-24")
        XCTAssertEqual(week.map(\.date), ["2026-10-18", "2026-10-19", "2026-10-20", "2026-10-21", "2026-10-22", "2026-10-23", "2026-10-24"])
        XCTAssertEqual(week.last?.isToday, true)
        XCTAssertEqual(week.first?.weekday, "Sun")
        XCTAssertNil(week.last?.hrv.value, "no reading today yet")
        // Today has no reading, so the run starts yesterday: Tue–Fri.
        XCTAssertEqual(RecoveryWeekRow.streak(week), 4)
        XCTAssertEqual(
            week[5].accessibilityLabel,
            "Friday, October 23. HRV 42 milliseconds, below usual. no Resting heart rate reading."
        )
        XCTAssertTrue(week[6].accessibilityLabel.hasPrefix("Today, Saturday, October 24."))
    }

    func testAGapEndsTheStreak() {
        let rows = [row("hrv_sdnn", "2026-10-21", avg: 40), row("hrv_sdnn", "2026-10-23", avg: 40), row("hrv_sdnn", "2026-10-24", avg: 40)]
        let hrv = RecoveryReadings(metric: .hrv, rows: rows, baselines: baselines(hrv: baseline(today: 40, band: (48, 55), position: .below)), scoredDay: "2026-10-24")
        let rhr = RecoveryReadings(metric: .restingHr, rows: [], baselines: nil, scoredDay: nil)
        XCTAssertEqual(RecoveryWeekRow.streak(RecoveryWeekRow.week(hrv: hrv, restingHr: rhr, endingOn: "2026-10-24")), 2)
    }

    // MARK: Heart range

    func testHeartRangeUsesYesterday() {
        let rows = [
            BodyDaily(type: "heart_rate", date: "2026-10-23", min: 51.6, avg: 72.4, max: 131.2, latest: 60, count: 400),
            BodyDaily(type: "heart_rate", date: "2026-10-24", min: 55, avg: 70, max: 90, latest: 60, count: 40),
        ]
        let range = try! XCTUnwrap(RecoveryHeartRange(rows: rows, before: "2026-10-24"))
        XCTAssertEqual(range.value, "52–131")
        XCTAssertEqual(range.caption, "Lowest and highest, in bpm. Average 72 bpm.")
        XCTAssertNil(RecoveryHeartRange(rows: rows, before: "2026-10-26"))
    }

    // MARK: Fixtures

    private func row(_ type: String, _ date: String, avg: Double, latest: Double? = nil) -> BodyDaily {
        BodyDaily(type: type, date: date, min: avg - 4, avg: avg, max: avg + 4, latest: latest, count: 3)
    }

    private func today(drivers: [Driver]) -> TodayDTO {
        let pillar = PillarScore(score: 70, drivers: [])
        return TodayDTO(
            date: "2026-10-24", readiness: 70, decision: .maintain, calibrating: false,
            pillars: Pillars(sleep: pillar, recovery: PillarScore(score: 44, drivers: drivers), load: pillar),
            overridesApplied: [], confidence: "high", missing: [], sleepPending: nil,
            advisor: AdvisorNote(decision: .maintain, why: [], prescription: "", ifIgnored: "", source: "template")
        )
    }

    private func baseline(today: Double?, band: (Double, Double)?, position: MetricPosition?) -> MetricBaselineDTO {
        MetricBaselineDTO(
            today: today, baseline30d: band.map { ($0.0 + $0.1) / 2 },
            neutralBand: band.map { NeutralBandDTO(low: $0.0, high: $0.1) },
            recent14d: [], goodDirection: "up", position: position
        )
    }

    private func baselines(hrv: MetricBaselineDTO? = nil, restingHr: MetricBaselineDTO? = nil) -> TodayBaselinesDTO {
        let quiet = baseline(today: nil, band: nil, position: nil)
        return TodayBaselinesDTO(hrv: hrv ?? quiet, restingHr: restingHr ?? quiet, sleepHours: quiet, load7d: quiet)
    }
}
