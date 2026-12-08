import Foundation

/// What the Poster Recovery screen says, derived from server data only. Kept
/// free of views so the copy, the day alignment and the band calls can be tested.
enum RecoveryPosterModel {
    /// The headline follows the recovery score's band and names the day the
    /// score is for: "today", or "yesterday" while tonight's sleep is pending.
    static func headline(score: Double, scoredDay: String, currentDay: String) -> (lead: String, highlight: String, tail: String) {
        let word: String
        switch ScoreBand(score: score) {
        case .high: word = "fresh"
        case .mid: word = "steady"
        case .low: word = "tired"
        }
        guard scoredDay != currentDay else { return ("Heart's", word, "today.") }
        return ("Heart was", word, "\(dayPhrase(scoredDay, currentDay: currentDay)).")
    }

    /// "today", "yesterday" or "on Oct 21".
    static func dayPhrase(_ day: String, currentDay: String) -> String {
        guard let name = dayName(day, currentDay: currentDay) else { return "today" }
        return name == "Yesterday" ? "yesterday" : "on \(name)"
    }

    /// Nil for the current day, else "Yesterday" or "Oct 21".
    static func dayName(_ day: String, currentDay: String) -> String? {
        guard day != currentDay else { return nil }
        if TodayTrend.dates(endingOn: currentDay, count: 2).first == day { return "Yesterday" }
        return TodayTrend.shortDate(day)
    }

    /// What the sticker asks the coach, about the day the score is for.
    static func coachQuestion(_ today: TodayDTO, currentDay: String) -> String {
        guard today.date != currentDay else {
            return CoachPrompts.autoQuestion(for: .pillar(.recovery), today: today)
        }
        let score = Int(Pillar.recovery.score(in: today.pillars).score.rounded())
        return "Why was my recovery \(score) \(dayPhrase(today.date, currentDay: currentDay))?"
    }

    /// HRV and resting heart rate against your usual range, from the readings
    /// the server measured. The server's driver sentences aren't used: with a
    /// reading missing it scores a stand-in value and states it as measured.
    /// When recovery is off and the saved days show a reason, the likely
    /// cause follows.
    static func lede(_ today: TodayDTO, history: [ReadinessPoint] = []) -> String {
        let readings = readingsLede(today)
        guard let cause = likelyCause(today, history: history) else { return readings }
        return "\(readings) \(cause)"
    }

    private static func readingsLede(_ today: TodayDTO) -> String {
        guard let baselines = today.baselines else { return Pillar.recovery.summary + "." }
        let hrv = sentence(.hrv, baselines.hrv)
        let resting = sentence(.restingHr, baselines.restingHr)
        switch (hrv, resting) {
        case let (hrv?, resting?): return "\(hrv) \(resting)"
        case let (hrv?, nil): return "\(hrv) No resting heart rate reading yet."
        case let (nil, resting?): return "No HRV reading yet. \(resting)"
        case (nil, nil): return "No HRV or resting heart rate reading for this score yet."
        }
    }

