import SwiftUI

/// The sleep headline with its sticker: your usual time to be asleep with
/// last night's hours on the sticker, or last night's hours with the sleep
/// score while there are too few nights for a usual time. The sticker opens
/// the coach on sleep once today's score is in.
struct SleepPosterHead: View {
    let poster: SleepPoster
    let score: Double?
    let openCoach: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Kept here: the sticker becomes a button when the score arrives.
    @State private var stickerEntrance: Double = 0

    var body: some View {
        let words = poster.headline
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(PosterHeadLayout())
        layout {
            PosterHeadline(lines: words.lines, highlight: words.highlight, spoken: words.spoken)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let openCoach {
                Button(action: openCoach) { sticker }
                    .buttonStyle(.plain)
                    .accessibilityLabel(stickerLabel)
                    .accessibilityHint("Asks the coach about your sleep")
            } else {
                sticker
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(stickerLabel)
            }
        }
    }

    private var sticker: some View {
        let hours = poster.stickerShowsHours || score == nil
        return PosterSticker(
            top: hours ? "Asleep" : "Sleep",
            value: hours ? SleepPosterModel.stickerDuration(poster.asleepMinutes) : "\(Int((score ?? 0).rounded()))",
            bottom: hours ? "hours" : "of 100",
            entrance: $stickerEntrance
        )
    }

    private var stickerLabel: String {
        if poster.stickerShowsHours || score == nil {
            return "\(SleepPosterModel.duration(poster.asleepMinutes)) asleep"
        }
        return "Sleep score \(Int((score ?? 0).rounded())) of 100"
    }
}

/// The latest night on cobalt: its stages through the night, and the stretch
/// between your usual time and when you fell asleep on a late night.
struct SleepNightBlock: View {
    let poster: SleepPoster

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel(poster.nightHeader, color: Poster.onCobalt)
                .accessibilityAddTraits(.isHeader)
            if poster.segments.isEmpty {
                Text("No stage data for this night. Stages need Apple Watch sleep tracking.")
                    .font(PosterFont.text(14, .medium))
                    .foregroundStyle(Poster.onCobalt)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            } else {
                if poster.lateWindow != nil {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Poster.tomato)
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Poster.onTomato, lineWidth: 1.5))
                            .frame(width: 16, height: 9)
                        Text("Usually asleep by now")
                    }
                    .font(PosterFont.text(11, .bold, relativeTo: .caption))
                    .foregroundStyle(Poster.onCobalt)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                }
                PosterEntrance { SleepHypnogram(poster: poster, reveal: $0) }
                    .frame(height: 134)
                    .padding(.top, 14)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(poster.accessibilitySummary)
            }
        }
        .posterBlock()
    }
}

/// Stage lanes through the night, Awake on top and Deep at the bottom.
struct SleepHypnogram: View, Animatable {
    let poster: SleepPoster
    /// The entrance, 0…1; drawn finished at 1.
    var reveal: Double = 1

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let geometry = SleepNightGeometry(poster: poster, size: size)
            let ink = Poster.onTomato
            let cream = Poster.onCobalt
            let small = { (text: String) in
                Text(text.uppercased())
                    .font(PosterFont.text(10, .extraBold, relativeTo: .caption2))
                    .foregroundColor(cream)
            }

