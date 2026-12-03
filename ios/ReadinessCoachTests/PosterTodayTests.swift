import Accessibility
import XCTest
import UIKit
@testable import ReadinessCoach

final class PosterTodayTests: XCTestCase {
    // MARK: Fonts

    func testEveryPosterFontIsBundledAndRegistered() {
        let names = [PosterFont.displayName] + PosterFont.Weight.allCases.map(\.rawValue)
        for name in names {
            XCTAssertNotNil(UIFont(name: name, size: 12), "\(name) is not registered; check UIAppFonts")
        }
    }

    // MARK: Lede

    func testLedeJoinsTheAdvisorsEvidenceLines() {
        let t = today(why: ["  HRV is above your normal. ", "", "Sleep hit target."])
        XCTAssertEqual(TodayPosterModel.lede(t), "HRV is above your normal. Sleep hit target.")
    }

    func testLedeFallsBackToTheDecisionMeaning() {
        let t = today(decision: .recover, why: ["   "])
        XCTAssertEqual(TodayPosterModel.lede(t), Decision.recover.meaning)
    }

    // MARK: Drivers

    func testDriversAreNilWithoutBaselinesAndOrderedSleepFirst() {
        XCTAssertNil(TodayDriver.rows(from: nil))
        let rows = TodayDriver.rows(from: baselines())!
        XCTAssertEqual(rows.map(\.metric), [.sleepHours, .hrv, .restingHr, .load7d])
        XCTAssertEqual(rows.map(\.pillar), [.sleep, .recovery, .recovery, .load])
    }

    func testDriverTagsFollowTheServersPosition() {
        let rows = TodayDriver.rows(from: baselines(
            hrv: baseline(today: 40, normal: 52, band: (48, 55), good: "up", position: .below),
            restingHr: baseline(today: 58, normal: 52, band: (50, 54), good: "down", position: .above),
            sleep: baseline(today: 7.6, normal: 7.4, band: (7, 9), good: "up", position: .within),
            load: baseline(today: nil, normal: 4, band: nil, good: "none", position: nil)
        ))!
        let byMetric = Dictionary(uniqueKeysWithValues: rows.map { ($0.metric, $0) })
        XCTAssertEqual(byMetric[.hrv]?.tag, .low)
        XCTAssertEqual(byMetric[.restingHr]?.tag, .high)
        XCTAssertEqual(byMetric[.sleepHours]?.tag, .ok)
        XCTAssertNil(byMetric[.load7d]?.tag)
        // Low HRV and high resting HR are both bad for you; in range is not.
        XCTAssertTrue(byMetric[.hrv]!.alarm)
        XCTAssertTrue(byMetric[.restingHr]!.alarm)
        XCTAssertFalse(byMetric[.sleepHours]!.alarm)
        XCTAssertEqual(byMetric[.load7d]?.value, "—")
        XCTAssertEqual(byMetric[.load7d]?.caption, "No data today.")
    }

    func testLoadAboveItsBandIsNeverAlarmed() {
        let rows = TodayDriver.rows(from: baselines(
            load: baseline(today: 9, normal: 4, band: (3, 5), good: "none", position: .above)
        ))!
        let load = rows.first { $0.metric == .load7d }!
        XCTAssertEqual(load.tag, .high)
        XCTAssertFalse(load.alarm)
    }

    func testDriverCaptionGivesTheBandThenTheAverage() {
        let rows = TodayDriver.rows(from: baselines(
            hrv: baseline(today: 40, normal: 52, band: (48, 55), good: "up", position: .below),
            restingHr: baseline(today: 58, normal: nil, band: nil, good: "down", position: nil)
        ))!
        let hrv = rows.first { $0.metric == .hrv }!
        XCTAssertEqual(hrv.value, "40 ms")
        XCTAssertEqual(hrv.caption, "Usually 48–55 ms. 30-day average 52 ms.")
        let rhr = rows.first { $0.metric == .restingHr }!
        XCTAssertEqual(rhr.caption, "Not enough data for an average yet.")
        let sleep = rows.first { $0.metric == .sleepHours }!
        XCTAssertTrue(sleep.caption.hasPrefix("Target "), sleep.caption)
    }

    // MARK: Trend

