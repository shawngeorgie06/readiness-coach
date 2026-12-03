import Foundation

/// What the Poster Sleep screen says, derived from the nights the server sent.
/// The server has no sleep goal or bedtime the user chose, so every "usual"
/// here is the user's own history, never a fixed number of hours.
///
/// Times of night are wall-clock minutes after noon the day before the
/// night's date, in the given time zone: a night dated D runs from noon D-1
/// to noon D, so 11 PM is 660 and 7 AM is 1140, and medians don't break at
/// midnight. They read the clock, not elapsed time, so a daylight saving
/// change doesn't shift them by an hour.
enum SleepPosterModel {
    /// Nights needed before a usual time or a usual stage range is shown.
    static let minimumNights = 5

    /// The newest night with sleep recorded.
    static func latestNight(_ days: [SleepDay]) -> SleepDay? {
        days.filter { $0.durationHours > 0 }.max { $0.date < $1.date }
    }

    // MARK: Times of night

    /// Noon on the day before `day`, where the night dated `day` begins.
    static func nightStart(_ day: String, timeZone: TimeZone) -> Date? {
        noonParts(day).flatMap(calendar(timeZone).date(from:))
    }

    /// Year, month and day of the noon a night dated `day` begins at, 12:00.
    private static func noonParts(_ day: String) -> DateComponents? {
        let parts = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return DateComponents(year: parts[0], month: parts[1], day: parts[2] - 1, hour: 12)
    }

    /// A calendar with no clock changes, for counting days between dates.
    private static let fixed: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Whole minutes after the night's noon, or nil for a missing or unreadable time.
    static func minutes(_ iso: String?, night day: String, timeZone: TimeZone) -> Int? {
        PillarTime.parse(iso).flatMap { minutes($0, night: day, timeZone: timeZone) }
    }

    static func minutes(_ date: Date, night day: String, timeZone: TimeZone) -> Int? {
        // Days between the dates on the calendar, not between midnights:
        // where clocks change at midnight, a day can start at 1 AM.
        let local = calendar(timeZone).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard let noon = noonParts(day).flatMap(fixed.date(from:)),
              let today = fixed.date(from: DateComponents(year: local.year, month: local.month, day: local.day)),
              let days = fixed.dateComponents([.day], from: fixed.startOfDay(for: noon), to: today).day,
              let hour = local.hour, let minute = local.minute
        else { return nil }
        return days * 1440 + hour * 60 + minute - 720
    }

    /// The instant the clock reads `minutes` after the night's noon: the
    /// first one when clocks go back and the time comes twice, and the jump
    /// when they go forward past it.
    static func date(_ minutes: Int, night day: String, timeZone: TimeZone) -> Date? {
        instants(minutes, night: day, timeZone: timeZone).first
    }

    /// Every instant the clock reads `minutes` after the night's noon,
    /// earliest first: two when clocks go back and the time comes twice,
    /// and the moment of the jump when they go forward past it. Worked out
    /// from the zone's offsets around that time, whatever their size.
    static func instants(_ minutes: Int, night day: String, timeZone: TimeZone) -> [Date] {
        guard let noon = noonParts(day).flatMap(fixed.date(from:)) else { return [] }
        // The clock reading as if the zone were UTC. Each offset the zone uses
        // within a day of it gives a candidate; it counts if the zone really
        // uses that offset then.
        let reading = noon.addingTimeInterval(TimeInterval(minutes * 60))
        let offsets = Set([-86_400, 0, 86_400].map { timeZone.secondsFromGMT(for: reading.addingTimeInterval(TimeInterval($0))) })
        let candidates = offsets.map { (offset: $0, date: reading.addingTimeInterval(TimeInterval(-$0))) }
        let found = candidates.filter { timeZone.secondsFromGMT(for: $0.date) == $0.offset }.map(\.date).sorted()
        guard found.isEmpty, let earliest = candidates.map(\.date).min() else { return found }
        // The clocks jumped past it: the moment they did.
        return timeZone.nextDaylightSavingTimeTransition(after: earliest).map { [$0] } ?? []
    }

