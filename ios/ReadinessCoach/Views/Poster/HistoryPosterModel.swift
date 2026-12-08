import CoreGraphics
import Foundation

/// Everything the History poster says about one range of saved days. Pure:
/// every number comes from the history response, read by its "yyyy-MM-dd"
/// dates, so the same response always reads the same way.
struct HistoryPoster: Equatable {
    /// One calendar day in the range, with its saved point when there is one.
    struct Slot: Equatable {
        let date: String
        let point: ReadinessPoint?
    }

    struct Headline: Equatable {
        let lines: [String]
        let highlight: Int
        var spoken: String { lines.joined(separator: " ") }
    }

    struct BandCount: Equatable, Identifiable {
        let decision: Decision
        let count: Int
        var id: Decision { decision }
    }

    /// A seven-day block: average readiness and sleep, flagged when low.
    struct WeekRow: Equatable, Identifiable {
        let start: String
        let label: String
        let readiness: Double?
        let readinessLow: Bool
        let sleepHours: Double?
        let sleepLow: Bool
        var id: String { start }

        var accessibilityLabel: String {
            let lead = label == "This week" ? "This week" : "Week of \(label)"
            let score = readiness.map { "readiness \(Int($0.rounded()))\(readinessLow ? ", low" : "")" } ?? "no readiness"
            let sleep = sleepHours.map { "sleep \(DurationFormat.long($0))\(sleepLow ? ", under 7 hours" : "")" } ?? "no sleep recorded"
            return "\(lead): \(score), \(sleep)."
        }
    }

    /// One readiness input in "What moved it.", with its daily series.
    struct Input: Equatable, Identifiable {
        let pillar: Pillar
        let value: String
        let caption: String
        let series: [Double?]
        /// Bars instead of a line, for training load.
        let bars: Bool
        var id: Pillar { pillar }

        var hasSeries: Bool { series.contains { $0 != nil } }

        var accessibilityLabel: String {
            "\(pillar.title), \(pillar.weightPercent) percent of readiness. \(value). \(caption)."
        }
    }

    /// Readiness after nights of 7 hours or more against after shorter ones.
    struct Pattern: Equatable {
        let longNights: Int
        let longAverage: Double
        let shortNights: Int
        let shortAverage: Double

        /// What the averages show, not why: other things change with sleep.
        var title: String {
            let gap = longAverage - shortAverage
            if gap >= 3 { return "Higher after seven hours." }
            if gap <= -3 { return "Lower after seven hours." }
            return "About even either way."
        }

        var spoken: String {
            "After \(longNights) nights of 7 hours or more, your readiness averaged \(Int(longAverage.rounded())). "
                + "After the other \(shortNights), it averaged \(Int(shortAverage.rounded()))."
        }
    }

    static let hardStrain = 14.0
    static let enoughSleep = 7.0
    static let weekLength = 7

    let days: Int
    let slots: [Slot]
    /// The saved days, oldest first.
    let points: [ReadinessPoint]
    let average: Double
    let headline: Headline
    let lede: String
    let bands: [BandCount]
    let weeks: [WeekRow]
    let inputs: [Input]
    let pattern: Pattern?

    /// The last seven days are drawn in tomato when the range is longer.
    var marksThisWeek: Bool { slots.count > Self.weekLength }

    var sticker: (top: String, value: String, bottom: String) {
        ("\(days)-day", "\(Int(average.rounded()))", "average")
    }

    /// "4 weeks", "30 days": the range for the inputs label.
    var rangeName: String {
        switch days {
        case 7: return "7 days"
        case 30: return "30 days"
        case 90: return "90 days"
        default: return "\(days) days"
        }
    }

