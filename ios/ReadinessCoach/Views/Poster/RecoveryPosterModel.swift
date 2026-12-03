import Foundation

/// What the Poster Recovery screen says, derived from server data only. Kept
/// free of views so the copy, the day alignment and the band calls can be tested.
enum RecoveryPosterModel {
    /// The headline follows the recovery score's band.
    static func headline(score: Double) -> (lead: String, highlight: String, tail: String) {
        switch ScoreBand(score: score) {
        case .high: return ("Heart's", "fresh", "today.")
        case .mid: return ("Heart's", "steady", "today.")
        case .low: return ("Heart's", "tired", "today.")
        }
    }

    /// The server's recovery drivers in full sentences, or what the pillar
    /// measures when there are none.
    static func lede(_ today: TodayDTO) -> String {
        let lines = Pillar.recovery.score(in: today.pillars).drivers.map { driver in
            (driver.detail ?? driver.text).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        return lines.isEmpty ? Pillar.recovery.summary + "." : lines.joined(separator: " ")
    }

    /// The section heading for a run of days outside your usual range, newest
    /// day back. Nil under two days: one day is in the table already.
    static func streakTitle(_ days: Int) -> String? {
        guard days >= 2 else { return nil }
        if days >= 7 { return "All week off your usual." }
        let words = [2: "Two", 3: "Three", 4: "Four", 5: "Five", 6: "Six"]
        return "\(words[days] ?? "\(days)") days off your usual."
    }
}

/// Whether a day's value is outside the usual range on the side that is worse
/// for you: HRV at or under the band, resting heart rate over it. The same
/// cuts as the server's recovery drivers.
enum RecoveryBand {
    static func isOff(_ value: Double, metric: RecoveryMetric, band: NeutralBandDTO) -> Bool {
        switch metric {
        case .hrv: return value <= band.low
        case .restingHr: return value > band.high
        }
    }

    /// The server's call for its own day; nil when it made none.
    static func isOff(position: MetricPosition?, metric: RecoveryMetric) -> Bool? {
        guard let position else { return nil }
        switch metric {
        case .hrv: return position == .below
        case .restingHr: return position == .above
        }
    }
}

/// Day values for one Recovery metric, keyed by date. A day's value is its
/// latest reading, as on Today and in the score, or the mean when an older
/// payload has no latest.
struct RecoveryReadings: Equatable {
    let metric: RecoveryMetric
    private let values: [String: Double]
    /// The usual range today; past days are judged against it too, since the
    /// server sends no per-day ranges.
    let band: NeutralBandDTO?
    /// The day the server's baselines describe and its call on that day.
    let scoredDay: String?
    let scoredOff: Bool?

    init(metric: RecoveryMetric, rows: [BodyDaily], baselines: TodayBaselinesDTO?, scoredDay: String?) {
        self.metric = metric
        let type = metric.serverType
        values = Dictionary(
            rows.filter { $0.type == type }.map { ($0.date, $0.current) },
            uniquingKeysWith: { _, last in last }
        )
        let baseline = baselines.map { metric.vital.baseline(in: $0) }
        band = baseline?.neutralBand
        self.scoredDay = scoredDay
        scoredOff = baseline?.today == nil ? nil : RecoveryBand.isOff(position: baseline?.position, metric: metric)
    }

    func value(on day: String) -> Double? { values[day] }

    /// The server's call on its scored day; the band everywhere else.
    func isOff(on day: String) -> Bool {
        guard let value = values[day] else { return false }
        if day == scoredDay, let scoredOff { return scoredOff }
        guard let band else { return false }
        return RecoveryBand.isOff(value, metric: metric, band: band)
    }
}

/// The "Last 30 days" chart for one metric, oldest first, missing days kept as gaps.
struct RecoveryTrend: Equatable {
    struct Day: Equatable {
        let date: String
        let value: Double?
        let isOff: Bool
    }

    static let length = 30

    let metric: RecoveryMetric
    let days: [Day]
    let band: NeutralBandDTO?

    init(readings: RecoveryReadings, endingOn day: String, length: Int = RecoveryTrend.length) {
        metric = readings.metric
        band = readings.band
        days = TodayTrend.dates(endingOn: day, count: length).map {
            Day(date: $0, value: readings.value(on: $0), isOff: readings.isOff(on: $0))
        }
    }

    var hasData: Bool { days.contains { $0.value != nil } }
    var hasOffDays: Bool { days.contains(where: \.isOff) }

    var hasGaps: Bool {
        guard let first = days.firstIndex(where: { $0.value != nil }),
              let last = days.lastIndex(where: { $0.value != nil }) else { return false }
        return days[first...last].contains { $0.value == nil }
    }

    /// "Below usual" for HRV, "Above usual" for resting heart rate.
    var offLabel: String { metric == .hrv ? "Below usual" : "Above usual" }