    /// How long after the clock last read `usual` you fell asleep at
    /// `start`, in real minutes, and that moment; negative when earlier.
    /// When clocks go back and the time comes twice, it's the later one
    /// before you fell asleep; when they go forward past it, it's the jump.
    static func lateness(_ start: Date, usual: Int, night day: String, timeZone: TimeZone) -> (minutes: Int, from: Date)? {
        let candidates = instants(usual, night: day, timeZone: timeZone)
        guard let first = candidates.first else { return nil }
        let from = candidates.filter { $0 <= start }.max() ?? first
        return (Int((start.timeIntervalSince(from) / 60).rounded(.down)), from)
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    // MARK: Sessions

    /// Stage blocks further apart than this are separate sleeps, like an
    /// afternoon nap and the night.
    static let sessionGap: TimeInterval = 90 * 60

    /// One night's main sleep and what it adds up to.
    struct NightSleep {
        let segments: [HypnogramSegment]
        let start: Date?
        let end: Date?
        /// The server's totals; with a nap or stray blocks set aside, the main
        /// run's own time asleep (unless the server counted time in bed) and
        /// the server's stage hours less the set-aside blocks.
        let asleepMinutes: Int
        let stages: SleepStages
    }

    /// The night's main sleep: the run of stage blocks with the most time
    /// asleep, and when it began and ended. With one run, the server's sleep
    /// times and totals stand; with a nap or stray awake blocks as well, the
    /// main run's asleep blocks set the times and the others come off the
    /// stage totals. Overlapping records from two sources count once.
    static func mainSleep(_ day: SleepDay) -> NightSleep {
        let all = HypnogramSegment.segments(day.timeline)
        var sessions: [[HypnogramSegment]] = []
        var reach: Date?
        for segment in all {
            if let last = reach, segment.start.timeIntervalSince(last) <= sessionGap, !sessions.isEmpty {
                sessions[sessions.count - 1].append(segment)
                reach = max(last, segment.end)
            } else {
                sessions.append([segment])
                reach = segment.end
            }
        }
        let serverTotals = (wholeMinutes(day.durationHours), day.stages)
        let sleeping = sessions.indices.filter { covered(sessions[$0].filter { $0.stage != .awake }) > 0 }
        // The later run wins a tie.
        guard let index = sleeping.max(by: {
            (covered(sessions[$0].filter { $0.stage != .awake }), $0) < (covered(sessions[$1].filter { $0.stage != .awake }), $1)
        }) else {
            // Nothing asleep in the blocks, so they can't say when you slept.
            return NightSleep(segments: all, start: PillarTime.parse(day.sleepStart), end: PillarTime.parse(day.sleepEnd),
                              asleepMinutes: serverTotals.0, stages: serverTotals.1)
        }
        let main = sessions[index]
        guard sessions.count > 1 else {
            return NightSleep(segments: main, start: PillarTime.parse(day.sleepStart), end: PillarTime.parse(day.sleepEnd),
                              asleepMinutes: serverTotals.0, stages: serverTotals.1)
        }
        let sleep = main.filter { $0.stage != .awake }
        let others = sessions.indices.filter { $0 != index }.flatMap { sessions[$0] }
        // When the server's total is the blocks' own (to its rounding), the
        // main run's blocks are the night. When it's more, the server fell
        // back to time in bed while stages sync; it can't say whether that
        // covered the nap, so its total stands.
        let fromBlocks = day.durationHours * 3600 <= covered(all.filter { $0.stage != .awake }) + 60
        let asleep = fromBlocks ? Int((covered(sleep) / 60).rounded()) : serverTotals.0
        func hours(_ stage: SleepStage, _ server: Double) -> Double {
            let setAside = others.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            return max(0, server - setAside / 3600)
        }
        let stages = day.stages
        return NightSleep(
            segments: main, start: sleep.first?.start, end: sleep.map(\.end).max(),
            asleepMinutes: asleep,
            stages: SleepStages(deep: hours(.deep, stages.deep), rem: hours(.rem, stages.rem),
                                core: hours(.core, stages.core), awake: hours(.awake, stages.awake))
        )
    }

    /// Seconds covered by `segments`, counting overlaps once.
    static func covered(_ segments: [HypnogramSegment]) -> TimeInterval {
        var total: TimeInterval = 0
        var open: (start: Date, end: Date)?
        for segment in segments.sorted(by: { $0.start < $1.start }) {
            if let run = open, segment.start <= run.end {
                open = (run.start, max(run.end, segment.end))
            } else {
                if let run = open { total += run.end.timeIntervalSince(run.start) }
                open = (segment.start, segment.end)
            }
        }
        if let run = open { total += run.end.timeIntervalSince(run.start) }
        return total
    }

    /// "11:05 PM" for minutes after noon.
    static func clock(_ minutes: Int) -> String {
        let time = clockParts(minutes)
        return "\(time.hour):\(pad(time.minute)) \(time.period)"
    }

    /// "11:05" with no AM or PM, for the headline.
    static func shortClock(_ minutes: Int) -> String {
        let time = clockParts(minutes)
        return "\(time.hour):\(pad(time.minute))"
    }

    /// "12:52 – 7:06 AM", or "11:12 PM – 7:06 AM" across noon or midnight.
    static func span(from start: Int, to end: Int) -> String {
        let (a, b) = (clockParts(start), clockParts(end))
        guard a.period == b.period else { return "\(clock(start)) – \(clock(end))" }
        return "\(a.hour):\(pad(a.minute)) – \(clock(end))"
    }

    private static func clockParts(_ minutes: Int) -> (hour: Int, minute: Int, period: String) {
        let time = ((720 + minutes) % 1440 + 1440) % 1440
        let hour24 = time / 60
        return ((hour24 + 11) % 12 + 1, time % 60, hour24 < 12 ? "AM" : "PM")
    }

    private static func pad(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    /// "6h 12m", "1h 06m", "47m".
    static func duration(_ minutes: Int) -> String {
        let total = max(0, minutes)
        guard total >= 60 else { return "\(total)m" }
        return "\(total / 60)h \(pad(total % 60))m"
    }

    /// "6:12", for the sticker.
    static func stickerDuration(_ minutes: Int) -> String {
        let total = max(0, minutes)
        return "\(total / 60):\(pad(total % 60))"
    }

    static func wholeMinutes(_ hours: Double) -> Int { max(0, Int((hours * 60).rounded())) }

    // MARK: Usual

    /// The median of `values`, rounded to five minutes so the times read
    /// cleanly; nil under `minimumNights`.
    static func usual(_ values: [Int]) -> Int? {
        guard values.count >= minimumNights else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2)
            ? Double(sorted[middle - 1] + sorted[middle]) / 2
            : Double(sorted[middle])
        return Int((median / 5).rounded()) * 5
    }

    /// The middle half of `values` (25th to 75th percentile, nearest rank);
    /// nil under `minimumNights`.
    static func usualRange(_ values: [Int]) -> ClosedRange<Int>? {
        guard values.count >= minimumNights else { return nil }
        let sorted = values.sorted()
        func rank(_ p: Double) -> Int {
            sorted[min(max(Int((p * Double(sorted.count)).rounded(.up)) - 1, 0), sorted.count - 1)]
        }
        return rank(0.25)...rank(0.75)
    }

    // MARK: Words

    /// "Last night" for the current day's night, else "the night of Oct 21",
    /// named by the evening it began.
    static func nightName(_ day: String, currentDay: String) -> String {
        guard day != currentDay else { return "Last night" }
        let evening = TodayTrend.dates(endingOn: day, count: 2).first ?? day
        return "Night of \(TodayTrend.shortDate(evening))"
    }

    /// What the sticker asks the coach, about the day the score is for.
    static func coachQuestion(_ today: TodayDTO, currentDay: String) -> String {
        guard today.date != currentDay else {
            return CoachPrompts.autoQuestion(for: .pillar(.sleep), today: today)
        }
        let score = Int(Pillar.sleep.score(in: today.pillars).score.rounded())
        return "Why was my sleep score \(score) \(RecoveryPosterModel.dayPhrase(today.date, currentDay: currentDay))?"
    }
}

/// The screen's reading of the nights: the latest night, its stages against
/// your usual, and your usual times.
struct SleepPoster {
    struct Stage: Equatable {
        enum Call: Equatable { case low, ok, high }