    /// `endingOn` is the day the range was asked for. The newest saved day
    /// can be earlier (today's score still pending), and the range must not
    /// slide back with it.
    init?(points unsorted: [ReadinessPoint], days: Int, endingOn requested: String? = nil) {
        let points = unsorted.sorted { $0.date < $1.date }
        guard let last = points.last, days > 0 else { return nil }
        let byDate = Dictionary(points.map { ($0.date, $0) }, uniquingKeysWith: { _, latest in latest })
        let end = max(requested ?? last.date, last.date)
        let slots = TodayTrend.dates(endingOn: end, count: days).map { Slot(date: $0, point: byDate[$0]) }
        // Points outside the slots (a response longer than asked) are left out.
        let shown = slots.compactMap(\.point)
        guard !shown.isEmpty else { return nil }

        self.days = days
        self.slots = slots
        self.points = shown
        average = Self.mean(shown.map(\.readiness)) ?? 0

        let split = Self.split(slots)
        headline = Self.headline(split: split, all: shown, average: average, days: days)
        lede = Self.lede(split: split, all: shown, days: days)
        bands = Decision.allCases.compactMap { decision in
            let count = shown.filter { $0.decision == decision }.count
            return count > 0 ? BandCount(decision: decision, count: count) : nil
        }
        weeks = Self.weeks(slots, average: average)
        inputs = Self.inputs(slots, split: split)
        pattern = Self.pattern(shown)
    }

    // MARK: This week against before

    /// The last seven slots and the ones before them.
    struct Split: Equatable {
        let thisWeek: [Slot]
        let before: [Slot]

        var weekPoints: [ReadinessPoint] { thisWeek.compactMap(\.point) }
        var beforePoints: [ReadinessPoint] { before.compactMap(\.point) }
        /// Enough saved days on both sides to compare the week with the rest.
        var comparable: Bool { beforePoints.count >= HistoryPoster.weekLength && !weekPoints.isEmpty }
    }

    static func split(_ slots: [Slot]) -> Split {
        let cut = max(slots.count - weekLength, 0)
        return Split(thisWeek: Array(slots[cut...]), before: Array(slots[..<cut]))
    }

    // MARK: Headline

    static func headline(split: Split, all: [ReadinessPoint], average: Double, days: Int) -> Headline {
        if split.comparable,
           let before = mean(split.beforePoints.map(\.readiness)),
           let week = mean(split.weekPoints.map(\.readiness)) {
            let change = week - before
            let weekWord = change <= -5 ? "bad" : (change >= 5 ? "better" : "steady")
            return Headline(lines: ["A \(rangeWord(before))", "\(period(days)),", weekWord, "week."], highlight: 3)
        }
        guard all.count >= 3 else { return Headline(lines: ["A new", "start."], highlight: 1) }
        return Headline(lines: ["A \(rangeWord(average))", "\(period(days))."], highlight: 1)
    }

    static func rangeWord(_ average: Double) -> String {
        if average >= 75 { return "strong" }
        if average >= 60 { return "good" }
        if average >= 50 { return "mixed" }
        return "hard"
    }

    static func period(_ days: Int) -> String {
        if days <= 7 { return "week" }
        if days >= 90 { return "quarter" }
        return "month"
    }

    // MARK: Lede

    static func lede(split: Split, all: [ReadinessPoint], days: Int) -> String {
        var sentences: [String] = []
        if split.comparable,
           let before = mean(split.beforePoints.map(\.readiness)),
           let week = mean(split.weekPoints.map(\.readiness)) {
            let change = week - before
            let verb = change <= -3 ? "slid to" : (change >= 3 ? "climbed to" : "held at")
            sentences.append("Readiness averaged \(whole(before)) before this week, then \(verb) \(whole(week)) this week.")
            if let mover = biggestMover(split) { sentences.append(mover) }
        } else if all.count == 1, let only = all.first {
            sentences.append("Readiness was \(whole(only.readiness)) on \(TodayTrend.shortDate(only.date)), the only saved day so far.")
        } else if let low = all.map(\.readiness).min(), let high = all.map(\.readiness).max(),
                  let average = mean(all.map(\.readiness)) {
            sentences.append("Readiness averaged \(whole(average)) over the last \(days) days, from \(whole(low)) to \(whole(high)).")
        }
        if let causes = causes(split.weekPoints) { sentences.append(causes) }
        return sentences.joined(separator: " ")
    }

