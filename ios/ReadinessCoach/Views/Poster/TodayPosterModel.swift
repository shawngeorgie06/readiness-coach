import Foundation

/// What the Poster Today screen says, derived from server data only. Kept free
/// of views so the copy and the day alignment can be tested.
enum TodayPosterModel {
    /// The headline follows the locked decision, never the score.
    static func headline(_ decision: Decision) -> (lead: String, highlight: String, tail: String) {
        switch decision {
        case .push: return ("Go", "hard", "today.")
        case .maintain: return ("Keep it", "steady", "today.")
        case .recover: return ("Take it", "easy", "today.")
        }
    }

    /// The advisor's evidence lines, or the decision's meaning when there are none.
    static func lede(_ today: TodayDTO) -> String {
        let why = today.advisor.why.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return why.isEmpty ? today.decision.meaning : why.joined(separator: " ")
    }
}

/// One "What's driving it" row: today's value against the server's band.
struct TodayDriver: Identifiable, Equatable {
    enum Tag: String, Equatable {
        case low = "Low", high = "High", ok = "OK"
    }

    let comparison: MetricComparison
    /// The server's usual range (or sleep target); nil when it sends none.
    let band: NeutralBandDTO?
    var id: VitalMetric { comparison.metric }
    var metric: VitalMetric { comparison.metric }

    /// Display order on Today: sleep first, load last.
    static let order: [VitalMetric] = [.sleepHours, .hrv, .restingHr, .load7d]

    static func rows(from baselines: TodayBaselinesDTO?) -> [TodayDriver]? {
        guard let baselines else { return nil }
        return order.map { metric in
            let baseline = metric.baseline(in: baselines)
            return TodayDriver(comparison: MetricComparison(metric: metric, baseline: baseline), band: baseline.neutralBand)
        }
    }

    var name: String {
        switch metric {
        case .sleepHours: return "Sleep"
        case .hrv: return "HRV"
        case .restingHr: return "Resting heart rate"
        case .load7d: return "7-day load"
        }
    }

    /// The pillar the coach should open on when the row is tapped.
    var pillar: Pillar {
        switch metric {
        case .sleepHours: return .sleep
        case .hrv, .restingHr: return .recovery
        case .load7d: return .load
        }
    }

    /// The server's call; nil when there is no value or no status.
    var tag: Tag? {
        switch comparison.position {
        case .below: return .low
        case .above: return .high
        case .within: return .ok
        case nil: return nil
        }
    }

    /// Tomato only when the server says it is worse for you; load has no good
    /// direction, so it is never alarmed.
    var alarm: Bool { comparison.tone == .bad }

    var value: String {
        guard let today = comparison.today else { return "—" }
        return metric.format(today) + unitSuffix
    }

    /// The band in words, then the 30-day average, e.g. "Usually 48–55 ms. 30-day average 52 ms."
    var caption: String {
        guard comparison.today != nil else { return "No data today." }
        var parts: [String] = []
        if let band {
            let word = metric == .sleepHours ? "Target" : "Usually"
            parts.append("\(word) \(metric.format(band.low))–\(metric.format(band.high))\(unitSuffix).")
        }
        if let normal = comparison.normal {
            parts.append("30-day average \(metric.format(normal))\(unitSuffix).")
        } else {
            parts.append("Not enough data for an average yet.")
        }
        return parts.joined(separator: " ")
    }

    private var unitSuffix: String { metric.unit.map { " \($0)" } ?? "" }
}

/// The "Last four weeks" block: readiness per day and sleep hours per night,
/// aligned to the same calendar days so missing days stay gaps.
struct TodayTrend: Equatable {
    struct Day: Equatable {
        let date: String
        let readiness: Double?
        let sleepHours: Double?
    }

    static let length = 28

    /// Oldest first, ending on `day`.
    let days: [Day]
    /// False when the chart ends before the device's day, e.g. while tonight's
    /// sleep is pending and Today still shows last night.
    let endsToday: Bool

    /// `today` is the device's local day; nil treats `day` as today.
    init(
        endingOn day: String, history: [ReadinessPoint]?, sleep: [SleepDay]?,
        today: String? = nil, length: Int = TodayTrend.length
    ) {
        let readiness = Dictionary((history ?? []).map { ($0.date, $0.readiness) }, uniquingKeysWith: { _, last in last })
        let hours = Dictionary((sleep ?? []).map { ($0.date, $0.durationHours) }, uniquingKeysWith: { _, last in last })
        days = Self.dates(endingOn: day, count: length).map {
            Day(date: $0, readiness: readiness[$0], sleepHours: hours[$0].flatMap { $0 > 0 ? $0 : nil })
        }
        endsToday = today.map { String(day.prefix(10)) == $0 } ?? true
    }

    var hasData: Bool { days.contains { $0.readiness != nil || $0.sleepHours != nil } }
    var hasReadiness: Bool { days.contains { $0.readiness != nil } }
    var hasSleep: Bool { days.contains { $0.sleepHours != nil } }

    /// A day without readiness falls between two days with it.
    var readinessHasGaps: Bool {
        guard let first = days.firstIndex(where: { $0.readiness != nil }),
              let last = days.lastIndex(where: { $0.readiness != nil }) else { return false }
        return days[first...last].contains { $0.readiness == nil }
    }

    var sleepAverage: Double? {
        let values = days.compactMap(\.sleepHours)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    var readinessAverage: Double? {
        let values = days.compactMap(\.readiness)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// What the last day is called: "Today", or its date when the chart ends earlier.
    var lastDayName: String {
        guard let last = days.last else { return "Today" }
        return endsToday ? "Today" : Self.shortDate(last.date)
    }

    /// Axis labels every seven days from the oldest, then the last day.
    var axisLabels: [(index: Int, text: String)] {
        guard !days.isEmpty else { return [] }
        var labels = stride(from: 0, to: days.count - 3, by: 7).map { index in
            (index, Self.shortDate(days[index].date))
        }
        labels.append((days.count - 1, lastDayName))
        return labels
    }

    var accessibilitySummary: String {
        var parts = ["Last \(days.count / 7) weeks"]
        if let avg = readinessAverage { parts.append("readiness averaged \(Int(avg.rounded()))") }
        if let last = days.last?.readiness {
            parts.append("\(endsToday ? "today" : lastDayName) \(Int(last.rounded()))")
        }
        if let avg = sleepAverage { parts.append("sleep averaged \(DurationFormat.long(avg))") }
        if parts.count == 1 { parts.append("no data yet") }
        return parts.joined(separator: ", ") + "."
    }

    // MARK: Dates

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private static let iso: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let short: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    static func dates(endingOn day: String, count: Int) -> [String] {
        guard count > 0, let end = iso.date(from: String(day.prefix(10))) else { return [] }
        return (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end).map(iso.string(from:))
        }
    }

    static func shortDate(_ day: String) -> String {
        iso.date(from: day).map(short.string(from:)) ?? day
    }
}