        let stage: SleepStage
        let minutes: Int
        let usual: ClosedRange<Int>?
        let share: Int?

        var call: Call? {
            guard let usual else { return nil }
            if minutes < usual.lowerBound { return .low }
            if minutes > usual.upperBound { return .high }
            return .ok
        }

        /// Off on the side that is worse for you: short on sleep stages, long awake.
        var isWorse: Bool {
            stage == .awake ? call == .high : call == .low
        }

        var tag: TodayDriver.Tag? {
            switch call {
            case .low: return .low
            case .high: return .high
            case .ok: return .ok
            case nil: return nil
            }
        }
    }

    struct Wakes: Equatable {
        let count: Int
        let longest: Int
        /// Minutes after noon of the only wake, when there was one.
        let only: Int?
    }

    let night: SleepDay
    let nightName: String
    let asleepMinutes: Int
    /// When you fell asleep and woke, in minutes after the night's noon.
    let onset: Int?
    let wake: Int?
    /// Your usual times, from the other nights loaded.
    let usualOnset: Int?
    let usualWake: Int?
    /// Order of the stage rows: REM, Deep, Core, Awake.
    let stages: [Stage]
    let segments: [HypnogramSegment]
    let wakes: Wakes?
    /// From your usual time to when you fell asleep, on nights 30 minutes or more late.
    let lateWindow: ClosedRange<Date>?
    let timeZone: TimeZone

