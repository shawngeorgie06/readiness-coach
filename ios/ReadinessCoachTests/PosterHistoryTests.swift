import XCTest
@testable import ReadinessCoach

final class PosterHistoryTests: XCTestCase {
    private func point(
        _ date: String, _ readiness: Double, _ decision: Decision = .maintain,
        sleepScore: Double = 70, recovery: Double = 75, load: Double = 65,
        hours: Double? = 7.5, hrv: Double? = 60, strain: Double? = 8
    ) -> ReadinessPoint {
        ReadinessPoint(
            date: date, readiness: readiness, decision: decision,
            sleepScore: sleepScore, recoveryScore: recovery, loadScore: load, calibrating: false,
            sleepHours: hours, hrvMs: hrv, restingHrBpm: 52, strain: strain
        )
    }

    private func day(_ n: Int) -> String { String(format: "2026-10-%02d", n) }

    /// Oct 1–23 at 70 on good sleep, then a week at 58 with two short nights,
    /// lower HRV and a high-strain Thursday the 29th.
    private var month: [ReadinessPoint] {
        let before = (1...23).map { point(day($0), 70) }
        let week = (24...30).map { n in
            point(
                day(n), 58, sleepScore: 55, recovery: 70,
                hours: [25, 27].contains(n) ? 6 : 7.5,
                hrv: n == 30 ? 52 : 56,
                strain: n == 29 ? 15 : 8
            )
        }
        return before + week
    }

    // MARK: Headline and lede

    func testComparableRangeNamesTheWeekAgainstTheRest() throws {
        let poster = try XCTUnwrap(HistoryPoster(points: month.shuffled(), days: 30))
        XCTAssertEqual(poster.headline.lines, ["A good", "month,", "bad", "week."])
        XCTAssertEqual(poster.headline.highlight, 3)
        XCTAssertEqual(poster.headline.spoken, "A good month, bad week.")
        XCTAssertEqual(
            poster.lede,
            "Readiness averaged 70 before this week, then slid to 58 this week. "
                + "Sleep fell the most, down 15 points. "
                + "Two nights under 7 hours this week, plus a high-strain Thursday."
        )
        XCTAssertEqual(poster.sticker.top, "30-day")
        XCTAssertEqual(poster.sticker.value, "67")
        XCTAssertEqual(poster.rangeName, "30 days")
    }

    func testOneSavedDayReadsAsANewStart() throws {
        let poster = try XCTUnwrap(HistoryPoster(points: [point("2026-10-03", 72, hours: nil, strain: nil)], days: 7))
        XCTAssertEqual(poster.headline.lines, ["A new", "start."])
        XCTAssertEqual(poster.lede, "Readiness was 72 on Oct 3, the only saved day so far.")
        XCTAssertNil(HistoryPoster(points: [], days: 7))
    }

    func testShortRangeWithoutAComparisonGivesItsSpread() throws {
        let points = [point(day(1), 80, .push), point(day(2), 76, .push), point(day(3), 79, .push)]
        let poster = try XCTUnwrap(HistoryPoster(points: points, days: 7))
        XCTAssertEqual(poster.headline.lines, ["A strong", "week."])
        XCTAssertEqual(poster.lede, "Readiness averaged 78 over the last 7 days, from 76 to 80.")
    }

    // MARK: Slots and bands

    func testSlotsCoverTheRangeAndKeepGapsEmpty() throws {
        let points = [point(day(1), 60), point(day(4), 80, .push), point(day(7), 45, .recover)]
        let poster = try XCTUnwrap(HistoryPoster(points: points, days: 7))
        XCTAssertEqual(poster.slots.map(\.date), (1...7).map(day))
        XCTAssertEqual(poster.slots.map { $0.point != nil }, [true, false, false, true, false, false, true])
        XCTAssertEqual(poster.points.map(\.date), [day(1), day(4), day(7)])
        XCTAssertEqual(poster.bands, [
            .init(decision: .push, count: 1), .init(decision: .maintain, count: 1), .init(decision: .recover, count: 1),
        ])
    }

    func testRangeEndsOnTheRequestedDayWhenTodayIsPending() throws {
        // Asked on the 31st; the 31st's score isn't saved yet.
        let poster = try XCTUnwrap(HistoryPoster(points: month, days: 7, endingOn: "2026-10-31"))
        XCTAssertEqual(poster.slots.map(\.date), (25...31).map(day))
        XCTAssertNil(poster.slots.last?.point)
        XCTAssertEqual(poster.points.last?.date, day(30))
        // A stale requested day never pulls the range behind the newest saved day.
        let stale = try XCTUnwrap(HistoryPoster(points: month, days: 7, endingOn: "2026-10-20"))
        XCTAssertEqual(stale.slots.last?.date, day(30))
    }

