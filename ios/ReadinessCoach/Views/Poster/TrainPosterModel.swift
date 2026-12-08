import Foundation

/// Calendar days as YYYY-MM-DD, counted in UTC so adding a day never lands on
/// a daylight-saving gap.
enum TrainDays {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private static let iso: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static let weekdayFormatter = formatter("EEEE")
    private static let shortWeekdayFormatter = formatter("EEE")
    private static let shortDateFormatter = formatter("MMM d")

    static func add(_ days: Int, to day: String) -> String {
        guard let date = iso.date(from: String(day.prefix(10))),
              let next = calendar.date(byAdding: .day, value: days, to: date)
        else { return day }
        return iso.string(from: next)
    }

    /// Whole days from `from` to `to`; nil when either isn't a day.
    static func distance(from: String, to: String) -> Int? {
        guard let a = iso.date(from: String(from.prefix(10))), let b = iso.date(from: String(to.prefix(10))) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    /// "Sunday".
    static func weekday(_ day: String) -> String {
        iso.date(from: day).map(weekdayFormatter.string(from:)) ?? day
    }

    /// "Sun".
    static func shortWeekday(_ day: String) -> String {
        iso.date(from: day).map(shortWeekdayFormatter.string(from:)) ?? day
    }

    /// "Nov 12".
    static func shortDate(_ day: String) -> String {
        iso.date(from: day).map(shortDateFormatter.string(from:)) ?? day
    }

    /// The local calendar day a workout started on.
    static func localDay(of iso: String, timeZone: TimeZone = .current) -> String? {
        guard let start = PillarTime.parse(iso) else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: start)
    }
}

/// What the Train card is about: today's planned session against today's
/// readiness. Nothing here predicts a score; it reads today's decision only.
enum TrainPlanState: Equatable {
    /// Nothing planned today.
    case none
    /// A hard session today while today's decision isn't Push: offer to move it.
    case suggest(PlannedSessionDTO, to: String)
    /// The hard session was moved off today.
    case moved(PlannedSessionDTO)
    /// The hard session stays on today although the decision isn't Push.
    case kept(PlannedSessionDTO, to: String)
    /// A session today that fits the day, or one we can't check without a score.
    case planned(PlannedSessionDTO)

    enum Kind: Hashable { case none, suggest, moved, kept, planned }

    var kind: Kind {
        switch self {
        case .none: return .none
        case .suggest: return .suggest
        case .moved: return .moved
        case .kept: return .kept
        case .planned: return .planned
        }
    }

    var plan: PlannedSessionDTO? {
        switch self {
        case .none: return nil
        case let .suggest(plan, _), let .moved(plan), let .kept(plan, _), let .planned(plan): return plan
        }
    }

    /// How many days ahead a move can go; the chart shows that far.
    static let horizon = 6

    /// `prefer` is the session the user last acted on, so the card stays on
    /// it (and its Undo) when more than one session is in play today. The
    /// others get rows of their own (`TrainPosterModel.otherToday`).
    static func of(plans: [PlannedSessionDTO], today: String, decision: Decision?, prefer: String? = nil) -> TrainPlanState {
        let todays = plans.filter { $0.date == today }
        let hard = todays.filter { $0.effort == .hard }
        let movedAway = plans.filter { $0.movedFrom == today && $0.date > today }
        let checks = decision.map { $0 != .push } ?? false

        if let moved = movedAway.first(where: { $0.id == prefer }) { return .moved(moved) }
        if checks, let plan = hard.first(where: { $0.id == prefer }) {
            return judged(plan, plans: plans, today: today)
        }
        if let moved = movedAway.first { return .moved(moved) }
        if checks, let plan = hard.first(where: { !$0.kept }) ?? hard.first {
            return judged(plan, plans: plans, today: today)
        }
        if let plan = hard.first ?? todays.first { return .planned(plan) }
        return .none
    }

    private static func judged(_ plan: PlannedSessionDTO, plans: [PlannedSessionDTO], today: String) -> TrainPlanState {
        let target = moveTarget(for: plan, plans: plans, today: today)
        return plan.kept ? .kept(plan, to: target) : .suggest(plan, to: target)
    }

    /// Whether a session today still needs a move-or-keep call.
    static func needsCall(_ plan: PlannedSessionDTO, decision: Decision?) -> Bool {
        !plan.kept && canReschedule(plan, decision: decision)
    }

