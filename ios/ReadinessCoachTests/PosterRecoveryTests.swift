import XCTest
@testable import ReadinessCoach

final class PosterRecoveryTests: XCTestCase {
    // MARK: Copy

    func testHeadlineFollowsTheScoreBandAndNamesAnEarlierScoredDay() {
        XCTAssertEqual(RecoveryPosterModel.headline(score: 82, scoredDay: "2026-10-24", currentDay: "2026-10-24").highlight, "fresh")
        XCTAssertEqual(RecoveryPosterModel.headline(score: 60, scoredDay: "2026-10-24", currentDay: "2026-10-24").highlight, "steady")
        let today = RecoveryPosterModel.headline(score: 44, scoredDay: "2026-10-24", currentDay: "2026-10-24")
        XCTAssertEqual([today.lead, today.highlight, today.tail], ["Heart's", "tired", "today."])
        let pending = RecoveryPosterModel.headline(score: 44, scoredDay: "2026-10-23", currentDay: "2026-10-24")
        XCTAssertEqual([pending.lead, pending.highlight, pending.tail], ["Heart was", "tired", "yesterday."])
        XCTAssertEqual(RecoveryPosterModel.headline(score: 44, scoredDay: "2026-10-21", currentDay: "2026-10-24").tail, "on Oct 21.")
    }

    func testCoachQuestionNamesTheScoredDay() {
        let scored = today(drivers: [])
        XCTAssertEqual(RecoveryPosterModel.coachQuestion(scored, currentDay: "2026-10-24"), "Why is my recovery 44 today?")
        XCTAssertEqual(RecoveryPosterModel.coachQuestion(scored, currentDay: "2026-10-25"), "Why was my recovery 44 yesterday?")
        XCTAssertNil(RecoveryPosterModel.dayName("2026-10-24", currentDay: "2026-10-24"))
        XCTAssertEqual(RecoveryPosterModel.dayName("2026-10-20", currentDay: "2026-10-24"), "Oct 20")
    }

    func testLedeComesFromMeasuredReadingsNotServerDrivers() {
        // The server's stand-in when HRV is missing: "HRV is 0ms vs ... 1ms".
        var t = today(drivers: [Driver(text: "HRV 0ms", detail: "Heart-rate variability is 0ms vs your 30-day average of 1ms (-100%).")])
        t.baselines = baselines(
            hrv: baseline(today: 41, band: (48, 55), position: .below),
            restingHr: baseline(today: 58, band: (55, 61), position: .within)
        )
        XCTAssertEqual(RecoveryPosterModel.lede(t), "HRV is 41 ms, under your usual 48–55. Resting heart rate is 58 bpm, within your usual 55–61.")
        t.baselines = baselines(restingHr: baseline(today: 66, band: (55, 61), position: .above))
        XCTAssertEqual(RecoveryPosterModel.lede(t), "No HRV reading yet. Resting heart rate is 66 bpm, over your usual 55–61.")
        t.baselines = baselines(hrv: baseline(today: 52, band: nil, position: nil))
        XCTAssertEqual(RecoveryPosterModel.lede(t), "HRV is 52 ms. No resting heart rate reading yet.")
        t.baselines = baselines()
        XCTAssertEqual(RecoveryPosterModel.lede(t), "No HRV or resting heart rate reading for this score yet.")
        XCTAssertEqual(RecoveryPosterModel.lede(today(drivers: [])), Pillar.recovery.summary + ".", "no baselines, no numbers")
    }

    // MARK: Recent strain and what helps

    private func day(_ date: String, hours: Double? = 7.5, hrv: Double? = 60, strain: Double? = 0) -> ReadinessPoint {
        ReadinessPoint(
            date: date, readiness: 60, decision: .maintain,
            sleepScore: 60, recoveryScore: 60, loadScore: 60, calibrating: false,
            sleepHours: hours, hrvMs: hrv, restingHrBpm: 55, strain: strain
        )
    }