    func testTrendAlignsBothSeriesToTheSameDaysAndKeepsGaps() {
        let trend = TodayTrend(
            endingOn: "2026-03-02",
            history: [point("2026-03-02", 71), point("2026-02-27", 64), point("2026-01-01", 10)],
            sleep: [night("2026-03-01", 7.5), night("2026-02-28", 0)],
            length: 5
        )
        XCTAssertEqual(trend.days.map(\.date), ["2026-02-26", "2026-02-27", "2026-02-28", "2026-03-01", "2026-03-02"])
        XCTAssertEqual(trend.days.map(\.readiness), [nil, 64, nil, nil, 71])
        // A zero-hour night is no data, not a bar.
        XCTAssertEqual(trend.days.map(\.sleepHours), [nil, nil, nil, 7.5, nil])
        XCTAssertEqual(trend.readinessAverage, 67.5)
        XCTAssertEqual(trend.sleepAverage, 7.5)
        XCTAssertTrue(trend.hasData)
    }

    func testTrendWithoutDataSaysSo() {
        let trend = TodayTrend(endingOn: "2026-03-02", history: nil, sleep: [])
        XCTAssertEqual(trend.days.count, 28)
        XCTAssertFalse(trend.hasData)
        XCTAssertFalse(trend.hasSleep)
        XCTAssertEqual(trend.accessibilitySummary, "Last 4 weeks, no data yet.")
    }

    func testTrendAxisLabelsWeeksThenToday() {
        let trend = TodayTrend(endingOn: "2026-03-28", history: nil, sleep: nil)
        let labels = trend.axisLabels
        XCTAssertEqual(labels.map(\.index), [0, 7, 14, 21, 27])
        XCTAssertEqual(labels.map(\.text), ["Mar 1", "Mar 8", "Mar 15", "Mar 22", "Today"])
    }

    func testTrendDatesCrossMonthAndYearBoundaries() {
        XCTAssertEqual(TodayTrend.dates(endingOn: "2026-01-01", count: 3), ["2025-12-30", "2025-12-31", "2026-01-01"])
        XCTAssertEqual(TodayTrend.dates(endingOn: "not a date", count: 3), [])
    }

    func testTrendGeometryKeepsReadinessAboveSleepAndBreaksAtGaps() {
        let trend = TodayTrend(
            endingOn: "2026-03-05",
            history: [point("2026-03-01", 60), point("2026-03-02", 70), point("2026-03-04", 50), point("2026-03-05", 80)],
            sleep: [night("2026-03-01", 6), night("2026-03-05", 8)],
            length: 5
        )
        let size = CGSize(width: 100, height: 126)
        let geometry = TodayTrendGeometry(trend: trend, size: size)

        XCTAssertEqual(geometry.readinessRuns.map(\.count), [2, 2], "the missing day splits the line")
        XCTAssertEqual(geometry.bars.count, 2)
        XCTAssertEqual(geometry.bars.map(\.isLast), [false, true])
        let lowestReadiness = geometry.readinessRuns.flatMap { $0 }.map(\.y).max()!
        let highestBar = geometry.bars.map(\.rect.minY).min()!
        XCTAssertLessThan(lowestReadiness, highestBar, "the readiness lane sits above the sleep bars")
        for bar in geometry.bars {
            XCTAssertEqual(bar.rect.maxY, size.height - 1, accuracy: 0.001)
        }
        // Inset 6 on each side: 88 / 5 = 17.6 per slot, last centre at 6 + 17.6 * 4.5.
        XCTAssertEqual(geometry.readinessEnd?.x ?? 0, 85.2, accuracy: 0.001)
        XCTAssertNotNil(geometry.sleepAverageY)
    }

    func testReadinessUsesTheWholeChartWithoutSleep() {
        let trend = TodayTrend(
            endingOn: "2026-03-02",
            history: [point("2026-03-01", 40), point("2026-03-02", 80)],
            sleep: nil,
            length: 2
        )
        let size = CGSize(width: 100, height: 126)
        let geometry = TodayTrendGeometry(trend: trend, size: size)
        XCTAssertTrue(geometry.bars.isEmpty)
        XCTAssertNil(geometry.sleepAverageY)
        let ys = geometry.readinessRuns.flatMap { $0 }.map(\.y)
        XCTAssertGreaterThan(ys.max()! - ys.min()!, size.height * 0.5, "the line is not squeezed into the top lane")
    }