    static let lateMinutes = 30
    static let stageOrder: [SleepStage] = [.rem, .deep, .core, .awake]

    init?(days: [SleepDay], currentDay: String, timeZone: TimeZone = .current) {
        guard let night = SleepPosterModel.latestNight(days) else { return nil }
        self.night = night
        self.timeZone = timeZone
        nightName = SleepPosterModel.nightName(night.date, currentDay: currentDay)
        let main = SleepPosterModel.mainSleep(night)
        asleepMinutes = main.asleepMinutes
        let (start, end) = (main.start, main.end)
        onset = start.flatMap { SleepPosterModel.minutes($0, night: night.date, timeZone: timeZone) }
        wake = end.flatMap { SleepPosterModel.minutes($0, night: night.date, timeZone: timeZone) }

        // Earlier nights only, so a late night doesn't pull its own usual later.
        let others = days.filter { $0.date < night.date && $0.durationHours > 0 }
            .map { (date: $0.date, sleep: SleepPosterModel.mainSleep($0)) }
        let otherTimes = others.map { day in
            (
                onset: day.sleep.start.flatMap { SleepPosterModel.minutes($0, night: day.date, timeZone: timeZone) },
                wake: day.sleep.end.flatMap { SleepPosterModel.minutes($0, night: day.date, timeZone: timeZone) }
            )
        }
        usualOnset = SleepPosterModel.usual(otherTimes.compactMap(\.onset))
        usualWake = SleepPosterModel.usual(otherTimes.compactMap(\.wake))

        let staged = others.map(\.sleep.stages).filter { Self.stageTotal($0) > 0 }
        let total = Self.stageTotal(main.stages)
        stages = total > 0 ? Self.stageOrder.map { stage in
            let hours = stage.hours(in: main.stages)
            return Stage(
                stage: stage,
                minutes: SleepPosterModel.wholeMinutes(hours),
                usual: SleepPosterModel.usualRange(staged.map { SleepPosterModel.wholeMinutes(stage.hours(in: $0)) }),
                share: Int((max(0, hours) / total * 100).rounded())
            )
        } : []

        segments = main.segments
        // A wake-up has sleep on both sides of it.
        let asleep = segments.filter { $0.stage != .awake }
        let inside: [HypnogramSegment]
        if let first = asleep.first?.start, let last = asleep.map(\.end).max() {
            inside = segments.filter { $0.stage == .awake && $0.start >= first && $0.end <= last }
        } else {
            inside = []
        }
        if segments.isEmpty {
            wakes = nil
        } else {
            let lengths = inside.map { Int(($0.end.timeIntervalSince($0.start) / 60).rounded()) }
            let only = inside.count == 1
                ? SleepPosterModel.minutes(inside[0].start, night: night.date, timeZone: timeZone)
                : nil
            wakes = Wakes(count: inside.count, longest: lengths.max() ?? 0, only: only)
        }

        var late: (minutes: Int, from: Date)?
        if let start, let usual = usualOnset {
            late = SleepPosterModel.lateness(start, usual: usual, night: night.date, timeZone: timeZone)
        }
        minutesLate = late?.minutes
        if let late, let start, late.minutes >= Self.lateMinutes {
            lateWindow = late.from...start
        } else {
            lateWindow = nil
        }
    }