    func testLedeStatesRecentStrainOnlyWhileRecoveryIsOff() {
        // Scored Saturday Oct 24: hard Thursday, short nights into Fri and Sat.
        let history = [
            day("2026-10-20", hours: 5, strain: 18), // outside both windows
            day("2026-10-22", strain: 16),
            day("2026-10-23", hours: 6),
            day("2026-10-24", hours: 6.5, strain: 20), // today's session can't explain this morning
        ]
        var t = today(drivers: [])
        t.baselines = baselines(
            hrv: baseline(today: 41, band: (48, 55), position: .below),
            restingHr: baseline(today: 58, band: (55, 61), position: .within)
        )
        XCTAssertEqual(
            RecoveryPosterModel.lede(t, history: history),
            "HRV is 41 ms, under your usual 48–55. Resting heart rate is 58 bpm, within your usual 55–61. "
                + "In the days before: two short nights and a high-strain Thursday."
        )
        XCTAssertEqual(RecoveryPosterModel.recentStrain(t, history: [day("2026-10-24", hours: 6)]), "In the days before: a short night.")
        XCTAssertEqual(
            RecoveryPosterModel.recentStrain(t, history: [day("2026-10-21", strain: 15), day("2026-10-23", strain: 14)]),
            "In the days before: two high-strain days."
        )
        XCTAssertNil(RecoveryPosterModel.recentStrain(t, history: [day("2026-10-24")]), "nothing to point at")
        // Within range: nothing added, however the days went.
        t.baselines = baselines(
            hrv: baseline(today: 52, band: (48, 55), position: .within),
            restingHr: baseline(today: 58, band: (55, 61), position: .within)
        )
        XCTAssertEqual(RecoveryPosterModel.lede(t, history: history), RecoveryPosterModel.lede(t))
        // A high resting heart rate counts as off.
        t.baselines = baselines(restingHr: baseline(today: 66, band: (55, 61), position: .above))
        XCTAssertEqual(RecoveryPosterModel.recentStrain(t, history: history), "In the days before: two short nights and a high-strain Thursday.")
    }

    func testHabitComparesHrvAfterFullAndShortNights() throws {
        let full = (1...4).map { day(String(format: "2026-10-%02d", $0), hours: 8, hrv: 62) }
        let short = (5...7).map { day(String(format: "2026-10-%02d", $0), hours: 6, hrv: 55) }
        let habit = try XCTUnwrap(RecoveryHabit(history: full + short + [day("2026-10-08", hours: nil, hrv: 90)]))
        XCTAssertEqual([habit.longNights, habit.shortNights, habit.longAverage, habit.shortAverage], [4, 3, 62, 55])
        XCTAssertEqual(habit.title, "One full night.")
        XCTAssertEqual(habit.body, "Your HRV has averaged 62 ms after 4 nights of 7 hours or more, and 55 ms after 3 shorter ones.")
        XCTAssertNil(RecoveryHabit(history: full + short.prefix(2)), "needs three short nights")
        let close = (5...7).map { day(String(format: "2026-10-%02d", $0), hours: 6, hrv: 60) }
        XCTAssertNil(RecoveryHabit(history: full + close), "a 2 ms gap isn't a pattern")
        XCTAssertNil(RecoveryHabit(history: []))
    }