    func testTrendEndingBeforeTodayNamesItsDate() {
        // Sleep pending: Today is still yesterday's score.
        let trend = TodayTrend(
            endingOn: "2026-03-28", history: [point("2026-03-28", 80)], sleep: nil, today: "2026-03-29"
        )
        XCTAssertFalse(trend.endsToday)
        XCTAssertEqual(trend.axisLabels.last?.text, "Mar 28")
        XCTAssertTrue(trend.accessibilitySummary.contains("Mar 28 80"), trend.accessibilitySummary)
        XCTAssertFalse(trend.accessibilitySummary.contains("today"))

        let current = TodayTrend(endingOn: "2026-03-29", history: nil, sleep: nil, today: "2026-03-29")
        XCTAssertTrue(current.endsToday)
        XCTAssertEqual(current.axisLabels.last?.text, "Today")
    }

    func testSleepOnlyTrendHasNoReadinessSeries() {
        let trend = TodayTrend(endingOn: "2026-03-02", history: [], sleep: [night("2026-03-02", 7)], length: 3)
        XCTAssertTrue(trend.hasData)
        XCTAssertFalse(trend.hasReadiness)
    }

    func testTrendStateSeparatesLoadingFromFailed() {
        typealias State = TodayTrendBlock.State
        let notRequested = State(history: nil, sleep: (true, true, false))
        XCTAssertTrue(notRequested.isLoading)
        XCTAssertFalse(notRequested.failed)

        let failed = State(history: (false, false, true), sleep: (true, true, false))
        XCTAssertFalse(failed.isLoading)
        XCTAssertTrue(failed.failed)

        // A failed refresh that still has older points shows them.
        let stale = State(history: (true, true, true), sleep: (true, true, false))
        XCTAssertFalse(stale.isLoading)
        XCTAssertFalse(stale.failed)

        // A cached response with nothing to draw doesn't hide the failure.
        let emptyStale = State(history: (true, false, true), sleep: (true, false, false))
        XCTAssertTrue(emptyStale.failed)

        // Loaded and empty, with no failure: the empty message, not loading.
        let empty = State(history: (true, false, false), sleep: (true, false, false))
        XCTAssertFalse(empty.isLoading)
        XCTAssertFalse(empty.failed)
    }

    func testChartDescriptorDescribesReadinessWithGaps() {
        let trend = TodayTrend(
            endingOn: "2026-03-03",
            history: [point("2026-03-01", 60), point("2026-03-03", 70)],
            sleep: [night("2026-03-02", 7.5)],
            length: 3
        )
        let descriptor = TodayTrendChartDescriptor(trend: trend).makeChartDescriptor()
        XCTAssertEqual(descriptor.series.map(\.name), ["Readiness"])
        XCTAssertEqual(descriptor.series[0].dataPoints.map(\.label), ["Readiness 60", "Readiness 70"])
        XCTAssertFalse(descriptor.series[0].isContinuous, "Mar 2 has no score; the line has a gap")
        XCTAssertEqual(descriptor.yAxis?.range, 0...100)

        let unbroken = TodayTrend(
            endingOn: "2026-03-02", history: [point("2026-03-01", 60), point("2026-03-02", 70)], sleep: nil, length: 3
        )
        XCTAssertTrue(TodayTrendChartDescriptor(trend: unbroken).makeChartDescriptor().series[0].isContinuous)
    }

    func testSleepOnlyChartDescriptorUsesHours() {
        let trend = TodayTrend(
            endingOn: "2026-03-02", history: [], sleep: [night("2026-03-01", 6), night("2026-03-02", 7.5)], length: 2
        )
        let descriptor = TodayTrendChartDescriptor(trend: trend).makeChartDescriptor()
        XCTAssertEqual(descriptor.series.map(\.name), ["Sleep"])
        XCTAssertEqual(descriptor.series[0].dataPoints.map(\.label), ["Sleep 6 hours", "Sleep 7 hr 30 min"])
        XCTAssertEqual(descriptor.yAxis?.title, "Sleep hours")
        XCTAssertEqual(descriptor.yAxis?.range, 0...8)
    }