    func testChartBandsNameScoreRangesNotCalls() throws {
        let poster = try XCTUnwrap(HistoryPoster(points: month, days: 30))
        let geometry = HistoryChartGeometry(poster: poster, size: CGSize(width: 300, height: 150))
        XCTAssertEqual(geometry.bandLabels.map(\.text), ["75+", "50–74", "UNDER 50"])
    }

    func testDaysOutsideTheRangeAreLeftOut() throws {
        let poster = try XCTUnwrap(HistoryPoster(points: month, days: 7))
        XCTAssertEqual(poster.points.first?.date, day(24))
        XCTAssertFalse(poster.marksThisWeek)
        XCTAssertEqual(poster.bands, [.init(decision: .maintain, count: 7)])
    }

    // MARK: Week by week

    func testWeeksAreFullBlocksEndingThisWeek() throws {
        let poster = try XCTUnwrap(HistoryPoster(points: month, days: 30))
        XCTAssertEqual(poster.weeks.map(\.label), ["Oct 3", "Oct 10", "Oct 17", "This week"])
        let week = try XCTUnwrap(poster.weeks.last)
        XCTAssertEqual(week.readiness, 58)
        XCTAssertTrue(week.readinessLow)
        XCTAssertFalse(week.sleepLow)
        XCTAssertFalse(poster.weeks[0].readinessLow)
        XCTAssertEqual(week.accessibilityLabel, "This week: readiness 58, low, sleep 7 hr 4 min.")
        // One week has nothing to compare.
        XCTAssertEqual(try XCTUnwrap(HistoryPoster(points: month, days: 7)).weeks, [])
    }

    // MARK: What moved it

    func testInputsCompareThisWeekWithBefore() throws {
        let poster = try XCTUnwrap(HistoryPoster(points: month, days: 30))
        XCTAssertEqual(poster.inputs.map(\.pillar), [.recovery, .sleep, .load])
        XCTAssertEqual(poster.inputs[0].value, "HRV 52 ms")
        XCTAssertEqual(poster.inputs[0].caption, "Down from a 60 ms average")
        XCTAssertEqual(poster.inputs[1].value, "7h 4m")
        XCTAssertEqual(poster.inputs[1].caption, "This week, vs 7h 30m before")
        XCTAssertEqual(poster.inputs[2].value, "Moderate")
        XCTAssertEqual(poster.inputs[2].caption, "One high-strain day, on Thursday")
        XCTAssertTrue(poster.inputs[2].bars)
        XCTAssertEqual(poster.inputs[0].series.count, 30)
        XCTAssertEqual(
            poster.inputs[2].accessibilityLabel,
            "Load, 25 percent of readiness. Moderate. One high-strain day, on Thursday."
        )
    }

    func testHRVBaselineLeavesOutTheLatestReading() throws {
        // No HRV this week; the latest reading (50) sits before it.
        let readings: [Int: Double] = [5: 60, 6: 60, 7: 50]
        let before = (1...7).map { n in point(day(n), 70, hrv: readings[n]) }
        let week = (8...14).map { point(day($0), 70, hrv: nil) }
        let poster = try XCTUnwrap(HistoryPoster(points: before + week, days: 14))
        XCTAssertEqual(poster.inputs[0].value, "HRV 50 ms")
        XCTAssertEqual(poster.inputs[0].caption, "Latest reading")
    }

    func testZeroStrainWeekDoesNotClaimNoTraining() throws {
        let points = (1...3).map { point(day($0), 70, strain: 0) }
        let poster = try XCTUnwrap(HistoryPoster(points: points, days: 7))
        XCTAssertEqual(poster.inputs[2].value, "None")
        XCTAssertEqual(poster.inputs[2].caption, "No workout strain this week")
    }

    func testTouchPicksTheNearerMarkAcrossAGap() throws {
        let points = [point(day(1), 60), point(day(3), 80)]
        let poster = try XCTUnwrap(HistoryPoster(points: points, days: 3))
        let width: CGFloat = 30 + HistoryChartGeometry.inset + HistoryChartGeometry.labelLane
        let geometry = HistoryChartGeometry(poster: poster, size: CGSize(width: width, height: 150))
        // Inside the empty middle slot, right of centre: the newer day is closer.
        XCTAssertEqual(HistoryChartGeometry.nearestPoint(atX: geometry.x(1) + 2, poster: poster, width: width)?.date, day(3))
        XCTAssertEqual(HistoryChartGeometry.nearestPoint(atX: geometry.x(1) - 2, poster: poster, width: width)?.date, day(1))
        XCTAssertEqual(HistoryChartGeometry.nearestPoint(atX: geometry.x(1), poster: poster, width: width)?.date, day(3))
    }