    func testStreakTitleNeedsTwoDays() {
        XCTAssertNil(RecoveryPosterModel.streakTitle(0))
        XCTAssertNil(RecoveryPosterModel.streakTitle(1))
        XCTAssertEqual(RecoveryPosterModel.streakTitle(2), "Two days off your usual.")
        XCTAssertEqual(RecoveryPosterModel.streakTitle(9), "Nine days off your usual.")
        XCTAssertEqual(RecoveryPosterModel.streakTitle(12), "12 days off your usual.")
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

    func testTheServersCallOnlyCoversTheReadingItScored() {
        // /today scored a 40 ms UTC-morning reading; the local day's latest is 60.
        let rows = [row("hrv_sdnn", "2026-10-24", avg: 50, latest: 60)]
        let baselines = baselines(hrv: baseline(today: 40, band: (48, 55), position: .below))
        let readings = RecoveryReadings(metric: .hrv, rows: rows, baselines: baselines, scoredDay: "2026-10-24")
        XCTAssertFalse(readings.isOff(on: "2026-10-24"), "60 ms is judged against the band")

        // Close but different readings either side of a 47.50 ms cut.
        let near = RecoveryReadings(
            metric: .hrv, rows: [row("hrv_sdnn", "2026-10-24", avg: 47.6)],
            baselines: self.baselines(hrv: baseline(today: 47.4, band: (47.5, 55), position: .below)),
            scoredDay: "2026-10-24"
        )
        XCTAssertFalse(near.isOff(on: "2026-10-24"), "47.6 ms is not the 47.4 ms the server scored")
    }

    func testLedeShowsDecimalsWhenRoundingWouldContradictTheCall() {
        var t = today(drivers: [])
        t.baselines = baselines(restingHr: baseline(today: 61.87, band: (58.2, 61.8), position: .above))
        XCTAssertEqual(RecoveryPosterModel.lede(t), "No HRV reading yet. Resting heart rate is 61.9 bpm, over your usual 58.2–61.8.")
        t.baselines = baselines(restingHr: baseline(today: 61.83, band: (58.2, 61.8), position: .above))
        XCTAssertEqual(RecoveryPosterModel.lede(t), "No HRV reading yet. Resting heart rate is 61.83 bpm, over your usual 58.20–61.80.")
    }

    func testComparisonCaptionNamesAnEarlierScoredDay() {
        let caption = "Usually 48–55 ms."
        XCTAssertEqual(RecoveryPosterModel.comparisonCaption("No data today.", hasReading: false, scoredDay: "2026-10-23", currentDay: "2026-10-24"), "No data yesterday.")
        XCTAssertEqual(RecoveryPosterModel.comparisonCaption("No data today.", hasReading: false, scoredDay: "2026-10-24", currentDay: "2026-10-24"), "No data today.")
        XCTAssertEqual(RecoveryPosterModel.comparisonCaption(caption, hasReading: true, scoredDay: "2026-10-23", currentDay: "2026-10-24"), caption)
    }

    func testHeadStacksOnlyWhenTheHeadlineCantShrinkBesideTheSticker() {
        let layout = PosterHeadLayout()
        XCTAssertTrue(layout.sideBySide(width: 362, head: 390, sticker: 86), "half-size headline fits beside the sticker")
        XCTAssertFalse(layout.sideBySide(width: 335, head: 460, sticker: 112), "even half size is too wide")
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
        XCTAssertEqual(geometry.bandLabels.map(\.anchor), [.trailing, .trailing])
        XCTAssertLessThanOrEqual(band.maxX, 330 - RecoveryTrendGeometry.labelLane)
        // Off days sit under the band for HRV.
        XCTAssertGreaterThan(geometry.end!.y, band.maxY)
        XCTAssertTrue(geometry.endLabelBelow)
    }

    func testTightBandPushesItsLabelsApart() {
        let rows = [row("hrv_sdnn", "2026-10-23", avg: 18), row("hrv_sdnn", "2026-10-24", avg: 180)]
        let readings = RecoveryReadings(
            metric: .hrv, rows: rows,
            baselines: baselines(hrv: baseline(today: 180, band: (48, 55), position: .above)),
            scoredDay: "2026-10-24"
        )
        let geometry = RecoveryTrendGeometry(trend: RecoveryTrend(readings: readings, endingOn: "2026-10-24"), size: CGSize(width: 330, height: 132))
        XCTAssertEqual(geometry.bandLabels.map(\.anchor), [.bottomTrailing, .topTrailing])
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

    func testStreakRunsPastTheWeek() {
        let dates = TodayTrend.dates(endingOn: "2026-10-23", count: 9)
        let rows = dates.map { row("hrv_sdnn", $0, avg: 40) }
        let hrv = RecoveryReadings(metric: .hrv, rows: rows, baselines: baselines(hrv: baseline(today: nil, band: (48, 55), position: nil)), scoredDay: "2026-10-24")
        let rhr = RecoveryReadings(metric: .restingHr, rows: [], baselines: nil, scoredDay: nil)
        XCTAssertEqual(RecoveryWeekRow.streak(RecoveryWeekRow.week(hrv: hrv, restingHr: rhr, endingOn: "2026-10-24")), 6, "the table alone")
        XCTAssertEqual(RecoveryWeekRow.streak(hrv: hrv, restingHr: rhr, endingOn: "2026-10-24"), 9)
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
