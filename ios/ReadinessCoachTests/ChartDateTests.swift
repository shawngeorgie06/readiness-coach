import XCTest
@testable import ReadinessCoach

final class ChartDateTests: XCTestCase {
    func testDayKeepsTheServerCalendarDateInDeviceTimeZone() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day], from: ChartDate.day("2026-10-03"))
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 10)
        XCTAssertEqual(components.day, 3)
    }

    func testParsingFollowsTheCurrentTimeZoneAfterAChange() {
        for offset in [12 * 3600, -10 * 3600] {
            let zone = TimeZone(secondsFromGMT: offset)!
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let components = calendar.dateComponents([.year, .month, .day], from: ChartDate.day("2026-10-03", timeZone: zone))
            XCTAssertEqual(components.year, 2026)
            XCTAssertEqual(components.month, 10)
            XCTAssertEqual(components.day, 3)
        }
    }

    func testServerDayFormattingUsesGregorianParsingWithABuddhistDisplayCalendar() {
        let formatted = StatusLineModel.formattedDay("2026-10-03", locale: Locale(identifier: "en_US@calendar=buddhist"))
        XCTAssertTrue(formatted.contains("2569"), formatted)
        XCTAssertTrue(formatted.contains("Oct 3"), formatted)
    }

    func testSelectedServerDayRebasesAcrossTimeZones() {
        let east = TimeZone(secondsFromGMT: 12 * 3600)!
        let west = TimeZone(secondsFromGMT: -10 * 3600)!
        let selected = ChartDate.day("2026-10-03", timeZone: east)
        XCTAssertEqual(ChartDate.rebase(selected, from: east, to: west), ChartDate.day("2026-10-03", timeZone: west))
        XCTAssertNil(ChartDate.rebase(nil, from: east, to: west))
    }

    func testFreshnessUsesTheSameGregorianDayAsAPIRequests() {
        let now = Date(timeIntervalSince1970: 1_791_000_000)
        XCTAssertEqual(SyncFreshness.localCalendarDay(now: now), APIClient.deviceLocalDate(now: now))
    }

    func testISOSuffixKeepsTheSameCalendarDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = calendar.component(.day, from: ChartDate.day("2026-10-03T00:00:00Z"))
        XCTAssertEqual(day, 3)
    }

    // MARK: - Derived chart series after travel

    private let east = TimeZone(secondsFromGMT: 12 * 3600)!
    private let west = TimeZone(secondsFromGMT: -10 * 3600)!
    private let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func testSeriesIsReusedWhileZoneAndFetchAreUnchanged() {
        let derived = Derived<SeriesStamp, Int>()
        var builds = 0
        for _ in 0..<3 { _ = derived.series(days: 30, fetchedAt: fetchedAt, timeZone: east) { _ in builds += 1; return builds } }
        XCTAssertEqual(builds, 1)
        _ = derived.series(days: 30, fetchedAt: fetchedAt, timeZone: west) { _ in builds += 1; return builds }
        _ = derived.series(days: 7, fetchedAt: fetchedAt, timeZone: west) { _ in builds += 1; return builds }
        _ = derived.series(days: 7, fetchedAt: fetchedAt.addingTimeInterval(1), timeZone: west) { _ in builds += 1; return builds }
        XCTAssertEqual(builds, 4)
    }

    func testSleepAndTrendSeriesUseTheZoneTheyAreBuiltIn() {
        let night = SleepDetailResponse(days: 7, data: [])
        let sleep = Derived<SeriesStamp, SleepSeries>()
        _ = sleep.series(days: 7, fetchedAt: fetchedAt, timeZone: east) { SleepSeries(night, timeZone: $0) }
        var zones: [TimeZone] = []
        _ = sleep.series(days: 7, fetchedAt: fetchedAt, timeZone: west) { zones.append($0); return SleepSeries(night, timeZone: $0) }
        XCTAssertEqual(zones, [west])

        let trend = Derived<SeriesStamp, TrendSeries?>()
        _ = trend.series(days: 30, fetchedAt: fetchedAt, timeZone: east) { _ in nil }
        let rebuilt = trend.series(days: 30, fetchedAt: fetchedAt, timeZone: west) { TrendSeries([], timeZone: $0) }
        XCTAssertNotNil(rebuilt)
    }
}