            for lane in geometry.lanes {
                context.draw(small(lane.stage.title), at: CGPoint(x: 0, y: lane.y), anchor: .leading)
                var rule = Path()
                rule.move(to: CGPoint(x: SleepNightGeometry.labelWidth, y: lane.y))
                rule.addLine(to: CGPoint(x: size.width, y: lane.y))
                context.stroke(rule, with: .color(cream.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
            }

            // The night draws on from evening to morning.
            let wipe = PosterMotion.easeOut(PosterMotion.window(reveal, start: 0.06, length: 0.5))
            context.drawLayer { night in
                if wipe < 1 {
                    let edge = wipe > 0 ? SleepNightGeometry.labelWidth + (size.width - SleepNightGeometry.labelWidth) * wipe : 0
                    night.clip(to: Path(CGRect(x: 0, y: 0, width: edge, height: size.height)))
                }
                for connector in geometry.connectors {
                    var line = Path()
                    line.move(to: CGPoint(x: connector.x, y: connector.top))
                    line.addLine(to: CGPoint(x: connector.x, y: connector.bottom))
                    night.stroke(line, with: .color(cream.opacity(0.7)), lineWidth: 1.5)
                }
                for block in geometry.blocks {
                    let path = Path(roundedRect: block, cornerRadius: 3)
                    night.fill(path, with: .color(cream))
                    night.stroke(path, with: .color(ink), lineWidth: 1.5)
                }
                // Over the awake blocks before you fell asleep, so they can't hide it.
                if let late = geometry.late {
                    let bar = Path(roundedRect: late, cornerRadius: 3)
                    night.fill(bar, with: .color(Poster.tomato))
                    night.stroke(bar, with: .color(ink), lineWidth: 1.5)
                    if let minutes = poster.minutesLate {
                        night.draw(
                            small("\(SleepPosterModel.duration(minutes)) late"),
                            at: CGPoint(x: late.minX, y: late.minY - 3), anchor: .bottomLeading
                        )
                    }
                }
            }

            for tick in geometry.ticks {
                context.draw(small(tick.text), at: CGPoint(x: tick.x, y: size.height), anchor: .bottom)
            }
        }
        // Labels sit in fixed lanes; the block's summary reads the night.
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// Where the night's marks go for a given size, kept apart from drawing so it
/// can be tested.
struct SleepNightGeometry {
    struct Lane: Equatable {
        let stage: SleepStage
        let y: CGFloat
    }

    struct Connector: Equatable {
        let x: CGFloat
        let top: CGFloat
        let bottom: CGFloat
    }

    struct Tick: Equatable {
        let x: CGFloat
        let text: String
    }

    static let laneOrder: [SleepStage] = [.awake, .rem, .core, .deep]
    static let labelWidth: CGFloat = 44
    static let barHeight: CGFloat = 12
    /// Room above the Awake lane for the late label.
    static let topPad: CGFloat = 16
    /// Room under the Deep lane for the hour labels.
    static let axisHeight: CGFloat = 18

    let lanes: [Lane]
    let blocks: [CGRect]
    let connectors: [Connector]
    let late: CGRect?
    let ticks: [Tick]

    init(poster: SleepPoster, size: CGSize) {
        let segments = poster.segments
        let plotLeft = Self.labelWidth
        let plotWidth = max(size.width - plotLeft - 4, 1)
        let pitch = max(size.height - Self.topPad - Self.axisHeight - Self.barHeight, 0) / CGFloat(Self.laneOrder.count - 1)
        func top(_ stage: SleepStage) -> CGFloat {
            Self.topPad + pitch * CGFloat(Self.laneOrder.firstIndex(of: stage) ?? 0)
        }
        lanes = Self.laneOrder.map { Lane(stage: $0, y: top($0) + Self.barHeight / 2) }

        let starts = segments.map(\.start) + (poster.lateWindow.map { [$0.lowerBound] } ?? [])
        let ends = segments.map(\.end)
        guard let first = starts.min(), let last = ends.max(), last > first else {
            blocks = []
            connectors = []
            late = nil
            ticks = []
            return
        }
        let span = last.timeIntervalSince(first)
        func x(_ date: Date) -> CGFloat {
            plotLeft + CGFloat(date.timeIntervalSince(first) / span) * plotWidth
        }

        blocks = segments.map { segment in
            let minX = x(segment.start)
            return CGRect(x: minX, y: top(segment.stage), width: max(x(segment.end) - minX, 2.5), height: Self.barHeight)
        }
        // Only blocks that meet are joined; a gap in the record stays a gap.
        connectors = zip(segments, segments.dropFirst()).compactMap { previous, next in
            guard previous.stage != next.stage, abs(next.start.timeIntervalSince(previous.end)) <= 60 else { return nil }
            let (a, b) = (top(previous.stage), top(next.stage))
            return Connector(x: x(next.start), top: min(a, b) + Self.barHeight / 2, bottom: max(a, b) + Self.barHeight / 2)
        }
        late = poster.lateWindow.map { window in
            CGRect(x: x(window.lowerBound), y: top(.awake), width: x(window.upperBound) - x(window.lowerBound), height: Self.barHeight)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = poster.timeZone
        let hours = span / 3600
        let step = hours > 10 ? 3 : hours < 4 ? 1 : 2
        var ticks: [Tick] = []
        if var hour = calendar.nextDate(after: first, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) {
            while hour <= last {
                let clock = calendar.component(.hour, from: hour)
                ticks.append(Tick(x: x(hour), text: "\((clock + 11) % 12 + 1) \(clock < 12 ? "AM" : "PM")"))
                guard let next = calendar.date(byAdding: .hour, value: step, to: hour) else { break }
                hour = next
            }
        }
        // Keep the labels clear of the lane names and the right edge.
        self.ticks = ticks.filter { $0.x >= plotLeft + 12 && $0.x <= size.width - 14 }
    }
}

/// "When you slept": a bar per night from falling asleep to waking, over
/// the last 14 nights, against your usual times.
struct SleepFortnightBlock: View {
    let fortnight: SleepFortnight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("When you slept", color: Poster.onCobalt)
                .accessibilityAddTraits(.isHeader)
            if fortnight.hasSpans {
                legend.padding(.top, 4)
                VStack(alignment: .leading, spacing: 6) {
                    PosterEntrance { SleepFortnightChart(fortnight: fortnight, reveal: $0) }
                        .frame(height: 160)
                        // The summary, then one stop per recorded night.
                        .accessibilityChildren {
                            Text(fortnight.accessibilitySummary)
                            ForEach(Array(fortnight.nightLabels.enumerated()), id: \.offset) { _, label in
                                Text(label)
                            }
                        }
                    SleepFortnightAxis(fortnight: fortnight)
                }
                .padding(.top, 14)
            } else {
                let message = "No sleep times in the last 14 nights. They appear after your Watch records sleep and Today syncs Health."
                Text(message)
                    .font(PosterFont.text(14, .medium))
                    .foregroundStyle(Poster.onCobalt)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                    // The nights recorded without times still read one by one.
                    .accessibilityChildren {
                        Text(message)
                        ForEach(Array(fortnight.nightLabels.enumerated()), id: \.offset) { _, label in
                            Text(label)
                        }
                    }
            }
        }
        .posterBlock()
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { legendItems }.lineLimit(1)
            VStack(alignment: .leading, spacing: 4) { legendItems }
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(PosterFont.text(11, .bold, relativeTo: .caption))
        .foregroundStyle(Poster.onCobalt)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var legendItems: some View {
        legendItem("Asleep") { bar(Poster.onCobalt) }
        if fortnight.hasLate {
            legendItem("30+ min late") { bar(Poster.tomato) }
        }
        if let usual = fortnight.usualLabel {
            legendItem(usual) {
                Rectangle()
                    .stroke(Poster.onCobalt, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: 14, height: 0)
                    .frame(height: 9)
            }
        }
    }

    private func bar(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Poster.onTomato, lineWidth: 1.5))
            .frame(width: 9, height: 12)
    }