    /// The input whose average moved most between before and this week.
    static func biggestMover(_ split: Split) -> String? {
        let moves = Pillar.allCases.compactMap { pillar -> (Pillar, Double)? in
            guard let before = mean(split.beforePoints.map { score(pillar, $0) }),
                  let week = mean(split.weekPoints.map { score(pillar, $0) })
            else { return nil }
            return (pillar, week - before)
        }
        guard let (pillar, change) = moves.max(by: { abs($0.1) < abs($1.1) }), abs(change) >= 2 else { return nil }
        let points = whole(abs(change))
        return change < 0
            ? "\(pillar.title) fell the most, down \(points) \(points == "1" ? "point" : "points")."
            : "\(pillar.title) rose the most, up \(points) \(points == "1" ? "point" : "points")."
    }

    /// Short nights and high-strain days this week, when there were any. The
    /// server sums a day's workouts, so strain is per day, not per session.
    static func causes(_ week: [ReadinessPoint]) -> String? {
        let shortNights = week.filter { ($0.sleepHours ?? .infinity) < enoughSleep }.count
        let hard = week.filter { ($0.strain ?? 0) >= hardStrain }
        let nights = shortNights == 1 ? "night" : "nights"
        switch (shortNights, hard.count) {
        case (0, 0):
            return nil
        case (_, 0):
            return "\(count(shortNights)) \(nights) under 7 hours this week."
        case (0, 1):
            return "One high-strain day this week, on \(fullWeekday(hard[0].date))."
        case (0, _):
            return "\(count(hard.count)) high-strain days this week."
        case (_, 1):
            return "\(count(shortNights)) \(nights) under 7 hours this week, plus a high-strain \(fullWeekday(hard[0].date))."
        default:
            return "\(count(shortNights)) \(nights) under 7 hours this week, plus \(count(hard.count).lowercased()) high-strain days."
        }
    }

    // MARK: Week by week

    static func weeks(_ slots: [Slot], average: Double) -> [WeekRow] {
        let blocks = slots.count / weekLength
        guard blocks >= 2 else { return [] }
        return (0..<blocks).reversed().map { back in
            let end = slots.count - back * weekLength
            let block = Array(slots[(end - weekLength)..<end])
            let points = block.compactMap(\.point)
            let readiness = mean(points.map(\.readiness))
            let sleep = mean(points.compactMap(\.sleepHours))
            return WeekRow(
                start: block[0].date,
                label: back == 0 ? "This week" : TodayTrend.shortDate(block[0].date),
                readiness: readiness,
                readinessLow: readiness.map { $0 <= average - 4 } ?? false,
                sleepHours: sleep,
                sleepLow: sleep.map { $0 < enoughSleep } ?? false
            )
        }
    }

    // MARK: What moved it

    static func inputs(_ slots: [Slot], split: Split) -> [Input] {
        [recoveryInput(slots, split: split), sleepInput(slots, split: split), loadInput(slots, split: split)]
    }

    static func recoveryInput(_ slots: [Slot], split: Split) -> Input {
        let hrv = slots.map { $0.point?.hrvMs }
        guard let latestIndex = hrv.lastIndex(where: { $0 != nil }), let latest = hrv[latestIndex] else {
            let scores = slots.map { $0.point?.recoveryScore }
            let latestScore = scores.compactMap { $0 }.last ?? 0
            return Input(
                pillar: .recovery, value: "\(whole(latestScore)) of 100",
                caption: "Recovery score; no HRV recorded", series: scores, bars: false
            )
        }
        // Earlier readings: before this week when the range is longer, else
        // every reading before the latest. Never the latest itself.
        let cutoff = split.before.isEmpty ? latestIndex : min(split.before.count, latestIndex)
        let earlier = hrv[..<cutoff].compactMap { $0 }
        let caption: String
        if earlier.count >= 3, let usual = mean(earlier) {
            let change = latest - usual
            if change <= -3 { caption = "Down from a \(whole(usual)) ms average" }
            else if change >= 3 { caption = "Up from a \(whole(usual)) ms average" }
            else { caption = "In line with your \(whole(usual)) ms average" }
        } else {
            caption = "Latest reading"
        }
        return Input(pillar: .recovery, value: "HRV \(whole(latest)) ms", caption: caption, series: hrv, bars: false)
    }