    private static func stageTotal(_ stages: SleepStages) -> Double {
        SleepStage.allCases.reduce(0) { $0 + max(0, $1.hours(in: stages)) }
    }

    /// Real minutes past your usual time you fell asleep; negative when
    /// earlier. It matches the clock except across a daylight saving change.
    let minutesLate: Int?

    var isLate: Bool { (minutesLate ?? 0) >= Self.lateMinutes }

    /// Stages short of their usual range, in row order, for the lede.
    var shortStages: [SleepStage] { stages.filter { $0.stage != .awake && $0.isWorse }.map(\.stage) }

    var awakeLong: Bool { stages.contains { $0.stage == .awake && $0.isWorse } }

    // MARK: Head

    /// "Tonight, / asleep by / 11:05" with your usual time, else the latest
    /// night's hours: "Last night, / 6h 12m / asleep.", or "Night of / Oct 20,
    /// / 6h 12m / asleep." so no line outgrows the others at large text.
    var headline: (lines: [String], highlight: Int, spoken: String) {
        if let usualOnset {
            return (
                ["Tonight,", "asleep by", SleepPosterModel.shortClock(usualOnset)], 2,
                "Tonight, asleep by \(SleepPosterModel.clock(usualOnset))"
            )
        }
        let hours = SleepPosterModel.duration(asleepMinutes)
        let spoken = "\(nightName), \(hours) asleep."
        let prefix = "Night of "
        guard nightName.hasPrefix(prefix) else { return (["\(nightName),", hours, "asleep."], 1, spoken) }
        return (["Night of", "\(nightName.dropFirst(prefix.count)),", hours, "asleep."], 2, spoken)
    }

    /// The headline shows a time when there's a usual one, so the sticker
    /// carries the hours; otherwise the headline has the hours already.
    var stickerShowsHours: Bool { usualOnset != nil }

    /// "You fell asleep at 12:52 AM, 1h 47m past your usual 11:05 PM, and
    /// REM came up short."
    var lede: String {
        let prefix = nightName == "Last night" ? "You" : "On the \(nightName.lowercasedFirst) you"
        guard let onset else {
            return "\(prefix) slept \(SleepPosterModel.duration(asleepMinutes))\(stageClause)."
        }
        let fell = "\(prefix) fell asleep at \(SleepPosterModel.clock(onset))"
        guard let usualOnset, let late = minutesLate else {
            let woke = wake.map { " and woke at \(SleepPosterModel.clock($0))" } ?? ""
            return "\(fell)\(woke)."
        }
        let usual = SleepPosterModel.clock(usualOnset)
        let when: String
        if late >= Self.lateMinutes {
            when = "\(SleepPosterModel.duration(late)) past your usual \(usual)"
        } else if late <= -Self.lateMinutes {
            when = "\(SleepPosterModel.duration(-late)) earlier than your usual \(usual)"
        } else {
            when = "around your usual \(usual)"
        }
        return "\(fell), \(when)\(stageClause)."
    }

    private var stageClause: String {
        let short = shortStages.map { $0 == .rem ? "REM" : $0.title.lowercased() }
        if !short.isEmpty {
            let names = short.count == 1 ? short[0] : short.dropLast().joined(separator: ", ") + " and " + short.last!
            return ", and \(names) came up short"
        }
        return awakeLong ? ", and you were awake longer than usual" : ""
    }

    // MARK: Night block

    /// "Last night · 12:52 – 7:06 AM".
    var nightHeader: String {
        guard let onset, let wake else { return nightName }
        return "\(nightName) · \(SleepPosterModel.span(from: onset, to: wake))"
    }

