import XCTest
@testable import ReadinessCoach

/// The Poster Sleep screen's words and marks, from the nights the server sent.
final class PosterSleepTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    /// A night dated `date`; `start` and `end` are full ISO instants.
    private func night(
        _ date: String, hours: Double, start: String?, end: String?,
        stages: (deep: Double, rem: Double, core: Double, awake: Double) = (1, 1.5, 4, 0.5),
        timeline: String = "null"
    ) throws -> SleepDay {
        let quote = { (value: String?) in value.map { "\"\($0)\"" } ?? "null" }
        return try JSONDecoder().decode(SleepDay.self, from: Data("""
        {"date":"\(date)","durationHours":\(hours),"restorativeHours":\(stages.deep + stages.rem),
         "sleepStart":\(quote(start)),"sleepEnd":\(quote(end)),
         "stages":{"deep":\(stages.deep),"rem":\(stages.rem),"core":\(stages.core),"awake":\(stages.awake)},
         "timeline":\(timeline)}
        """.utf8))
    }

    /// Six usual nights asleep 11:00–11:10 PM and up at 7:00 AM, then a late
    /// night on Oct 21: asleep 12:52 AM, up 7:06 AM, REM short, two wake-ups.
    private func lateWeek() throws -> [SleepDay] {
        let onsets = ["23:00", "23:05", "23:10", "23:00", "23:05", "23:10"]
        var days = try onsets.enumerated().map { index, time in
            let date = "2026-10-\(15 + index)"
            return try night(date, hours: 7.5, start: "2026-10-\(14 + index)T\(time):00Z", end: "\(date)T07:00:00Z")
        }
        let timeline = """
        [{"stage":"core","startAt":"2026-10-21T00:52:00Z","endAt":"2026-10-21T02:00:00Z","hours":1.13},
         {"stage":"awake","startAt":"2026-10-21T02:00:00Z","endAt":"2026-10-21T02:06:00Z","hours":0.1},
         {"stage":"deep","startAt":"2026-10-21T02:06:00Z","endAt":"2026-10-21T03:00:00Z","hours":0.9},
         {"stage":"core","startAt":"2026-10-21T03:00:00Z","endAt":"2026-10-21T04:57:00Z","hours":1.95},
         {"stage":"awake","startAt":"2026-10-21T04:57:00Z","endAt":"2026-10-21T04:59:00Z","hours":0.03},
         {"stage":"rem","startAt":"2026-10-21T04:59:00Z","endAt":"2026-10-21T05:47:00Z","hours":0.8},
         {"stage":"core","startAt":"2026-10-21T05:47:00Z","endAt":"2026-10-21T07:06:00Z","hours":1.32}]
        """
        days.append(try night(
            "2026-10-21", hours: 6.2, start: "2026-10-21T00:52:00Z", end: "2026-10-21T07:06:00Z",
            stages: (1, 0.8, 4.4, 0.13), timeline: timeline
        ))
        return days
    }

    // MARK: Times of night

    func testTimesOfNightCountFromTheNoonBefore() {
        XCTAssertEqual(SleepPosterModel.minutes("2026-10-20T23:05:00Z", night: "2026-10-21", timeZone: utc), 665)
        XCTAssertEqual(SleepPosterModel.minutes("2026-10-21T00:52:00Z", night: "2026-10-21", timeZone: utc), 772)
        XCTAssertEqual(SleepPosterModel.minutes("2026-10-21T07:06:30Z", night: "2026-10-21", timeZone: utc), 1146)
        XCTAssertNil(SleepPosterModel.minutes(nil, night: "2026-10-21", timeZone: utc))
        XCTAssertNil(SleepPosterModel.minutes("bad", night: "2026-10-21", timeZone: utc))
        XCTAssertNil(SleepPosterModel.minutes("2026-10-21T00:52:00Z", night: "bad", timeZone: utc))
        // The month boundary rolls back to the last day of the previous month.
        XCTAssertEqual(SleepPosterModel.minutes("2026-10-31T23:00:00Z", night: "2026-11-01", timeZone: utc), 660)
        // The local zone decides the clock time.
        let newYork = TimeZone(identifier: "America/New_York")!
        XCTAssertEqual(SleepPosterModel.minutes("2026-10-21T03:05:00Z", night: "2026-10-21", timeZone: newYork), 665)
    }

    func testTimesOfNightReadTheClockAcrossDaylightSaving() throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        // Clocks fell back at 2 AM on Nov 1, 2026: 12:05Z is 7:05 AM EST.
        XCTAssertEqual(SleepPosterModel.minutes("2026-11-01T12:05:00Z", night: "2026-11-01", timeZone: newYork), 1145)
        XCTAssertEqual(SleepPosterModel.minutes("2026-11-01T03:00:00Z", night: "2026-11-01", timeZone: newYork), 660)
        // Clocks sprang forward at 2 AM on Mar 8, 2026: 11:05Z is 7:05 AM EDT.
        XCTAssertEqual(SleepPosterModel.minutes("2026-03-08T11:05:00Z", night: "2026-03-08", timeZone: newYork), 1145)
        XCTAssertEqual(SleepPosterModel.minutes("2026-03-08T04:00:00Z", night: "2026-03-08", timeZone: newYork), 660)

        // Back from clock minutes to the instant, on both kinds of night.
        let iso = ISO8601DateFormatter()
        XCTAssertEqual(SleepPosterModel.date(1145, night: "2026-11-01", timeZone: newYork), iso.date(from: "2026-11-01T12:05:00Z"))
        XCTAssertEqual(SleepPosterModel.date(1145, night: "2026-03-08", timeZone: newYork), iso.date(from: "2026-03-08T11:05:00Z"))
        XCTAssertEqual(SleepPosterModel.date(665, night: "2026-10-21", timeZone: utc), iso.date(from: "2026-10-20T23:05:00Z"))

        // A usual 7:00 AM wake stays 7:00 AM on the night the clocks change.
        let wakes = ["2026-10-27", "2026-10-28", "2026-10-29", "2026-10-30", "2026-10-31"]
        var days = try wakes.map { date in
            try night(date, hours: 8, start: nil, end: "\(date)T11:00:00Z")
        }
        days.append(try night("2026-11-01", hours: 8, start: "2026-11-01T03:00:00Z", end: "2026-11-01T12:00:00Z"))
        let poster = try XCTUnwrap(SleepPoster(days: days, currentDay: "2026-11-01", timeZone: newYork))
        XCTAssertEqual(poster.usualWake, 1140)
        XCTAssertEqual(poster.wake, 1140)
        XCTAssertEqual(poster.nightHeader, "Last night · 11:00 PM – 7:00 AM")
    }

    func testClocksSpansAndDurations() {
        XCTAssertEqual(SleepPosterModel.clock(665), "11:05 PM")
        XCTAssertEqual(SleepPosterModel.clock(720), "12:00 AM")
        XCTAssertEqual(SleepPosterModel.clock(0), "12:00 PM")
        XCTAssertEqual(SleepPosterModel.clock(1146), "7:06 AM")
        XCTAssertEqual(SleepPosterModel.clock(-30), "11:30 AM")
        XCTAssertEqual(SleepPosterModel.shortClock(665), "11:05")
        XCTAssertEqual(SleepPosterModel.span(from: 772, to: 1146), "12:52 – 7:06 AM")
        XCTAssertEqual(SleepPosterModel.span(from: 672, to: 1146), "11:12 PM – 7:06 AM")
        XCTAssertEqual(SleepPosterModel.duration(372), "6h 12m")
        XCTAssertEqual(SleepPosterModel.duration(66), "1h 06m")
        XCTAssertEqual(SleepPosterModel.duration(47), "47m")
        XCTAssertEqual(SleepPosterModel.duration(-5), "0m")
        XCTAssertEqual(SleepPosterModel.stickerDuration(372), "6:12")
        XCTAssertEqual(SleepPosterModel.stickerDuration(47), "0:47")
        XCTAssertEqual(SleepPosterModel.wholeMinutes(6.2), 372)
    }

    // MARK: Usual

    func testUsualIsTheMedianRoundedToFiveMinutesAfterFiveNights() {
        XCTAssertNil(SleepPosterModel.usual([660, 665, 670, 675]))
        XCTAssertEqual(SleepPosterModel.usual([660, 661, 663, 700, 702]), 665)
        XCTAssertEqual(SleepPosterModel.usual([660, 660, 665, 665, 670, 670]), 665)
        XCTAssertEqual(SleepPosterModel.usual([662, 662, 662, 662, 662]), 660)
    }

    func testUsualRangeIsTheMiddleHalfByNearestRank() {
        XCTAssertNil(SleepPosterModel.usualRange([1, 2, 3, 4]))
        XCTAssertEqual(SleepPosterModel.usualRange([50, 10, 40, 20, 30]), 20...40)
        XCTAssertEqual(SleepPosterModel.usualRange([10, 20, 30, 40, 50, 60, 70, 80]), 20...60)
        XCTAssertEqual(SleepPosterModel.usualRange([90, 90, 90, 90, 90]), 90...90)
    }

    // MARK: The latest night

    func testALateNightAgainstYourUsual() throws {
        let poster = try XCTUnwrap(SleepPoster(days: lateWeek(), currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.night.date, "2026-10-21")
        XCTAssertEqual(poster.nightName, "Last night")
        XCTAssertEqual(poster.asleepMinutes, 372)
        XCTAssertEqual(poster.onset, 772)
        XCTAssertEqual(poster.wake, 1146)
        XCTAssertEqual(poster.usualOnset, 665, "from the earlier nights only")
        XCTAssertEqual(poster.usualWake, 1140)
        XCTAssertEqual(poster.minutesLate, 107)
        XCTAssertTrue(poster.isLate)

        XCTAssertEqual(poster.headline.lines, ["Tonight,", "asleep by", "11:05"])
        XCTAssertEqual(poster.headline.highlight, 2)
        XCTAssertEqual(poster.headline.spoken, "Tonight, asleep by 11:05 PM")
        XCTAssertTrue(poster.stickerShowsHours)
        XCTAssertEqual(poster.lede, "You fell asleep at 12:52 AM, 1h 47m past your usual 11:05 PM, and REM came up short.")
        XCTAssertEqual(poster.nightHeader, "Last night · 12:52 – 7:06 AM")

        let window = try XCTUnwrap(poster.lateWindow)
        XCTAssertEqual(window.lowerBound, ISO8601DateFormatter().date(from: "2026-10-20T23:05:00Z"))
        XCTAssertEqual(window.upperBound, ISO8601DateFormatter().date(from: "2026-10-21T00:52:00Z"))

        let tonight = try XCTUnwrap(poster.tonight)
        XCTAssertEqual(tonight.title, "Asleep by 11:05 PM")
        XCTAssertEqual(tonight.body, "That's when you usually fall asleep. Waking at your usual 7:00 AM would give you about 7h 55m.")

        XCTAssertTrue(poster.accessibilitySummary.contains("1h 47m later than your usual 11:05 PM"))
    }

    func testStagesAgainstYourUsualRange() throws {
        let poster = try XCTUnwrap(SleepPoster(days: lateWeek(), currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.stages.map(\.stage), [.rem, .deep, .core, .awake])
        let rem = poster.stages[0]
        XCTAssertEqual(rem.minutes, 48)
        XCTAssertEqual(rem.usual, 90...90)
        XCTAssertEqual(rem.tag, .low)
        XCTAssertTrue(rem.isWorse)
        XCTAssertEqual(poster.caption(for: rem), "Usually about 1h 30m.")

        let core = poster.stages[2]
        XCTAssertEqual(core.tag, .high)
        XCTAssertFalse(core.isWorse, "more core sleep isn't worse")

        let awake = poster.stages[3]
        XCTAssertEqual(awake.tag, .low)
        XCTAssertFalse(awake.isWorse, "less time awake isn't worse")
        XCTAssertEqual(poster.wakes, SleepPoster.Wakes(count: 2, longest: 6, only: nil))
        XCTAssertEqual(poster.caption(for: awake), "Usually about 30m. 2 wake-ups, longest 6m.")
        XCTAssertEqual(poster.shortStages, [.rem])
        XCTAssertFalse(poster.awakeLong)
    }

    func testFewNightsShowHoursAndSharesInsteadOfUsuals() throws {
        let days = try Array(lateWeek().suffix(3))
        let poster = try XCTUnwrap(SleepPoster(days: days, currentDay: "2026-10-22", timeZone: utc))
        XCTAssertNil(poster.usualOnset)
        XCTAssertNil(poster.lateWindow)
        XCTAssertNil(poster.tonight)
        XCTAssertFalse(poster.stickerShowsHours)
        XCTAssertEqual(poster.nightName, "Night of Oct 20")
        XCTAssertEqual(poster.headline.lines, ["Night of", "Oct 20,", "6h 12m", "asleep."])
        XCTAssertEqual(poster.headline.highlight, 2)
        XCTAssertEqual(poster.headline.spoken, "Night of Oct 20, 6h 12m asleep.")
        XCTAssertEqual(poster.lede, "On the night of Oct 20 you fell asleep at 12:52 AM and woke at 7:06 AM.")
        XCTAssertEqual(poster.stages.map(\.tag), [nil, nil, nil, nil])
        XCTAssertEqual(poster.caption(for: poster.stages[0]), "13% of the night.")
    }

    func testLedeAroundAndEarlierThanUsualAndWithoutTimes() throws {
        var days = try Array(lateWeek().dropLast())
        days.append(try night("2026-10-21", hours: 7.8, start: "2026-10-20T23:20:00Z", end: "2026-10-21T07:10:00Z"))
        let around = try XCTUnwrap(SleepPoster(days: days, currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(around.lede, "You fell asleep at 11:20 PM, around your usual 11:05 PM.")
        XCTAssertNil(around.lateWindow)

        days[days.count - 1] = try night("2026-10-21", hours: 8.5, start: "2026-10-20T22:20:00Z", end: "2026-10-21T07:00:00Z")
        let early = try XCTUnwrap(SleepPoster(days: days, currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(early.lede, "You fell asleep at 10:20 PM, 45m earlier than your usual 11:05 PM.")

        days[days.count - 1] = try night("2026-10-21", hours: 6, start: nil, end: nil, stages: (0.5, 0.5, 4.5, 2))
        let untimed = try XCTUnwrap(SleepPoster(days: days, currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(untimed.lede, "You slept 6h 00m, and REM and deep came up short.")
        XCTAssertEqual(untimed.nightHeader, "Last night")
        XCTAssertNil(untimed.wakes, "no timeline means no wake-up count")
        XCTAssertEqual(untimed.caption(for: untimed.stages[3]), "Usually about 30m.")
        XCTAssertTrue(untimed.awakeLong)
    }

    func testNoNightsMeansNoPoster() throws {
        XCTAssertNil(SleepPoster(days: [], currentDay: "2026-10-21"))
        let empty = try night("2026-10-21", hours: 0, start: nil, end: nil)
        XCTAssertNil(SleepPoster(days: [empty], currentDay: "2026-10-21"))
    }

    func testANightWithoutStagesHasNoStageRows() throws {
        let bare = try night("2026-10-21", hours: 7, start: "2026-10-20T23:00:00Z", end: "2026-10-21T06:00:00Z", stages: (0, 0, 0, 0))
        let poster = try XCTUnwrap(SleepPoster(days: [bare], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertTrue(poster.stages.isEmpty)
        XCTAssertTrue(poster.accessibilitySummary.hasSuffix("no stage data."))
    }

    func testOneWakeUpIsNamedWithItsTime() throws {
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T04:57:00Z","hours":5.95},
         {"stage":"awake","startAt":"2026-10-21T04:57:00Z","endAt":"2026-10-21T04:59:00Z","hours":0.03},
         {"stage":"core","startAt":"2026-10-21T04:59:00Z","endAt":"2026-10-21T06:00:00Z","hours":1},
         {"stage":"awake","startAt":"2026-10-21T06:00:00Z","endAt":"2026-10-21T06:20:00Z","hours":0.33}]
        """
        let day = try night("2026-10-21", hours: 7, start: "2026-10-20T23:00:00Z", end: "2026-10-21T06:00:00Z", timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.wakes, SleepPoster.Wakes(count: 1, longest: 2, only: 1017), "awake after waking isn't a wake-up")
        XCTAssertTrue(poster.caption(for: poster.stages[3]).hasSuffix("One wake-up at 4:57 AM, 2m."))
    }

    func testANapDoesNotStretchTheNight() throws {
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T14:00:00Z","endAt":"2026-10-20T14:30:00Z","hours":0.5},
         {"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T02:00:00Z","hours":3},
         {"stage":"awake","startAt":"2026-10-21T02:00:00Z","endAt":"2026-10-21T02:10:00Z","hours":0.17},
         {"stage":"deep","startAt":"2026-10-21T02:10:00Z","endAt":"2026-10-21T07:00:00Z","hours":4.83}]
        """
        // The server's start is the nap's, and its totals include it.
        let day = try night("2026-10-21", hours: 8.3, start: "2026-10-20T14:00:00Z", end: "2026-10-21T07:00:00Z",
                            stages: (4.83, 0, 3.5, 0.17), timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.onset, 660)
        XCTAssertEqual(poster.wake, 1140)
        XCTAssertEqual(poster.segments.count, 3, "the night block draws the night, not the nap")
        XCTAssertEqual(poster.wakes?.count, 1)
        // The night's time, without the nap.
        XCTAssertEqual(poster.asleepMinutes, 470)
        XCTAssertEqual(poster.stages.first { $0.stage == .core }?.minutes, 180)

        let fortnight = SleepFortnight(days: [day], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil, timeZone: utc)
        XCTAssertEqual(fortnight.nights.last?.onset, 660)

        // Blocks that don't meet aren't joined.
        let geometry = SleepNightGeometry(poster: poster, size: CGSize(width: 320, height: 134))
        XCTAssertEqual(geometry.connectors.count, 2)
    }

    func testWakeUpsNeedSleepOnBothSides() throws {
        let timeline = """
        [{"stage":"awake","startAt":"2026-10-20T22:40:00Z","endAt":"2026-10-20T23:00:00Z","hours":0.33},
         {"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T06:00:00Z","hours":7},
         {"stage":"awake","startAt":"2026-10-21T06:00:00Z","endAt":"2026-10-21T06:20:00Z","hours":0.33}]
        """
        // No sleep times from the server, so only the blocks can say.
        let day = try night("2026-10-21", hours: 7, start: nil, end: nil, timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.wakes, SleepPoster.Wakes(count: 0, longest: 0, only: nil))
    }

    func testANapLeavesTheNightShort() throws {
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T14:00:00Z","endAt":"2026-10-20T15:30:00Z","hours":1.5},
         {"stage":"core","startAt":"2026-10-21T00:00:00Z","endAt":"2026-10-21T06:00:00Z","hours":6}]
        """
        let day = try night("2026-10-21", hours: 7.5, start: "2026-10-20T14:00:00Z", end: "2026-10-21T06:00:00Z",
                            stages: (0, 0, 7.5, 0), timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.asleepMinutes, 360)
        XCTAssertEqual(poster.headline.spoken, "Last night, 6h 00m asleep.")
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil, timeZone: utc)
        XCTAssertEqual(fortnight.shortNights, 1, "six hours overnight is a short night, nap or not")
    }

    func testANapDoesntUndoTheInBedTotal() throws {
        // Stages are still syncing: 53 minutes overnight so far, but the
        // server counted the 8 hours in bed. Whether that took in the nap
        // isn't known, so the total stands.
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T15:00:00Z","endAt":"2026-10-20T15:20:00Z","hours":0.33},
         {"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-20T23:53:00Z","hours":0.88}]
        """
        let day = try night("2026-10-21", hours: 8, start: "2026-10-20T15:00:00Z", end: "2026-10-20T23:53:00Z",
                            stages: (0, 0, 1.21, 0), timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.asleepMinutes, 480)
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil, timeZone: utc)
        XCTAssertEqual(fortnight.shortNights, 0)
    }

    func testANapComesOffWithoutRounding() throws {
        // Seven hours overnight and a 25-second nap: the server rounds to 7.01 hours.
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T15:00:00Z","endAt":"2026-10-20T15:00:25Z","hours":0.01},
         {"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T06:00:00Z","hours":7}]
        """
        let day = try night("2026-10-21", hours: 7.01, start: "2026-10-20T15:00:00Z", end: "2026-10-21T06:00:00Z",
                            stages: (0, 0, 7.01, 0), timeline: timeline)
        XCTAssertEqual(SleepPosterModel.mainSleep(day).asleepMinutes, 420)
    }

    func testStrayAwakeBlocksComeOffTheAwakeRow() throws {
        let timeline = """
        [{"stage":"awake","startAt":"2026-10-20T15:00:00Z","endAt":"2026-10-20T16:00:00Z","hours":1},
         {"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T06:00:00Z","hours":7},
         {"stage":"awake","startAt":"2026-10-21T06:00:00Z","endAt":"2026-10-21T06:30:00Z","hours":0.5}]
        """
        let day = try night("2026-10-21", hours: 7, start: "2026-10-20T23:00:00Z", end: "2026-10-21T06:00:00Z",
                            stages: (0, 0, 7, 1.5), timeline: timeline)
        let sleep = SleepPosterModel.mainSleep(day)
        XCTAssertEqual(sleep.asleepMinutes, 420)
        XCTAssertEqual(sleep.stages.awake, 0.5, accuracy: 0.001)
    }

    func testAwakeBlocksAloneDontMakeANight() throws {
        let timeline = """
        [{"stage":"awake","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-20T23:30:00Z","hours":0.5},
         {"stage":"awake","startAt":"2026-10-21T03:00:00Z","endAt":"2026-10-21T03:20:00Z","hours":0.33}]
        """
        let day = try night("2026-10-21", hours: 6, start: nil, end: nil, timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertNil(poster.onset)
        XCTAssertNil(poster.wake)
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil, timeZone: utc)
        XCTAssertFalse(fortnight.hasSpans)
    }

    func testTwoSourcesForOneNapDontOutweighTheNight() throws {
        // Watch and phone both logged a 3-hour nap; the night is 5 hours from one source.
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T13:00:00Z","endAt":"2026-10-20T16:00:00Z","hours":3},
         {"stage":"core","startAt":"2026-10-20T13:00:00Z","endAt":"2026-10-20T16:00:00Z","hours":3},
         {"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T04:00:00Z","hours":5}]
        """
        let day = try night("2026-10-21", hours: 8, start: "2026-10-20T13:00:00Z", end: "2026-10-21T04:00:00Z", timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        XCTAssertEqual(poster.onset, 660)
        XCTAssertEqual(poster.asleepMinutes, 300)
    }

    func testOnlyMeetingBlocksAreJoined() throws {
        // Deep sits inside a coarse Core record; REM meets Deep; Awake follows a gap.
        let timeline = """
        [{"stage":"core","startAt":"2026-10-20T23:00:00Z","endAt":"2026-10-21T03:00:00Z","hours":4},
         {"stage":"deep","startAt":"2026-10-21T01:00:00Z","endAt":"2026-10-21T02:00:00Z","hours":1},
         {"stage":"rem","startAt":"2026-10-21T02:00:00Z","endAt":"2026-10-21T02:30:00Z","hours":0.5},
         {"stage":"awake","startAt":"2026-10-21T02:40:00Z","endAt":"2026-10-21T02:50:00Z","hours":0.17}]
        """
        let day = try night("2026-10-21", hours: 4, start: "2026-10-20T23:00:00Z", end: "2026-10-21T03:00:00Z", timeline: timeline)
        let poster = try XCTUnwrap(SleepPoster(days: [day], currentDay: "2026-10-21", timeZone: utc))
        let geometry = SleepNightGeometry(poster: poster, size: CGSize(width: 320, height: 134))
        XCTAssertEqual(geometry.connectors.count, 1)
    }

    func testLatenessAcrossTheDaylightSavingHour() throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        let iso = ISO8601DateFormatter()
        func late(_ onset: String, usual: Int, night: String) throws -> (Int, String) {
            let result = try XCTUnwrap(SleepPosterModel.lateness(try XCTUnwrap(iso.date(from: onset)), usual: usual, night: night, timeZone: newYork))
            return (result.minutes, iso.string(from: result.from))
        }
        // Clocks fell back at 2 AM on Nov 1, 2026, so 1:15 AM came twice.
        // At the second 1:45 AM, you're 30 minutes past the second 1:15 AM.
        XCTAssertEqual(try late("2026-11-01T06:45:00Z", usual: 795, night: "2026-11-01").0, 30)
        XCTAssertEqual(try late("2026-11-01T06:45:00Z", usual: 795, night: "2026-11-01").1, "2026-11-01T06:15:00Z")
        XCTAssertEqual(try late("2026-11-01T05:45:00Z", usual: 795, night: "2026-11-01").1, "2026-11-01T05:15:00Z")
        // Clocks sprang forward at 2 AM on Mar 8, 2026, so 2:30 AM never came;
        // it counts from the jump to 3:00 AM.
        XCTAssertEqual(try late("2026-03-08T07:00:00Z", usual: 870, night: "2026-03-08").0, 0)
        XCTAssertEqual(try late("2026-03-08T07:45:00Z", usual: 870, night: "2026-03-08").0, 45)
        // Lord Howe Island moves its clocks by 30 minutes. Back on Apr 5,
        // 2026: at the second 1:45 AM, you're 10 minutes past the second 1:35.
        let lordHowe = TimeZone(identifier: "Australia/Lord_Howe")!
        let back = try XCTUnwrap(SleepPosterModel.lateness(try XCTUnwrap(iso.date(from: "2026-04-04T15:15:00Z")),
                                                           usual: 815, night: "2026-04-05", timeZone: lordHowe))
        XCTAssertEqual(back.minutes, 10)
        XCTAssertEqual(SleepPosterModel.instants(815, night: "2026-04-05", timeZone: lordHowe).count, 2)
        // Forward on Oct 4, 2026, 2:00 to 2:30 AM: 2:15 never came, so a
        // 3:00 AM onset is 30 minutes past the jump, on the same night.
        let forward = try XCTUnwrap(SleepPosterModel.lateness(try XCTUnwrap(iso.date(from: "2026-10-03T16:00:00Z")),
                                                              usual: 855, night: "2026-10-04", timeZone: lordHowe))
        XCTAssertEqual(forward.minutes, 30)
        // A time before noon on a night after the spring change still reads
        // the clock as it was then: 1:55 AM EST on Mar 8, before the jump.
        XCTAssertEqual(SleepPosterModel.date(-605, night: "2026-03-09", timeZone: newYork), iso.date(from: "2026-03-08T06:55:00Z"))
        // Earlier than usual stays negative.
        XCTAssertEqual(try late("2026-10-21T02:30:00Z", usual: 660, night: "2026-10-21").0, -30)
    }

    // MARK: Two weeks

    func testAMidnightClockChangeKeepsTheNight() throws {
        // Havana springs forward at midnight, so Mar 8, 2026 began at 1 AM.
        // The next night, 11 PM to 7 AM, is still an eight-hour bar.
        let havana = TimeZone(identifier: "America/Havana")!
        XCTAssertEqual(SleepPosterModel.minutes("2026-03-09T03:00:00Z", night: "2026-03-09", timeZone: havana), 660)
        XCTAssertEqual(SleepPosterModel.minutes("2026-03-09T11:00:00Z", night: "2026-03-09", timeZone: havana), 1140)
        let day = try night("2026-03-09", hours: 8, start: "2026-03-09T03:00:00Z", end: "2026-03-09T11:00:00Z")
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-03-09", usualOnset: nil, usualWake: nil, timeZone: havana)
        XCTAssertFalse(fortnight.nights.last?.clocksWentBack ?? true)
        XCTAssertEqual(fortnight.nights.last?.barEnd, 1140)
    }

    func testAShortSleepAcrossAHalfHourFallBackIsMarked() throws {
        // Lord Howe: the first 1:55 AM to the second 1:40 AM, 15 minutes.
        let lordHowe = TimeZone(identifier: "Australia/Lord_Howe")!
        let day = try night("2026-04-05", hours: 0.25, start: "2026-04-04T14:55:00Z", end: "2026-04-04T15:10:00Z")
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-04-05", usualOnset: nil, usualWake: nil, timeZone: lordHowe)
        XCTAssertTrue(fortnight.nights.last?.clocksWentBack ?? false)
        XCTAssertTrue(fortnight.nightLabels[0].contains("after the clocks went back"))
    }

    func testASleepAcrossTheFallBackStillHasABar() throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        // 1:50 AM EDT to 1:35 AM EST: 45 minutes, though the clock reads earlier.
        let day = try night("2026-11-01", hours: 0.75, start: "2026-11-01T05:50:00Z", end: "2026-11-01T06:35:00Z")
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-11-01", usualOnset: nil, usualWake: nil, timeZone: newYork)
        let last = try XCTUnwrap(fortnight.nights.last)
        XCTAssertTrue(last.hasSpan)
        XCTAssertTrue(last.clocksWentBack)
        // A mark at onset, not a bar to 2:35 AM, a time the clock never read.
        XCTAssertEqual(last.barEnd, 830)
        XCTAssertTrue(fortnight.nightLabels[0].contains("asleep 1:50 AM to 1:35 AM after the clocks went back"))
        XCTAssertEqual(SleepFortnightGeometry(fortnight: fortnight, size: CGSize(width: 324, height: 160)).bars.count, 1)
    }

    func testTheLateLegendNeedsALateBar() throws {
        let day = try night("2026-10-21", hours: 6, start: "2026-10-21T00:52:00Z", end: nil)
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-10-21", usualOnset: 665, usualWake: 1140, timeZone: utc)
        XCTAssertTrue(fortnight.nights.last?.isLate ?? false)
        XCTAssertFalse(fortnight.hasLate)
    }

    func testAUsualThatWakesBeforeItSleepsHasNoLabel() {
        let fortnight = SleepFortnight(days: [], endingOn: "2026-10-21", usualOnset: 1140, usualWake: 660)
        XCTAssertNil(fortnight.usualLabel)
        XCTAssertFalse(fortnight.accessibilitySummary.contains("usually"))
        XCTAssertTrue(SleepFortnightGeometry(fortnight: fortnight, size: CGSize(width: 324, height: 160)).usualLines.isEmpty)
    }

    func testFortnightNightsReadOneByOne() throws {
        let fortnight = SleepFortnight(days: try lateWeek(), endingOn: "2026-10-21", usualOnset: 665, usualWake: 1140, timeZone: utc)
        XCTAssertEqual(fortnight.nightLabels.count, 7)
        XCTAssertEqual(
            fortnight.nightLabels.last,
            "\(RecoveryDates.longDate("2026-10-21")), asleep 12:52 AM to 7:06 AM, 6h 12m asleep, 30 minutes or more later than usual."
        )
    }

    func testANightWithoutLengthHasNoBar() throws {
        let day = try night("2026-10-21", hours: 0.5, start: "2026-10-21T01:00:00Z", end: "2026-10-21T01:00:30Z")
        let fortnight = SleepFortnight(days: [day], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil, timeZone: utc)
        XCTAssertFalse(fortnight.hasSpans)
        XCTAssertTrue(SleepFortnightGeometry(fortnight: fortnight, size: CGSize(width: 324, height: 160)).bars.isEmpty)
        XCTAssertTrue(fortnight.nightLabels[0].contains("no sleep times"))

        // Thirty seconds that cross a minute still show as a mark.
        let brief = try night("2026-10-21", hours: 0.5, start: "2026-10-21T01:00:45Z", end: "2026-10-21T01:01:15Z")
        let crossing = SleepFortnight(days: [brief], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil, timeZone: utc)
        XCTAssertTrue(crossing.hasSpans)
        XCTAssertFalse(crossing.nights.last?.clocksWentBack ?? true)
    }

    func testFortnightStats() throws {
        let fortnight = SleepFortnight(days: try lateWeek(), endingOn: "2026-10-21", usualOnset: 665, usualWake: 1140, timeZone: utc)
        XCTAssertEqual(fortnight.nights.count, 14)
        XCTAssertEqual(fortnight.nights.first?.date, "2026-10-08")
        XCTAssertEqual(fortnight.recorded.count, 7)
        XCTAssertTrue(fortnight.hasSpans)
        XCTAssertTrue(fortnight.hasLate)
        XCTAssertEqual(fortnight.nights.filter(\.isLate).map(\.date), ["2026-10-21"])
        XCTAssertEqual(fortnight.averageAsleep, 439)
        XCTAssertEqual(fortnight.averageOnset, Int((Double(660 + 665 + 670 + 660 + 665 + 670 + 772) / 7).rounded()))
        XCTAssertEqual(fortnight.onsetSpread, 112)
        XCTAssertEqual(fortnight.shortNights, 1)
        XCTAssertEqual(fortnight.usualLabel, "Your usual 11:05 PM – 7:00 AM")
        XCTAssertEqual(fortnight.axisLabels.map(\.index), [0, 7, 13])
        XCTAssertEqual(fortnight.axisLabels.last?.text, RecoveryDates.weekday("2026-10-21"))
        XCTAssertTrue(fortnight.accessibilitySummary.contains("7 recorded"))
        XCTAssertTrue(fortnight.accessibilitySummary.contains("1 night 30 minutes or more later than usual"))

        let lonely = SleepFortnight(days: [], endingOn: "2026-10-21", usualOnset: nil, usualWake: nil)
        XCTAssertTrue(lonely.recorded.isEmpty)
        XCTAssertFalse(lonely.hasSpans)
        XCTAssertNil(lonely.averageAsleep)
        XCTAssertNil(lonely.onsetSpread)
        XCTAssertNil(lonely.usualLabel)
    }

    // MARK: Geometry

    func testNightGeometryPutsTheLateStretchFirstOnTheAwakeLane() throws {
        let poster = try XCTUnwrap(SleepPoster(days: lateWeek(), currentDay: "2026-10-21", timeZone: utc))
        let size = CGSize(width: 320, height: 134)
        let geometry = SleepNightGeometry(poster: poster, size: size)
        XCTAssertEqual(geometry.lanes.map(\.stage), [.awake, .rem, .core, .deep])
        XCTAssertEqual(geometry.blocks.count, poster.segments.count)
        XCTAssertEqual(geometry.connectors.count, poster.segments.count - 1)
        let late = try XCTUnwrap(geometry.late)
        XCTAssertEqual(late.minX, SleepNightGeometry.labelWidth, accuracy: 0.01)
        XCTAssertEqual(late.minY, SleepNightGeometry.topPad, accuracy: 0.01)
        XCTAssertEqual(late.maxX, geometry.blocks[0].minX, accuracy: 0.01, "the late stretch ends where sleep begins")
        XCTAssertEqual(geometry.blocks.last?.maxX ?? 0, size.width - 4, accuracy: 0.01)
        XCTAssertTrue(geometry.ticks.allSatisfy { $0.x > SleepNightGeometry.labelWidth && $0.x < size.width })
        XCTAssertEqual(geometry.ticks.map(\.text), ["12 AM", "2 AM", "4 AM", "6 AM"])
    }

    func testFortnightGeometryLeavesMissingNightsEmpty() throws {
        let fortnight = SleepFortnight(days: try lateWeek(), endingOn: "2026-10-21", usualOnset: 665, usualWake: 1140, timeZone: utc)
        let geometry = SleepFortnightGeometry(fortnight: fortnight, size: CGSize(width: 324, height: 160))
        XCTAssertEqual(geometry.bars.map(\.index), Array(7...13))
        XCTAssertEqual(geometry.bars.filter(\.isLate).map(\.index), [13])
        XCTAssertEqual(geometry.domain, 600...1200)
        XCTAssertEqual(geometry.usualLines.count, 2)
        XCTAssertTrue(geometry.bars.allSatisfy { $0.rect.minY >= 0 && $0.rect.maxY <= 160 })
        XCTAssertEqual(geometry.hourLines.first?.text, "10 PM")
        XCTAssertEqual(SleepFortnightGeometry.hourText(720), "12 AM")
    }

    // MARK: Words

    func testNightNames() {
        XCTAssertEqual(SleepPosterModel.nightName("2026-10-21", currentDay: "2026-10-21"), "Last night")
        XCTAssertEqual(SleepPosterModel.nightName("2026-10-21", currentDay: "2026-10-23"), "Night of Oct 20")
        XCTAssertEqual(SleepPosterModel.nightName("2026-11-01", currentDay: "2026-11-03"), "Night of Oct 31")
    }
}