    static func sleepInput(_ slots: [Slot], split: Split) -> Input {
        let sleep = slots.map { $0.point?.sleepHours }
        let week = split.weekPoints.compactMap(\.sleepHours)
        let before = split.beforePoints.compactMap(\.sleepHours)
        guard let weekAverage = mean(week) else {
            let caption = before.isEmpty ? "No sleep recorded" : "No sleep recorded this week"
            return Input(pillar: .sleep, value: "—", caption: caption, series: sleep, bars: false)
        }
        let caption = before.count >= 3 ? "This week, vs \(DurationFormat.short(mean(before) ?? 0)) before" : "This week's average"
        return Input(pillar: .sleep, value: DurationFormat.short(weekAverage), caption: caption, series: sleep, bars: false)
    }

    static func loadInput(_ slots: [Slot], split: Split) -> Input {
        let strain = slots.map { $0.point?.strain }
        let week = split.weekPoints.compactMap(\.strain)
        guard !week.isEmpty else {
            let caption = strain.contains { $0 != nil } ? "No workout data this week" : "No workout data"
            return Input(pillar: .load, value: "—", caption: caption, series: strain, bars: true)
        }
        let hard = split.weekPoints.filter { ($0.strain ?? 0) >= hardStrain }
        let trainingDays = week.filter { $0 > 0 }.count
        let value: String
        let caption: String
        switch (trainingDays, hard.count) {
        case (0, _):
            // A workout without heart rate also scores zero, so this can't claim no training.
            value = "None"
            caption = "No workout strain this week"
        case (1, 0):
            value = "Light"
            caption = "One training day, not a hard one"
        case (_, 0):
            value = "Light"
            caption = "\(count(trainingDays)) training days, none hard"
        case (_, 1):
            value = "Moderate"
            caption = "One high-strain day, on \(fullWeekday(hard[0].date))"
        default:
            value = hard.count >= 3 ? "Heavy" : "Moderate"
            caption = "\(count(hard.count)) high-strain days this week"
        }
        return Input(pillar: .load, value: value, caption: caption, series: strain, bars: true)
    }

    // MARK: Pattern

    static func pattern(_ points: [ReadinessPoint]) -> Pattern? {
        let paired = points.compactMap { point in point.sleepHours.map { ($0, point.readiness) } }
        let long = paired.filter { $0.0 >= enoughSleep }.map(\.1)
        let short = paired.filter { $0.0 < enoughSleep }.map(\.1)
        guard long.count >= 3, short.count >= 3,
              let longAverage = mean(long), let shortAverage = mean(short)
        else { return nil }
        return Pattern(longNights: long.count, longAverage: longAverage, shortNights: short.count, shortAverage: shortAverage)
    }

    // MARK: Helpers

    static func score(_ pillar: Pillar, _ point: ReadinessPoint) -> Double {
        switch pillar {
        case .recovery: return point.recoveryScore
        case .sleep: return point.sleepScore
        case .load: return point.loadScore
        }
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    static func whole(_ value: Double) -> String { "\(Int(value.rounded()))" }

    /// "One", "Two" … "Ten", then digits.
    static func count(_ n: Int) -> String {
        let words = ["Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
        return words.indices.contains(n) ? words[n] : "\(n)"
    }

    private static let iso: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let weekdayName: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEEE"
        return formatter
    }()

    /// "Thursday".
    static func fullWeekday(_ day: String) -> String {
        iso.date(from: day).map(weekdayName.string(from:)) ?? day
    }
}

/// Where the History chart's marks go for a given size. Separate from drawing
/// so positions, gaps and the touch mapping can be tested.
struct HistoryChartGeometry {
    static let inset: CGFloat = 6
    /// The PUSH / MAINTAIN / RECOVER lane on the right.
    static let labelLane: CGFloat = 64

    struct BandLabel: Equatable {
        let text: String
        let y: CGFloat
    }

    let size: CGSize
    let domain: ClosedRange<Double>
    let count: Int
    let runs: [[CGPoint]]
    /// Days whose saved call was Push, except the last day.
    let pushDots: [CGPoint]
    let end: CGPoint?