    /// A hard session on a day that isn't Push can still move, kept or not.
    static func canReschedule(_ plan: PlannedSessionDTO, decision: Decision?) -> Bool {
        plan.effort == .hard && (decision.map { $0 != .push } ?? false)
    }

    /// The first of the next six days without a hard session of its own, so
    /// two hard days don't stack, or tomorrow when every one has one.
    static func moveTarget(for plan: PlannedSessionDTO, plans: [PlannedSessionDTO], today: String) -> String {
        let busy = Set(plans.filter { $0.id != plan.id && $0.effort == .hard }.map(\.date))
        for offset in 1...horizon {
            let day = TrainDays.add(offset, to: today)
            if !busy.contains(day) { return day }
        }
        return TrainDays.add(1, to: today)
    }
}

/// One day on the Train chart.
struct TrainChartDay: Equatable {
    let date: String
    /// Minutes in heart-rate zones 1–3 and 4–5 from recorded workouts.
    var easy: Double = 0
    var hard: Double = 0
    /// Minutes of workouts recorded without heart rate.
    var unzoned: Double = 0
    /// Planned minutes, other than the session the card is about.
    var planned: Double = 0
    var plannedHard = false
    var readiness: Double?

    var done: Double { easy + hard + unzoned }
}

/// Four weeks on one chart: three weeks back, today, and the six days a
/// session can move to. Bars are minutes by effort; the line is readiness.
struct TrainChart: Equatable {
    static let pastDays = 21
    static let count = pastDays + 1 + TrainPlanState.horizon

    let days: [TrainChartDay]
    let todayIndex: Int
    /// The session the card is about: where it is planned and where it can go.
    let focus: Focus?
    let hasUnzoned: Bool
    let weekLabels: [String]

    struct Focus: Equatable {
        let minutes: Double
        let hard: Bool
        /// Slot it sits in before a move (today), and after (nil off the chart).
        let from: Int?
        let to: Int?
        /// Shows a dashed tomato outline where the move would put it.
        let ghost: Bool
        /// The session has moved to `to` (rather than could move there).
        var moved = false
    }

    var hasWorkouts: Bool { days.contains { $0.done > 0 } }
    var hasReadiness: Bool { days.contains { $0.readiness != nil } }

    /// Minutes the tallest stack reaches, so bars fit under the readiness line.
    /// A day stacks recorded and planned minutes, plus the focus session
    /// where it starts or lands.
    var scaleMinutes: Double {
        let tallest = days.indices.map { index -> Double in
            let onDay = focus.map { $0.from == index || $0.to == index } ?? false
            return days[index].done + days[index].planned + (onDay ? focus?.minutes ?? 0 : 0)
        }.max() ?? 0
        return max(100, tallest)
    }

    init(today: String, workouts: [WorkoutDTO], history: [ReadinessPoint], todayReadiness: Double?,
         plans: [PlannedSessionDTO], state: TrainPlanState, timeZone: TimeZone = .current) {
        let first = TrainDays.add(-Self.pastDays, to: today)
        var days = (0..<Self.count).map { TrainChartDay(date: TrainDays.add($0, to: first)) }
        let index = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1.date, $0) })

        var unzoned = false
        for workout in workouts {
            guard let day = TrainDays.localDay(of: workout.startAt, timeZone: timeZone), let at = index[day],
                  day <= today else { continue }
            if let zones = workout.hrZonesMin, zones.count >= 5, zones.contains(where: { $0 > 0 }) {
                days[at].easy += zones[0..<3].reduce(0, +)
                days[at].hard += zones[3..<5].reduce(0, +)
            } else {
                days[at].unzoned += workout.durationMin
                unzoned = true
            }
        }
        for point in history where point.date <= today {
            if let at = index[point.date] { days[at].readiness = point.readiness }
        }
        if let todayReadiness, let at = index[today] { days[at].readiness = todayReadiness }

        let focused = state.plan
        for plan in plans where plan.id != focused?.id && plan.date >= today {
            guard let at = index[plan.date] else { continue }
            days[at].planned += Double(plan.minutes)
            if plan.effort == .hard { days[at].plannedHard = true }
        }

        self.days = days
        todayIndex = Self.pastDays
        hasUnzoned = unzoned
        weekLabels = stride(from: 0, to: Self.count, by: 7).map { TrainDays.shortDate(days[$0].date) }

        switch state {
        case .none:
            focus = nil
        case let .suggest(plan, to), let .kept(plan, to):
            focus = Focus(minutes: Double(plan.minutes), hard: plan.effort == .hard,
                          from: Self.pastDays, to: index[to], ghost: state.kind == .suggest)
        case let .moved(plan):
            focus = Focus(minutes: Double(plan.minutes), hard: plan.effort == .hard,
                          from: Self.pastDays, to: index[plan.date], ghost: true, moved: true)
        case let .planned(plan):
            focus = Focus(minutes: Double(plan.minutes), hard: plan.effort == .hard,
                          from: index[plan.date], to: nil, ghost: false)
        }
    }
}