    /// "Your usual 48–55 ms", or nil without a band.
    var bandLabel: String? {
        band.map { "Your usual \(metric.vital.format($0.low))–\(metric.vital.format($0.high)) \(metric.unit)" }
    }

    /// Axis labels every seven days from the oldest, then "Today".
    var axisLabels: [(index: Int, text: String)] {
        guard !days.isEmpty else { return [] }
        var labels = stride(from: 0, to: days.count - 3, by: 7).map { ($0, TodayTrend.shortDate(days[$0].date)) }
        labels.append((days.count - 1, "Today"))
        return labels
    }

    var accessibilitySummary: String {
        var parts = ["\(metric.title), last \(days.count) days"]
        guard hasData else { return parts[0] + ", no readings yet." }
        if let band {
            parts.append("usually \(metric.vital.format(band.low)) to \(metric.vital.format(band.high)) \(metric.spokenUnit)")
        }
        if let last = days.last, let value = last.value {
            parts.append("today \(metric.vital.format(value)) \(metric.spokenUnit)\(last.isOff ? ", \(offLabel.lowercased())" : "")")
        } else {
            parts.append("no reading today yet")
        }
        let off = days.filter(\.isOff).count
        if off > 0 { parts.append("\(off) \(off == 1 ? "day" : "days") \(offLabel.lowercased())") }
        return parts.joined(separator: ", ") + "."
    }
}

/// One row of the "Day by day" table.
struct RecoveryWeekRow: Identifiable, Equatable {
    struct Cell: Equatable {
        let value: Double?
        let isOff: Bool
    }

    let date: String
    let hrv: Cell
    let restingHr: Cell
    let isToday: Bool
    var id: String { date }

    var weekday: String { RecoveryDates.weekday(date) }
    var hasReading: Bool { hrv.value != nil || restingHr.value != nil }
    var isOff: Bool { hrv.isOff || restingHr.isOff }

    /// Seven days ending on `day`, oldest first.
    static func week(hrv: RecoveryReadings, restingHr: RecoveryReadings, endingOn day: String) -> [RecoveryWeekRow] {
        let dates = TodayTrend.dates(endingOn: day, count: 7)
        return dates.map { date in
            RecoveryWeekRow(
                date: date,
                hrv: Cell(value: hrv.value(on: date), isOff: hrv.isOff(on: date)),
                restingHr: Cell(value: restingHr.value(on: date), isOff: restingHr.isOff(on: date)),
                isToday: date == dates.last
            )
        }
    }

    /// Consecutive days off your usual, counting back from the newest day with
    /// a reading; a day without readings ends the run.
    static func streak(_ rows: [RecoveryWeekRow]) -> Int {
        var count = 0
        for row in rows.reversed().drop(while: { !$0.hasReading }) {
            guard row.isOff else { break }
            count += 1
        }
        return count
    }

    var accessibilityLabel: String {
        let day = isToday ? "Today, \(RecoveryDates.longDate(date))" : RecoveryDates.longDate(date)
        func spoken(_ cell: Cell, metric: RecoveryMetric) -> String {
            guard let value = cell.value else { return "no \(metric.title) reading" }
            let off = cell.isOff ? ", \(metric == .hrv ? "below" : "above") usual" : ""
            return "\(metric.title) \(metric.vital.format(value)) \(metric.spokenUnit)\(off)"
        }
        return "\(day). \(spoken(hrv, metric: .hrv)). \(spoken(restingHr, metric: .restingHr))."
    }
}

/// Yesterday's lowest and highest heart rate. Yesterday, because today's range
/// is still filling in.
struct RecoveryHeartRange: Equatable {
    let min: Double
    let max: Double
    let avg: Double

    init?(rows: [BodyDaily], before day: String) {
        guard let yesterday = TodayTrend.dates(endingOn: day, count: 2).first,
              let row = rows.last(where: { $0.type == "heart_rate" && $0.date == yesterday }) else { return nil }
        min = row.min
        max = row.max
        avg = row.avg
    }

    var value: String { "\(Int(min.rounded()))–\(Int(max.rounded()))" }
    var caption: String {
        "Lowest and highest, in bpm. Average \(Int(avg.rounded())) bpm."
    }
    var accessibilityValue: String {
        "lowest \(Int(min.rounded())), highest \(Int(max.rounded())), average \(Int(avg.rounded())) beats per minute"
    }
}

/// Day names for the server's "yyyy-MM-dd" days, read in UTC like `TodayTrend`.
enum RecoveryDates {
    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter
    }

    private static let iso: DateFormatter = {
        let formatter = makeFormatter("yyyy-MM-dd")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    private static let weekdayFormatter = makeFormatter("EEE")
    private static let longFormatter = makeFormatter("EEEE, MMMM d")

    static func weekday(_ day: String) -> String {
        iso.date(from: day).map(weekdayFormatter.string(from:)) ?? day
    }

    static func longDate(_ day: String) -> String {
        iso.date(from: day).map(longFormatter.string(from:)) ?? day
    }
}