    /// The caption under a stage row.
    func caption(for stage: Stage) -> String {
        var parts: [String] = []
        if let usual = stage.usual {
            parts.append(usual.lowerBound == usual.upperBound
                ? "Usually about \(SleepPosterModel.duration(usual.lowerBound))."
                : "Usually \(SleepPosterModel.duration(usual.lowerBound))–\(SleepPosterModel.duration(usual.upperBound)).")
        } else if let share = stage.share {
            parts.append("\(share)% of the night.")
        }
        if stage.stage == .awake, let wakes {
            switch wakes.count {
            case 0: parts.append("No wake-ups recorded.")
            case 1:
                let at = wakes.only.map { " at \(SleepPosterModel.clock($0))" } ?? ""
                parts.append("One wake-up\(at), \(SleepPosterModel.duration(wakes.longest)).")
            default: parts.append("\(wakes.count) wake-ups, longest \(SleepPosterModel.duration(wakes.longest)).")
            }
        }
        return parts.joined(separator: " ")
    }

    var accessibilitySummary: String {
        var parts = [nightName]
        if let onset, let wake {
            parts.append("asleep \(SleepPosterModel.clock(onset)) to \(SleepPosterModel.clock(wake))")
        }
        parts.append("\(SleepPosterModel.duration(asleepMinutes)) asleep")
        if isLate, let late = minutesLate, let usualOnset {
            parts.append("\(SleepPosterModel.duration(late)) later than your usual \(SleepPosterModel.clock(usualOnset))")
        }
        if segments.isEmpty || stages.isEmpty {
            parts.append("no stage data")
        } else {
            parts.append(stages.map { "\($0.stage.title) \(SleepPosterModel.duration($0.minutes))" }.joined(separator: ", "))
        }
        return parts.joined(separator: ", ") + "."
    }

    // MARK: Tonight

    /// "Asleep by 11:05 PM" and how long your usual wake gives you; nil
    /// without your usual times.
    var tonight: (title: String, body: String)? {
        guard let usualOnset else { return nil }
        let title = "Asleep by \(SleepPosterModel.clock(usualOnset))"
        guard let usualWake, usualWake > usualOnset else {
            return (title, "That's when you usually fall asleep.")
        }
        return (
            title,
            "That's when you usually fall asleep. Waking at your usual \(SleepPosterModel.clock(usualWake)) would give you about \(SleepPosterModel.duration(usualWake - usualOnset))."
        )
    }
}

/// The last 14 nights: when you slept each night, and the table under it.
struct SleepFortnight: Equatable {
    struct Night: Equatable {
        let date: String
        /// Minutes after the night's noon; nil for a night with no times.
        let onset: Int?
        let wake: Int?
        let asleepMinutes: Int?
        let isLate: Bool
        /// Real seconds from falling asleep to waking.
        var elapsed: TimeInterval? = nil
        /// The zone's offset from UTC fell between falling asleep and waking.
        var offsetFell = false

        /// Times that make a bar: both present, and the clock reads later at
        /// waking, or the clocks went back while you slept.
        var hasSpan: Bool {
            guard let onset, let wake, let elapsed, elapsed > 0 else { return false }
            return wake > onset || clocksWentBack
        }

        /// The clock read no later at waking than at falling asleep, because
        /// the clocks went back while you slept.
        var clocksWentBack: Bool {
            guard let onset, let wake, let elapsed, elapsed > 0 else { return false }
            return wake <= onset && offsetFell
        }

        /// Where the bar ends on the clock axis: the wake time. When the
        /// clocks went back the wake reads before onset, so the night shows as
        /// a mark at onset rather than a bar to a time the clock never read.
        var barEnd: Int? {
            guard hasSpan, let onset, let wake else { return nil }
            return clocksWentBack ? onset : wake
        }
    }

    static let length = 14
    static let shortNight = 7 * 60

    let nights: [Night]
    let usualOnset: Int?
    let usualWake: Int?