/// What the Train screen says. Copy reads today's real score and decision and
/// never forecasts a later one or prescribes numbers it doesn't have.
enum TrainPosterModel {
    struct Headline: Equatable {
        let lines: [String]
        let highlight: Int
        var spoken: String { lines.joined(separator: " ") }
    }

    static func headline(_ state: TrainPlanState) -> Headline {
        switch state {
        case .none:
            return Headline(lines: ["Nothing", "planned", "yet."], highlight: 1)
        case let .suggest(_, to):
            return Headline(lines: ["Save the", "hard", "one for", "\(TrainDays.weekday(to))."], highlight: 1)
        case let .moved(plan):
            return Headline(lines: ["Moved.", TrainDays.weekday(plan.date), "it is."], highlight: 1)
        case .kept:
            return Headline(lines: ["Okay.", "Ease into", "it."], highlight: 2)
        case let .planned(plan):
            return Headline(lines: ["A", plan.effort == .hard ? "hard" : "easy", "one today."], highlight: 1)
        }
    }

    /// "Readiness is 58 today, and Today says Maintain."
    private static func scoreSentence(_ today: TodayDTO?) -> String? {
        guard let today else { return nil }
        return "Readiness is \(Int(today.readiness.rounded())) today, and Today says \(today.decision.title)."
    }

    static func lede(_ state: TrainPlanState, today: TodayDTO?) -> String {
        let score = scoreSentence(today)
        switch state {
        case .none:
            let ask = "Plan a session and Train will check it against your readiness."
            return [score, ask].compactMap { $0 }.joined(separator: " ")
        case let .suggest(plan, to):
            return [score, "Moving \(plan.title) to \(TrainDays.weekday(to)) gives you more recovery before it."]
                .compactMap { $0 }.joined(separator: " ")
        case let .moved(plan):
            let day = "\(plan.title) is on \(TrainDays.weekday(plan.date)) now."
            guard let today else { return day }
            return "\(day) For today: \(today.decision.meaning)"
        case let .kept(plan, _):
            let stays = "\(plan.title) stays on today."
            guard let today else { return stays }
            return "\(stays) Readiness is \(Int(today.readiness.rounded())), so start gentler than you planned and let the first efforts tell you how it's going."
        case .planned:
            guard let today else { return "Today's score isn't in yet, so this plan hasn't been checked against it." }
            return "Readiness is \(Int(today.readiness.rounded())) today. \(today.decision.meaning)"
        }
    }

    /// The small label on the card.
    static func cardLabel(_ state: TrainPlanState) -> String {
        switch state {
        case .none, .kept: return "Today"
        case .suggest, .planned: return "Planned today"
        case let .moved(plan): return "Moved to \(TrainDays.shortWeekday(plan.date))"
        }
    }

    /// "Intervals, 50 min".
    static func title(_ plan: PlannedSessionDTO) -> String {
        "\(plan.title), \(plan.minutes) min"
    }

    static func cardDetail(_ state: TrainPlanState, today: TodayDTO?) -> String? {
        switch state {
        // The title already says nothing is planned.
        case .none: return nil
        case let .suggest(plan, _), let .planned(plan): return "\(plan.effort.title) effort."
        case .moved:
            guard let today else { return "Was planned for today." }
            return "Was planned for today. Today says \(today.decision.title)."
        case .kept: return nil
        }
    }

    /// How to keep a hard day on a low score. General, so it never quotes a
    /// heart rate or pace it doesn't know.
    static let keptRules = [
        "Warm up longer than usual",
        "Build into the hard efforts",
        "Back off if they feel harder than they should",
    ]