    /// Short nights (under 7 hours) in the three nights up to the scored day
    /// and hard sessions in the three days before it, named only while HRV is
    /// under or resting heart rate over your usual range. Nil without either.
    static func likelyCause(_ today: TodayDTO, history: [ReadinessPoint]) -> String? {
        guard let baselines = today.baselines else { return nil }
        let off = [(RecoveryMetric.hrv, baselines.hrv), (.restingHr, baselines.restingHr)].contains { metric, baseline in
            baseline.today != nil && RecoveryBand.isOff(position: baseline.position, metric: metric) == true
        }
        guard off else { return nil }
        let byDate = Dictionary(history.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        let nights = TodayTrend.dates(endingOn: today.date, count: 3)
        let daysBefore = TodayTrend.dates(endingOn: today.date, count: 4).dropLast()
        let short = nights.filter { day in
            byDate[day]?.sleepHours.map { $0 < HistoryPoster.enoughSleep } ?? false
        }.count
        let hard = daysBefore.filter { (byDate[$0]?.strain ?? 0) >= HistoryPoster.hardStrain }

        let sessions: String? = switch hard.count {
        case 0: nil
        case 1: "\(HistoryPoster.fullWeekday(hard[0]))'s hard session"
        default: "\(HistoryPoster.count(hard.count)) hard sessions"
        }
        let shortNights: String? = switch short {
        case 0: nil
        case 1: "a short night"
        default: "\(HistoryPoster.count(short).lowercased()) short nights"
        }
        switch (sessions, shortNights) {
        case let (sessions?, nights?): return "\(sessions) and \(nights) are the likely cause."
        case let (sessions?, nil): return "\(sessions) \(hard.count == 1 ? "is" : "are") the likely cause."
        case let (nil, nights?):
            let capitalized = nights.prefix(1).uppercased() + nights.dropFirst()
            return "\(capitalized) \(short == 1 ? "is" : "are") the likely cause."
        case (nil, nil): return nil
        }
    }

    private static func sentence(_ metric: RecoveryMetric, _ baseline: MetricBaselineDTO) -> String? {
        guard let value = baseline.today else { return nil }
        guard let band = baseline.neutralBand, let position = baseline.position else {
            return "\(metric.title) is \(metric.vital.format(value)) \(metric.unit)."
        }
        let digits = fractionDigits(value: value, band: band, position: position)
        let reading = "\(metric.title) is \(number(value, digits)) \(metric.unit)"
        let usual = "your usual \(number(band.low, digits))–\(number(band.high, digits))"
        switch position {
        case .below: return "\(reading), under \(usual)."
        case .within: return "\(reading), within \(usual)."
        case .above: return "\(reading), over \(usual)."
        }
    }

    /// Whole numbers, unless rounding would put the reading on the wrong side
    /// of the range the sentence names, e.g. 61.85 over 58.2–61.8 is not
    /// "62, over 58–62". The server sends two decimals.
    static func fractionDigits(value: Double, band: NeutralBandDTO, position: MetricPosition) -> Int {
        for digits in 0...1 {
            let (v, low, high) = (rounded(value, digits), rounded(band.low, digits), rounded(band.high, digits))
            let agrees: Bool
            switch position {
            case .below: agrees = v < low
            case .within: agrees = v >= low && v <= high
            case .above: agrees = v > high
            }
            if agrees { return digits }
        }
        return 2
    }

    /// Rounded here, not by the formatter, so the check above and the text agree.
    private static func rounded(_ value: Double, _ digits: Int) -> Double {
        let scale = pow(10, Double(digits))
        return (value * scale).rounded() / scale
    }

    private static func number(_ value: Double, _ digits: Int) -> String {
        rounded(value, digits).formatted(.number.precision(.fractionLength(digits)).grouping(.never))
    }

    /// "No data yesterday." for a missing reading behind an earlier day's
    /// score; the row's own caption otherwise.
    static func comparisonCaption(_ caption: String, hasReading: Bool, scoredDay: String, currentDay: String) -> String {
        guard !hasReading, scoredDay != currentDay else { return caption }
        return "No data \(dayPhrase(scoredDay, currentDay: currentDay))."
    }

    /// The section heading for a run of days outside your usual range, newest
    /// day back. Nil under two days: one day is in the table already.
    static func streakTitle(_ days: Int) -> String? {
        guard days >= 2 else { return nil }
        let words = [2: "Two", 3: "Three", 4: "Four", 5: "Five", 6: "Six", 7: "Seven", 8: "Eight", 9: "Nine", 10: "Ten"]
        return "\(words[days] ?? "\(days)") days off your usual."
    }
}

/// "What usually helps": HRV after nights of 7 hours or more against shorter
/// ones, from the saved days. Nil under three nights of each, or when full
/// nights don't come out at least 3 ms ahead.
struct RecoveryHabit: Equatable {
    let longNights: Int
    let shortNights: Int
    let longAverage: Int
    let shortAverage: Int

    static let minimumNights = 3
    static let minimumGain = 3

    init?(history: [ReadinessPoint]) {
        var long: [Double] = []
        var short: [Double] = []
        for point in history {
            guard let hours = point.sleepHours, let hrv = point.hrvMs else { continue }
            if hours >= HistoryPoster.enoughSleep { long.append(hrv) } else { short.append(hrv) }
        }
        guard long.count >= Self.minimumNights, short.count >= Self.minimumNights,
              let longMean = HistoryPoster.mean(long), let shortMean = HistoryPoster.mean(short)
        else { return nil }
        let (longAverage, shortAverage) = (Int(longMean.rounded()), Int(shortMean.rounded()))
        guard longAverage - shortAverage >= Self.minimumGain else { return nil }
        (self.longNights, self.shortNights) = (long.count, short.count)
        (self.longAverage, self.shortAverage) = (longAverage, shortAverage)
    }

    var title: String { "One full night." }

    var body: String {
        "Your HRV has averaged \(longAverage) ms after \(longNights) nights of 7 hours or more, "
            + "and \(shortAverage) ms after \(shortNights) shorter ones."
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
    /// The day the server's baselines describe, the reading it scored and its
    /// call on it.
    let scoredDay: String?
    let scoredValue: Double?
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
        scoredValue = baseline?.today
        scoredOff = baseline?.today == nil ? nil : RecoveryBand.isOff(position: baseline?.position, metric: metric)
    }

    func value(on day: String) -> Double? { values[day] }

    /// The server's call on the reading it scored; the band everywhere else.
    /// The server scores a UTC day while /body groups by local day, so a
    /// local day can hold a different reading than the one it scored. Both
    /// send two decimals, so the same reading matches to within rounding.
    func isOff(on day: String) -> Bool {
        guard let value = values[day] else { return false }
        if day == scoredDay, let scoredOff, let scoredValue, abs(value - scoredValue) < 0.005 { return scoredOff }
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

    /// `count` days ending on `day`, oldest first: seven for the table.
    static func week(hrv: RecoveryReadings, restingHr: RecoveryReadings, endingOn day: String, count: Int = 7) -> [RecoveryWeekRow] {
        let dates = TodayTrend.dates(endingOn: day, count: count)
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

    /// The run across every loaded day, so it isn't cut off at the table's week.
    static func streak(hrv: RecoveryReadings, restingHr: RecoveryReadings, endingOn day: String) -> Int {
        streak(week(hrv: hrv, restingHr: restingHr, endingOn: day, count: RecoveryTrend.length))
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