    func testInputsWithoutReadingsSayWhatIsMissing() throws {
        let points = [point(day(1), 60, hours: nil, hrv: nil, strain: nil), point(day(2), 62, hours: nil, hrv: nil, strain: nil)]
        let poster = try XCTUnwrap(HistoryPoster(points: points, days: 7))
        XCTAssertEqual(poster.inputs[0].value, "75 of 100")
        XCTAssertEqual(poster.inputs[0].caption, "Recovery score; no HRV recorded")
        XCTAssertEqual(poster.inputs[1].value, "—")
        XCTAssertEqual(poster.inputs[1].caption, "No sleep recorded")
        XCTAssertFalse(poster.inputs[1].hasSeries)
        XCTAssertEqual(poster.inputs[2].caption, "No workout data")
    }

    // MARK: Pattern

    func testPatternNeedsThreeNightsOnEachSide() throws {
        XCTAssertNil(try XCTUnwrap(HistoryPoster(points: month, days: 30)).pattern)
        let points = (1...6).map { n in point(day(n), n <= 3 ? 74 : 62, hours: n <= 3 ? 8 : 6) }
        let pattern = try XCTUnwrap(try XCTUnwrap(HistoryPoster(points: points, days: 7)).pattern)
        XCTAssertEqual(pattern.longNights, 3)
        XCTAssertEqual(pattern.longAverage, 74)
        XCTAssertEqual(pattern.shortAverage, 62)
        XCTAssertEqual(pattern.title, "Higher after seven hours.")
        XCTAssertEqual(String(HistoryPatternCard.body(pattern).characters), "After 3 nights of 7 hours or more, your readiness averaged  74 . After the other 3, it averaged  62 .")
        XCTAssertEqual(pattern.spoken, "After 3 nights of 7 hours or more, your readiness averaged 74. After the other 3, it averaged 62.")
    }

    // MARK: Chart geometry

    func testChartPlacesSlotsAndFindsTheNearestSavedDay() throws {
        let points = [point(day(1), 60), point(day(4), 80, .push), point(day(5), 82, .push), point(day(7), 45, .recover)]
        let poster = try XCTUnwrap(HistoryPoster(points: points, days: 7))
        let width: CGFloat = 70 + HistoryChartGeometry.inset + HistoryChartGeometry.labelLane
        let geometry = HistoryChartGeometry(poster: poster, size: CGSize(width: width, height: 150))
        XCTAssertEqual(geometry.x(0), HistoryChartGeometry.inset + 5)
        XCTAssertEqual(geometry.x(6), HistoryChartGeometry.inset + 65)
        // A gap breaks the line into runs; the last day is the end dot, not a push dot.
        XCTAssertEqual(geometry.runs.map(\.count), [1, 2, 1])
        XCTAssertEqual(geometry.pushDots.count, 2)
        XCTAssertEqual(geometry.end?.x, geometry.x(6))
        // Readings stay inside the plot, 75 above 50.
        XCTAssertLessThan(geometry.y(75), geometry.y(50))
        XCTAssertEqual(geometry.domain, 40...87)
        // Day 2 is empty: its touch goes to the saved day nearest it.
        let dayTwo = geometry.x(1)
        XCTAssertEqual(HistoryChartGeometry.nearestPoint(atX: dayTwo, poster: poster, width: width)?.date, day(1))
        XCTAssertEqual(HistoryChartGeometry.nearestPoint(atX: -50, poster: poster, width: width)?.date, day(1))
        XCTAssertEqual(HistoryChartGeometry.nearestPoint(atX: width + 50, poster: poster, width: width)?.date, day(7))
    }

    func testAxisLabelsSpaceDatesAndEndOnAWeekday() throws {
        let month = try XCTUnwrap(HistoryPoster(points: self.month, days: 30))
        let labels = HistoryChartGeometry.axisLabels(month.slots)
        XCTAssertEqual(labels.map(\.index), [0, 7, 14, 21, 29])
        XCTAssertEqual(labels.map(\.text), ["Oct 1", "Oct 8", "Oct 15", "Oct 22", "Fri"])
        let week = try XCTUnwrap(HistoryPoster(points: self.month, days: 7))
        XCTAssertEqual(HistoryChartGeometry.axisLabels(week.slots).map(\.index), [0, 3, 6])
    }

    func testBandBoxesShareWidthByCountButKeepTheirMinimum() {
        let widths = ProportionalRowLayout.widths(total: 312, minimums: [80, 80, 80], weights: [20, 9, 1], spacing: 6)
        XCTAssertEqual(widths.count, 3)
        XCTAssertEqual(widths[2], 80)
        XCTAssertEqual(widths.reduce(0, +) + 12, 312, accuracy: 0.001)
        XCTAssertGreaterThan(widths[0], widths[1])
        XCTAssertGreaterThanOrEqual(widths[1], 80)
    }

    func testRangeToggleUsesShortLabels() {
        XCTAssertEqual([7, 30, 90].map(HistoryRangeToggle.shortLabel), ["1W", "1M", "3M"])
    }
}