    private func legendItem<Swatch: View>(_ text: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 5) {
            swatch()
            Text(text)
        }
    }
}

/// Evening at the top, morning at the bottom; missing nights stay empty.
struct SleepFortnightChart: View, Animatable {
    let fortnight: SleepFortnight
    /// The entrance, 0…1; drawn finished at 1.
    var reveal: Double = 1

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let geometry = SleepFortnightGeometry(fortnight: fortnight, size: size)
            let cream = Poster.onCobalt
            let plotRight = size.width - SleepFortnightGeometry.labelLane + 4

            for line in geometry.hourLines {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: line.y))
                path.addLine(to: CGPoint(x: plotRight, y: line.y))
                context.stroke(path, with: .color(cream.opacity(0.18)), lineWidth: 1)
                let label = Text(line.text)
                    .font(PosterFont.text(10, .extraBold, relativeTo: .caption2))
                    .foregroundColor(cream)
                context.draw(label, at: CGPoint(x: size.width, y: line.y), anchor: .trailing)
            }
            for y in geometry.usualLines {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: plotRight, y: y))
                context.stroke(path, with: .color(cream.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            // Each night grows down from bedtime, left to right.
            for (order, bar) in geometry.bars.enumerated() {
                let grow = PosterMotion.barRise(reveal, index: order, count: geometry.bars.count)
                guard grow > 0 else { continue }
                let rect = CGRect(x: bar.rect.minX, y: bar.rect.minY, width: bar.rect.width, height: bar.rect.height * grow)
                let path = Path(roundedRect: rect, cornerRadius: min(3, rect.height / 2))
                context.fill(path, with: .color(bar.isLate ? Poster.tomato : cream))
                context.stroke(path, with: .color(Poster.onTomato), lineWidth: 1.5)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

struct SleepFortnightGeometry {
    struct Bar: Equatable {
        let index: Int
        let rect: CGRect
        let isLate: Bool
    }

    struct HourLine: Equatable {
        let y: CGFloat
        let text: String
    }

    /// Room on the right for the hour labels.
    static let labelLane: CGFloat = 44
    static let verticalPad: CGFloat = 6

    let bars: [Bar]
    let usualLines: [CGFloat]
    let hourLines: [HourLine]
    /// Minutes after noon at the top and bottom of the chart, on whole hours.
    let domain: ClosedRange<Int>

    init(fortnight: SleepFortnight, size: CGSize) {
        let nights = fortnight.nights
        let slot = max(size.width - Self.labelLane, 0) / CGFloat(max(nights.count, 1))
        let usual = fortnight.usualSpan.map { [$0.onset, $0.wake] } ?? []
        let spans = nights.compactMap { night in night.onset.flatMap { onset in night.barEnd.map { (onset, $0) } } }
        let times = spans.flatMap { [$0.0, $0.1] } + usual
        let low = ((times.min() ?? 600) - 15).flooredToHour
        let high = max(((times.max() ?? 1140) + 15).ceiledToHour, low + 60)
        domain = low...high
        let top = Self.verticalPad
        let height = max(size.height - top * 2, 0)
        func y(_ minutes: Int) -> CGFloat {
            top + CGFloat(minutes - low) / CGFloat(high - low) * height
        }

        let width = min(8, slot * 0.55)
        bars = nights.enumerated().compactMap { index, night in
            guard let onset = night.onset, let wake = night.barEnd else { return nil }
            let x = slot * (CGFloat(index) + 0.5)
            // A short night still shows as a mark.
            let height = max(y(wake) - y(onset), 3)
            return Bar(index: index, rect: CGRect(x: x - width / 2, y: y(onset), width: width, height: height), isLate: night.isLate)
        }
        usualLines = usual.map(y)

        let hours = (high - low) / 60
        let step = max(1, Int((Double(hours) / 4).rounded(.up))) * 60
        hourLines = stride(from: low, through: high, by: step).map {
            HourLine(y: y($0), text: Self.hourText($0))
        }
    }

    /// "11 PM" for a whole hour in minutes after noon.
    static func hourText(_ minutes: Int) -> String {
        let clock = SleepPosterModel.clock(minutes)
        return clock.replacingOccurrences(of: ":00", with: "")
    }
}

private extension Int {
    var flooredToHour: Int { Int((Double(self) / 60).rounded(.down)) * 60 }
    var ceiledToHour: Int { Int((Double(self) / 60).rounded(.up)) * 60 }
}

/// The first night of each week under the bars, then the last night's weekday.
private struct SleepFortnightAxis: View {
    let fortnight: SleepFortnight

    var body: some View {
        GeometryReader { proxy in
            let slot = proxy.size.width / CGFloat(max(fortnight.nights.count, 1))
            ForEach(fortnight.axisLabels, id: \.index) { label in
                Text(label.text)
                    .font(PosterFont.text(10, .extraBold, relativeTo: .caption2))
                    .foregroundStyle(Poster.onCobalt)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: slot * 3)
                    .position(x: slot * (CGFloat(label.index) + 0.5), y: proxy.size.height / 2)
            }
        }
        .frame(height: 14)
        .padding(.trailing, SleepFortnightGeometry.labelLane)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// "Last 14 nights": averages and spread of the nights recorded.
struct SleepFortnightTable: View {
    let fortnight: SleepFortnight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("Last 14 nights")
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
            if let average = fortnight.averageAsleep {
                row("Average asleep", SleepPosterModel.duration(average))
            }
            if let onset = fortnight.averageOnset {
                row("Average time asleep by", SleepPosterModel.clock(onset))
            }
            if let spread = fortnight.onsetSpread {
                row("Sleep times ranged over", SleepPosterModel.duration(spread))
            }
            row("Nights under 7 hours", "\(fortnight.shortNights) of \(fortnight.recorded.count)")
            PosterRule()
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(PosterFont.text(15, .bold))
                Spacer(minLength: 8)
                Text(value).font(PosterFont.display(17, relativeTo: .body))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(PosterFont.text(15, .bold))
                Text(value).font(PosterFont.display(17, relativeTo: .body))
            }
        }
        .foregroundStyle(Poster.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: Space.target, alignment: .leading)
        .overlay(alignment: .top) { PosterRule() }
        .accessibilityElement(children: .combine)
    }
}

/// "Tonight": your usual time to be asleep and what your usual wake-up
/// gives you, with a way into the coach.
struct SleepTonightCard: View {
    let tonight: (title: String, body: String)?
    let askCoach: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("Tonight")
            Text(tonight?.title ?? "Ask about tonight.")
                .font(PosterFont.display(20, relativeTo: .title3))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            Text([tonight?.body, "The coach sees your sleep score and what drove it."].compactMap { $0 }.joined(separator: " "))
                .font(PosterFont.text(15, .medium))
                .foregroundStyle(Poster.ink)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Button("Ask the coach →", action: askCoach)
                .buttonStyle(PosterButtonStyle())
                .padding(.trailing, 5)
                .padding(.top, 14)
                .padding(.bottom, 5)
        }
        .posterCard()
    }
}

/// Placeholder in the shape of the sleep head and night block while nights load.
struct SleepHeadSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(width: 190, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 220, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 160, height: 46, cornerRadius: 4)
            }
            SkeletonLines(count: 2, lineHeight: 14)
            SkeletonBlock(height: 180, cornerRadius: Poster.radius)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading sleep")
    }
}