    init(days: [SleepDay], endingOn currentDay: String, usualOnset: Int?, usualWake: Int?, timeZone: TimeZone = .current) {
        let byDate = Dictionary(days.filter { $0.durationHours > 0 }.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        nights = TodayTrend.dates(endingOn: currentDay, count: Self.length).map { date in
            guard let day = byDate[date] else {
                return Night(date: date, onset: nil, wake: nil, asleepMinutes: nil, isLate: false)
            }
            let sleep = SleepPosterModel.mainSleep(day)
            let onset = sleep.start.flatMap { SleepPosterModel.minutes($0, night: date, timeZone: timeZone) }
            let wake = sleep.end.flatMap { SleepPosterModel.minutes($0, night: date, timeZone: timeZone) }
            var late = false
            if let start = sleep.start, let usualOnset,
               let lateness = SleepPosterModel.lateness(start, usual: usualOnset, night: date, timeZone: timeZone) {
                late = lateness.minutes >= SleepPoster.lateMinutes
            }
            var elapsed: TimeInterval?
            var offsetFell = false
            if let start = sleep.start, let end = sleep.end {
                elapsed = end.timeIntervalSince(start)
                offsetFell = timeZone.secondsFromGMT(for: end) < timeZone.secondsFromGMT(for: start)
            }
            return Night(date: date, onset: onset, wake: wake, asleepMinutes: sleep.asleepMinutes, isLate: late,
                         elapsed: elapsed, offsetFell: offsetFell)
        }
        self.usualOnset = usualOnset
        self.usualWake = usualWake
    }

    var recorded: [Night] { nights.filter { $0.asleepMinutes != nil } }
    var hasSpans: Bool { nights.contains(where: \.hasSpan) }
    /// Only late nights with a bar to color count for the legend.
    var hasLate: Bool { nights.contains { $0.isLate && $0.hasSpan } }

    /// Both usual times, waking after falling asleep.
    var usualSpan: (onset: Int, wake: Int)? {
        guard let usualOnset, let usualWake, usualWake > usualOnset else { return nil }
        return (usualOnset, usualWake)
    }

    var averageAsleep: Int? {
        let values = recorded.compactMap(\.asleepMinutes)
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    var averageOnset: Int? {
        let values = nights.compactMap(\.onset)
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    /// Latest minus earliest time you fell asleep; nil under two nights.
    var onsetSpread: Int? {
        let values = nights.compactMap(\.onset)
        guard values.count >= 2, let low = values.min(), let high = values.max() else { return nil }
        return high - low
    }

    var shortNights: Int { recorded.filter { ($0.asleepMinutes ?? 0) < Self.shortNight }.count }

    /// "Your usual 11:05 PM – 7:05 AM", or nil without both usual times.
    var usualLabel: String? {
        guard let usual = usualSpan else { return nil }
        return "Your usual \(SleepPosterModel.clock(usual.onset)) – \(SleepPosterModel.clock(usual.wake))"
    }

    /// Labels under the bars: the first night of each week, then the last night's weekday.
    var axisLabels: [(index: Int, text: String)] {
        guard !nights.isEmpty else { return [] }
        var labels = stride(from: 0, to: nights.count - 3, by: 7).map { ($0, TodayTrend.shortDate(nights[$0].date)) }
        labels.append((nights.count - 1, RecoveryDates.weekday(nights[nights.count - 1].date)))
        return labels
    }

    var accessibilitySummary: String {
        var parts = ["When you slept, last \(nights.count) nights", "\(recorded.count) recorded"]
        if let usual = usualSpan {
            parts.append("usually asleep \(SleepPosterModel.clock(usual.onset)) to \(SleepPosterModel.clock(usual.wake))")
        }
        let late = nights.filter(\.isLate).count
        if late > 0 { parts.append("\(late) \(late == 1 ? "night" : "nights") 30 minutes or more later than usual") }
        if let last = nights.last(where: \.hasSpan), let onset = last.onset, let wake = last.wake {
            parts.append("latest \(RecoveryDates.longDate(last.date)), \(SleepPosterModel.clock(onset)) to \(SleepPosterModel.clock(wake))")
        }
        return parts.joined(separator: ", ") + "."
    }

    /// One spoken line per recorded night, oldest first, for VoiceOver to
    /// step through the chart: "October 21, asleep 12:52 AM to 7:06 AM, 6h
    /// 12m asleep, 30 minutes or more later than usual."
    var nightLabels: [String] {
        recorded.map { night in
            var parts = [RecoveryDates.longDate(night.date)]
            if night.hasSpan, let onset = night.onset, let wake = night.wake {
                parts.append("asleep \(SleepPosterModel.clock(onset)) to \(SleepPosterModel.clock(wake))"
                    + (night.clocksWentBack ? " after the clocks went back" : ""))
            } else {
                parts.append("no sleep times")
            }
            parts.append("\(SleepPosterModel.duration(night.asleepMinutes ?? 0)) asleep")
            if night.isLate { parts.append("30 minutes or more later than usual") }
            return parts.joined(separator: ", ") + "."
        }
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