    /// "SAT → SUN".
    static func moveChip(_ plan: PlannedSessionDTO) -> String? {
        guard let from = plan.movedFrom else { return nil }
        return "\(TrainDays.shortWeekday(from).uppercased()) → \(TrainDays.shortWeekday(plan.date).uppercased())"
    }

    static func coachQuestion(_ state: TrainPlanState, today: TodayDTO) -> String? {
        let score = Int(today.readiness.rounded())
        switch state {
        case let .moved(plan):
            return "I moved \(plan.title) to \(TrainDays.weekday(plan.date)). What should I do today with readiness at \(score)?"
        case let .kept(plan, _):
            return "I'm keeping \(plan.title) (\(plan.minutes) min, hard) today with readiness at \(score). How should I approach it?"
        case let .planned(plan):
            return "I have \(plan.title) planned today (\(plan.minutes) min, \(plan.effort.rawValue)). How should I approach it?"
        case .none, .suggest:
            return nil
        }
    }

    /// Sessions today other than the one on the card, each with its own controls.
    static func otherToday(_ plans: [PlannedSessionDTO], today: String, state: TrainPlanState) -> [PlannedSessionDTO] {
        plans.filter { $0.date == today && $0.id != state.plan?.id }
    }

    /// Plans after today, soonest first.
    static func comingUp(_ plans: [PlannedSessionDTO], today: String) -> [PlannedSessionDTO] {
        let end = TrainDays.add(TrainPlanState.horizon, to: today)
        return plans.filter { $0.date > today && $0.date <= end }
    }

    /// "2h 05m".
    static func duration(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return total >= 60 ? String(format: "%dh %02dm", total / 60, total % 60) : "\(total) min"
    }
}

/// The move: today's bar shrinks, the target day's bar springs up, an arrow
/// draws from one to the other and the ghost outline fades. One 0…1 clock
/// runs it forward for a move and backward for an undo.
enum TrainMotion {
    static let moveDuration = 0.76

    /// Overshoots and rings down: lands with a little bounce.
    static func spring(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        return 1 - exp(-6.5 * x) * cos(10.5 * x)
    }

    struct Frame: Equatable {
        /// How much of today's bar is gone.
        let shrink: Double
        /// How much of the target day's bar is up.
        let land: Double
        /// How much of the arrow is drawn; its head shows over the last 15%.
        let arrow: Double
        let ghost: Double

        var arrowHead: Double { min(max((arrow - 0.85) / 0.15, 0), 1) }
    }

    static func frame(_ move: Double) -> Frame {
        let d = moveDuration
        return Frame(
            shrink: PosterMotion.easeOut(PosterMotion.window(move, start: 0, length: 0.36, of: d)),
            land: spring(PosterMotion.window(move, start: 0.14, length: 0.62, of: d)),
            arrow: PosterMotion.easeOut(PosterMotion.window(move, start: 0.33, length: 0.32, of: d)),
            ghost: 1 - min(max(move, 0), 1)
        )
    }
}

extension TrainChart {
    /// What VoiceOver reads for the chart.
    var accessibilitySummary: String {
        let past = days.prefix(todayIndex + 1)
        let lastWeek = past.suffix(7)
        let easy = Int(lastWeek.reduce(0) { $0 + $1.easy }.rounded())
        let hard = Int(lastWeek.reduce(0) { $0 + $1.hard }.rounded())
        let unzoned = Int(lastWeek.reduce(0) { $0 + $1.unzoned }.rounded())
        var week = "Last 7 days: \(easy) easy, \(hard) hard"
        if unzoned > 0 { week += ", \(unzoned) without heart rate" }
        var parts = ["Training minutes over four weeks.", week + "."]
        if let score = days[todayIndex].readiness {
            parts.append("Readiness today \(Int(score.rounded())).")
        }
        // The moved session is drawn by the focus, not in `planned`.
        var ahead = days.suffix(from: todayIndex + 1).map { ($0.date, $0.planned) }
        if let focus, focus.moved, let to = focus.to, to > todayIndex {
            ahead[to - todayIndex - 1].1 += focus.minutes
        }
        let planned = ahead.filter { $0.1 > 0 }
        if !planned.isEmpty {
            parts.append("Planned: " + planned.map { "\(TrainDays.weekday($0.0)) \(Int($0.1)) min" }.joined(separator: ", ") + ".")
        }
        return parts.joined(separator: " ")
    }
}