    init(poster: HistoryPoster, size: CGSize) {
        self.size = size
        count = max(poster.slots.count, 1)
        let values = poster.points.map(\.readiness)
        let low = max(min((values.min() ?? 50) - 5, 45), 0)
        let high = min(max((values.max() ?? 75) + 5, 80), 100)
        domain = low...high

        let readiness = poster.slots.map { $0.point?.readiness }
        let geometry = (size: size, count: count, domain: domain)
        func point(_ index: Int, _ value: Double) -> CGPoint {
            CGPoint(
                x: Self.x(index, width: geometry.size.width, count: geometry.count),
                y: Self.y(value, height: geometry.size.height, domain: geometry.domain)
            )
        }
        runs = SparklineGeometry.runs(readiness).map { run in run.map { point($0.index, $0.value) } }
        let lastIndex = poster.slots.lastIndex { $0.point != nil }
        pushDots = poster.slots.enumerated().compactMap { index, slot in
            guard let saved = slot.point, saved.decision == .push, index != lastIndex else { return nil }
            return point(index, saved.readiness)
        }
        end = lastIndex.flatMap { index in poster.slots[index].point.map { point(index, $0.readiness) } }
    }

    var plotWidth: CGFloat { max(size.width - Self.inset - Self.labelLane, 1) }
    var slotWidth: CGFloat { plotWidth / CGFloat(count) }

    static func x(_ index: Int, width: CGFloat, count: Int) -> CGFloat {
        let plot = max(width - inset - labelLane, 1)
        return inset + plot / CGFloat(max(count, 1)) * (CGFloat(index) + 0.5)
    }

    static func y(_ value: Double, height: CGFloat, domain: ClosedRange<Double>) -> CGFloat {
        let span = max(domain.upperBound - domain.lowerBound, 1)
        let fraction = (min(max(value, domain.lowerBound), domain.upperBound) - domain.lowerBound) / span
        return inset + (1 - CGFloat(fraction)) * max(height - inset * 2, 1)
    }

    func y(_ value: Double) -> CGFloat { Self.y(value, height: size.height, domain: domain) }
    func x(_ index: Int) -> CGFloat { Self.x(index, width: size.width, count: count) }

    /// The push zone, from the top of the plot down to 75.
    var pushZone: CGRect {
        CGRect(x: Self.inset, y: 0, width: plotWidth, height: max(y(75), 0))
    }

    /// Each score range, centred in its stretch of the plot. Ranges, not
    /// calls: a calibrating day can score 80 and still be Maintain, so the
    /// saved Push calls are the dots.
    var bandLabels: [BandLabel] {
        let top = y(domain.upperBound), push = y(75), recover = y(50), bottom = y(domain.lowerBound)
        return [
            BandLabel(text: "75+", y: (top + push) / 2),
            BandLabel(text: "50–74", y: (push + recover) / 2),
            BandLabel(text: "UNDER 50", y: (recover + bottom) / 2),
        ]
    }

    /// The slot under an x position, clamped to the range.
    func slot(atX x: CGFloat) -> Int {
        let raw = Int(((x - Self.inset) / slotWidth).rounded(.down))
        return min(max(raw, 0), count - 1)
    }

    /// The saved day whose mark is nearest an x position; empty days pass to
    /// a neighbour, and an exact tie goes to the newer day.
    static func nearestPoint(atX x: CGFloat, poster: HistoryPoster, width: CGFloat) -> ReadinessPoint? {
        var nearest: (distance: CGFloat, point: ReadinessPoint)?
        for (index, slot) in poster.slots.enumerated() {
            guard let saved = slot.point else { continue }
            let distance = abs(Self.x(index, width: width, count: poster.slots.count) - x)
            if distance <= nearest?.distance ?? .infinity { nearest = (distance, saved) }
        }
        return nearest?.point
    }

    /// Indexes that get a date under the chart: every `stride` days from the
    /// first, minus any too close to the last, which gets its weekday.
    static func axisLabels(_ slots: [HistoryPoster.Slot]) -> [(index: Int, text: String)] {
        guard let last = slots.indices.last else { return [] }
        let stride = slots.count <= 7 ? 3 : (slots.count <= 31 ? 7 : 30)
        var labels = Swift.stride(from: 0, to: last, by: stride)
            .filter { Double(last - $0) >= Double(stride) * 0.6 }
            .map { (index: $0, text: TodayTrend.shortDate(slots[$0].date)) }
        labels.append((index: last, text: RecoveryDates.weekday(slots[last].date)))
        return labels
    }
}