    func testChartDescriptorUpdatesInPlace() {
        let old = TodayTrend(endingOn: "2026-03-02", history: [point("2026-03-02", 40)], sleep: nil, length: 2)
        let new = TodayTrend(endingOn: "2026-03-03", history: [point("2026-03-03", 80)], sleep: nil, length: 2)
        let descriptor = TodayTrendChartDescriptor(trend: old).makeChartDescriptor()
        TodayTrendChartDescriptor(trend: new).updateChartDescriptor(descriptor)
        XCTAssertEqual(descriptor.series[0].dataPoints.map(\.label), ["Readiness 80"])
        XCTAssertEqual(descriptor.summary, new.accessibilitySummary)
    }

    // MARK: Shared components

    func testPosterWarningTitlesAreInk() {
        XCTAssertEqual(StatusItem.offline.textColor(.poster), Poster.ink)
        XCTAssertEqual(StatusItem.offline.textColor(.dark), Palette.warn)
        XCTAssertEqual(StatusItem.healthCheck.textColor(.poster), Poster.ink)
    }

    func testStatusColorsFollowTheScreensInk() {
        XCTAssertEqual(StatusItem.offline.color(.poster), Poster.tomato)
        XCTAssertEqual(StatusItem.offline.color(.dark), Palette.warn)
        XCTAssertEqual(StatusItem.healthCheck.color(.poster), Poster.ink)
        XCTAssertEqual(StatusItem.aging(relative: "2h ago").color(.poster), Poster.inkSoft)
    }

    func testOnlyTodaysRootIsPoster() {
        let tabs = TabRouter(initial: AppTab.today.rawValue)
        XCTAssertTrue(tabs.isPoster)
        tabs.todayOnRoot = false
        XCTAssertFalse(tabs.isPoster, "History and Settings stay dark")
        tabs.todayOnRoot = true
        tabs.go(to: .train)
        XCTAssertFalse(tabs.isPoster)
    }

    // MARK: Fixtures

    private func today(decision: Decision = .maintain, why: [String]) -> TodayDTO {
        let pillar = PillarScore(score: 70, drivers: [])
        return TodayDTO(
            date: "2026-03-02", readiness: 70, decision: decision, calibrating: false,
            pillars: Pillars(sleep: pillar, recovery: pillar, load: pillar),
            overridesApplied: [], confidence: "high", missing: [], sleepPending: nil,
            advisor: AdvisorNote(decision: decision, why: why, prescription: "", ifIgnored: "", source: "template")
        )
    }

    private func point(_ date: String, _ readiness: Double) -> ReadinessPoint {
        ReadinessPoint(
            date: date, readiness: readiness, decision: .maintain,
            sleepScore: 70, recoveryScore: 70, loadScore: 70, calibrating: false
        )
    }

    private func night(_ date: String, _ hours: Double) -> SleepDay {
        SleepDay(
            date: date, durationHours: hours, restorativeHours: 0, sleepStart: nil, sleepEnd: nil,
            stages: SleepStages(deep: 0, rem: 0, core: 0, awake: 0), timeline: nil
        )
    }

    private func baseline(
        today: Double?, normal: Double?, band: (Double, Double)?, good: String, position: MetricPosition?
    ) -> MetricBaselineDTO {
        MetricBaselineDTO(
            today: today,
            baseline30d: normal,
            neutralBand: band.map { NeutralBandDTO(low: $0.0, high: $0.1) },
            recent14d: Array(repeating: nil, count: 13) + [today],
            goodDirection: good,
            position: position
        )
    }

    private func baselines(
        hrv: MetricBaselineDTO? = nil, restingHr: MetricBaselineDTO? = nil,
        sleep: MetricBaselineDTO? = nil, load: MetricBaselineDTO? = nil
    ) -> TodayBaselinesDTO {
        TodayBaselinesDTO(
            hrv: hrv ?? baseline(today: 52, normal: 52, band: (48, 55), good: "up", position: .within),
            restingHr: restingHr ?? baseline(today: 52, normal: 52, band: (50, 54), good: "down", position: .within),
            sleepHours: sleep ?? baseline(today: 7.5, normal: 7.4, band: (7, 9), good: "up", position: .within),
            load7d: load ?? baseline(today: 4, normal: 4, band: (3, 5), good: "none", position: .within)
        )
    }
}
