import Accessibility
import SwiftUI

/// The decision headline with the readiness sticker beside it, or under it at
/// accessibility sizes. The sticker opens the coach on readiness.
struct TodayPosterHead: View {
    let today: TodayDTO
    let openCoach: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = TodayPosterModel.headline(today.decision)
        let headline = PosterHeadline(lead: words.lead, highlight: words.highlight, tail: words.tail)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                headline.frame(maxWidth: .infinity, alignment: .leading)
                Button(action: openCoach) {
                    PosterSticker(top: "Ready", value: "\(Int(today.readiness.rounded()))", bottom: "of 100")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(stickerLabel)
                .accessibilityHint("Asks the coach about today's score")
            }
            if today.isSleepPending {
                Label(Self.sleepPendingNote, systemImage: "moon.zzz")
                    .font(PosterFont.text(13, .medium, relativeTo: .footnote))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static let sleepPendingNote = "Showing last night — you haven't slept yet tonight"

    private var stickerLabel: String {
        var label = "Readiness \(Int(today.readiness.rounded())) of 100"
        if today.isSleepPending { label += ". Showing last night; you haven't slept yet tonight." }
        return label
    }
}

/// "Last four weeks": readiness as a line over nightly sleep bars, on cobalt.
struct TodayTrendBlock: View {
    /// Whether the chart's two resources are still loading or failed with nothing to show.
    struct State: Equatable {
        let isLoading: Bool
        let failed: Bool

        /// Per series: whether a response has arrived, whether it gives the
        /// chart anything to draw, and whether the last request failed. Nil
        /// before the first request. A failed refresh counts as failed unless
        /// the series still has something to draw.
        init(
            history: (loaded: Bool, hasPoints: Bool, hasError: Bool)?,
            sleep: (loaded: Bool, hasPoints: Bool, hasError: Bool)?
        ) {
            let series = [history, sleep]
            isLoading = series.contains { $0.map { !$0.loaded && !$0.hasError } ?? true }
            failed = series.contains { $0.map { $0.hasError && !$0.hasPoints } ?? false }
        }
    }

    let trend: TodayTrend
    let state: State
    let retry: () -> Void
    let showHistory: () -> Void
    /// Sleep and readiness history load separately, so each series keeps its
    /// own entrance. The bars play when sleep arrives; the line waits until
    /// both have loaded so it never draws ahead of bars still to come.
    @SwiftUI.State private var barsEntrance: Double = 0
    @SwiftUI.State private var lineEntrance: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("Last four weeks", color: Poster.onCobalt)
            if trend.hasData {
                legend.padding(.top, 6)
                VStack(alignment: .leading, spacing: 6) {
                    TodayTrendChart(trend: trend, bars: barsEntrance, line: lineEntrance, fades: reduceMotion)
                        .frame(height: 126)
                    TodayTrendAxis(trend: trend)
                }
                .padding(.top, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(trend.accessibilitySummary)
                .accessibilityChartDescriptor(TodayTrendChartDescriptor(trend: trend))
                if state.failed { failure("Part of this chart didn't load.") }
            } else if state.failed {
                failure("Couldn't load your last four weeks.")
            } else {
                message(state.isLoading ? "Loading your last four weeks…" : "Not enough history yet. Your chart fills in as nights sync.")
            }
            dashedRule.padding(.top, 12)
            HStack {
                Spacer()
                Button("History →", action: showHistory)
                    .buttonStyle(PosterLinkStyle(color: Poster.onCobalt))
                    .accessibilityLabel("Readiness history")
            }
            // The link keeps its 44pt target; the block's padding absorbs the slack.
            .padding(.bottom, -10)
        }
        .posterEntrance($barsEntrance, when: trend.hasSleep)
        .posterEntrance($lineEntrance, when: Self.lineCanEnter(trend: trend, state: state))
        .posterBlock()
    }

    /// The readiness line plays once it has points and sleep has settled,
    /// so bars arriving later can't rise under a line already drawn.
    static func lineCanEnter(trend: TodayTrend, state: State) -> Bool {
        trend.hasReadiness && !state.isLoading
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(PosterFont.text(14, .medium))
            .foregroundStyle(Poster.onCobalt)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
    }

    private func failure(_ text: String) -> some View {
        PosterSplitRow {
            message(text)
        } trailing: {
            Button("Retry", action: retry)
                .buttonStyle(PosterLinkStyle(color: Poster.onCobalt))
                .accessibilityLabel("Retry loading the chart")
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { legendItems }
            VStack(alignment: .leading, spacing: 4) { legendItems }
        }
        .font(PosterFont.text(11, .bold, relativeTo: .caption))
        .foregroundStyle(Poster.onCobalt)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var legendItems: some View {
        if trend.hasReadiness {
            legendItem("Readiness") {
                Capsule().fill(Poster.onCobalt).frame(width: 14, height: 2.5)
            }
        }
        if trend.hasSleep {
            legendItem("Sleep") {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Poster.onCobalt)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Poster.onTomato, lineWidth: 1.5))
                    .frame(width: 8, height: 10)
            }
        }
        if let average = trend.sleepAverage {
            legendItem("avg \(DurationFormat.short(average))") {
                DashedLine().stroke(Poster.onCobalt, style: StrokeStyle(lineWidth: 1.5, dash: [2, 3])).frame(width: 12, height: 1.5)
            }
        }
    }

    private func legendItem<Swatch: View>(_ text: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 5) {
            swatch()
            Text(text).lineLimit(1)
        }
    }

    private var dashedRule: some View {
        DashedLine()
            .stroke(Poster.onCobalt, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .frame(height: 2)
            .accessibilityHidden(true)
    }
}

/// A horizontal line through the middle of its frame, for dashed rules.
private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// Readiness in the top lane, sleep bars in the bottom lane, one slot per day.
/// Missing days stay empty; today's bar and dot are tomato.
struct TodayTrendChart: View, Animatable {
    let trend: TodayTrend
    /// The sleep bars' and readiness line's entrances, 0…1; drawn finished at 1.
    var bars: Double = 1
    var line: Double = 1
    /// Reduced Motion: each series is drawn finished and fades in instead.
    var fades = false

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(bars, line) }
        set { (bars, line) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Canvas { context, size in
            let geometry = TodayTrendGeometry(trend: trend, size: size)
            let bars = fades ? 1 : self.bars
            let line = fades ? 1 : self.line

            context.opacity = fades ? self.bars : 1
            if let average = geometry.sleepAverageY {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: average))
                path.addLine(to: CGPoint(x: size.width, y: average))
                let shown = PosterMotion.window(bars, start: 0, length: 0.2)
                context.stroke(path, with: .color(Poster.onCobalt.opacity(0.55 * shown)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }

            // Bars rise left to right, then the line draws on over them.
            for (index, bar) in geometry.bars.enumerated() {
                let rise = PosterMotion.barRise(bars, index: index, count: geometry.bars.count)
                guard rise > 0 else { continue }
                let height = bar.rect.height * rise
                let rect = CGRect(x: bar.rect.minX, y: bar.rect.maxY - height, width: bar.rect.width, height: height)
                let shape = Path(roundedRect: rect, cornerRadius: min(2, height / 2))
                context.fill(shape, with: .color(bar.isLast ? Poster.tomato : Poster.onCobalt))
                context.stroke(shape, with: .color(Poster.onTomato), lineWidth: 1.5)
            }

            context.opacity = fades ? self.line : 1
            let draw = PosterMotion.lineDraw(line)
            if draw > 0 {
                context.drawLayer { layer in
                    if draw < 1 {
                        layer.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * draw, height: size.height)))
                    }
                    for run in geometry.readinessRuns {
                        if run.count == 1, let point = run.first {
                            let dot = Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
                            layer.fill(dot, with: .color(Poster.onCobalt))
                        } else {
                            var path = Path()
                            path.addLines(run)
                            layer.stroke(path, with: .color(Poster.onCobalt), style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
            }

            let pop = PosterMotion.endPop(line)
            if pop > 0, let end = geometry.readinessEnd, let value = trend.days.last?.readiness {
                let radius = 5 * pop
                let dot = Path(ellipseIn: CGRect(x: end.x - radius, y: end.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(Poster.tomato))
                context.stroke(dot, with: .color(Poster.onTomato), lineWidth: 1.5)
                let label = Text("\(Int(value.rounded()))")
                    .font(PosterFont.display(13, relativeTo: .caption))
                    .foregroundColor(Poster.onCobalt)
                context.opacity = min(pop, 1) * (fades ? self.line : 1)
                // On a cobalt patch so the line coming in can't cut through it.
                let text = context.resolve(label)
                let textSize = text.measure(in: CGSize(width: 80, height: 40))
                let frame = CGRect(x: end.x - 9 - textSize.width, y: end.y - textSize.height / 2,
                                   width: textSize.width, height: textSize.height)
                context.fill(Path(roundedRect: frame.insetBy(dx: -3, dy: -1), cornerRadius: 3), with: .color(Poster.cobalt))
                context.draw(text, in: frame)
            }
        }
        // The end label sits in a fixed-height lane; the summary reads the value.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// Where the chart's marks go for a given size. Separate from drawing so the
/// lanes and gaps can be tested.
struct TodayTrendGeometry {
    struct Bar: Equatable {
        let rect: CGRect
        let isLast: Bool
    }

    let bars: [Bar]
    let readinessRuns: [[CGPoint]]
    let readinessEnd: CGPoint?
    let sleepAverageY: CGFloat?

    /// Room on each side so the end marker isn't clipped. The axis uses it too.
    static let inset: CGFloat = 6

    init(trend: TodayTrend, size: CGSize) {
        let count = max(trend.days.count, 1)
        let inset = Self.inset
        let slot = max(size.width - inset * 2, 0) / CGFloat(count)
        let base = size.height - 1
        let barWidth = min(7, slot * 0.6)
        // Sleep fills the bottom half, from 3 hours up to the longest night (9h at least).
        let sleepFloor = 3.0
        let sleepTop = max(9, trend.days.compactMap(\.sleepHours).max() ?? 9)
        let sleepSpan = size.height * 0.5
        func sleepY(_ hours: Double) -> CGFloat {
            let fraction = min(max((hours - sleepFloor) / (sleepTop - sleepFloor), 0.04), 1)
            return base - CGFloat(fraction) * sleepSpan
        }
        // Readiness fills the top third, or the whole chart when there are no
        // sleep bars, scaled to its own range so a steady month still shows its
        // small moves.
        let readiness = trend.days.map(\.readiness)
        let domain = SparklineGeometry.domain(readiness).map { range in
            max(0, range.lowerBound - 4)...min(100, range.upperBound + 4)
        }
        let top: CGFloat = 8
        let laneHeight = trend.hasSleep ? size.height * 0.34 : max(size.height - top - 16, 0)
        func readinessY(_ value: Double) -> CGFloat {
            guard let domain, domain.upperBound > domain.lowerBound else { return top + laneHeight / 2 }
            let fraction = (value - domain.lowerBound) / (domain.upperBound - domain.lowerBound)
            return top + CGFloat(1 - fraction) * laneHeight
        }
        func x(_ index: Int) -> CGFloat { inset + slot * (CGFloat(index) + 0.5) }

        bars = trend.days.enumerated().compactMap { index, day in
            guard let hours = day.sleepHours else { return nil }
            let y = sleepY(hours)
            return Bar(
                rect: CGRect(x: x(index) - barWidth / 2, y: y, width: barWidth, height: base - y),
                isLast: index == trend.days.count - 1
            )
        }
        readinessRuns = SparklineGeometry.runs(readiness).map { run in
            run.map { CGPoint(x: x($0.index), y: readinessY($0.value)) }
        }
        readinessEnd = trend.days.last?.readiness.map { CGPoint(x: x(trend.days.count - 1), y: readinessY($0)) }
        sleepAverageY = trend.sleepAverage.map(sleepY)
    }
}

/// The chart for VoiceOver's chart rotor and Audio Graphs: readiness and sleep
/// per dated day, so the values aren't only in the averaged summary.
struct TodayTrendChartDescriptor: AXChartDescriptorRepresentable {
    let trend: TodayTrend

    /// One y axis, so one metric: readiness on 0–100 when there is any,
    /// otherwise sleep in hours. The summary covers both.
    func makeChartDescriptor() -> AXChartDescriptor {
        let names = trend.days.map { TodayTrend.shortDate($0.date) }
        let series: AXDataSeriesDescriptor
        let yAxis: AXNumericDataAxisDescriptor
        if trend.hasReadiness {
            let points = trend.days.enumerated().compactMap { index, day in
                day.readiness.map { AXDataPoint(x: names[index], y: $0, label: "Readiness \(Int($0.rounded()))") }
            }
            // Missing days are gaps in the line; a continuous series would join them.
            series = AXDataSeriesDescriptor(name: "Readiness", isContinuous: !trend.readinessHasGaps, dataPoints: points)
            yAxis = AXNumericDataAxisDescriptor(title: "Readiness", range: 0...100, gridlinePositions: []) {
                "\(Int($0.rounded()))"
            }
        } else {
            let points = trend.days.enumerated().compactMap { index, day in
                day.sleepHours.map { AXDataPoint(x: names[index], y: $0, label: "Sleep \(DurationFormat.long($0))") }
            }
            let top = max(trend.days.compactMap(\.sleepHours).max() ?? 0, 1).rounded(.up)
            series = AXDataSeriesDescriptor(name: "Sleep", isContinuous: false, dataPoints: points)
            yAxis = AXNumericDataAxisDescriptor(title: "Sleep hours", range: 0...top, gridlinePositions: []) {
                DurationFormat.long($0)
            }
        }
        return AXChartDescriptor(
            title: "Last four weeks",
            summary: trend.accessibilitySummary,
            xAxis: AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: names),
            yAxis: yAxis,
            additionalAxes: [],
            series: [series]
        )
    }

    /// VoiceOver keeps the descriptor it built; refresh it when the chart redraws.
    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let current = makeChartDescriptor()
        descriptor.summary = current.summary
        descriptor.xAxis = current.xAxis
        descriptor.yAxis = current.yAxis
        descriptor.series = current.series
    }
}

/// Week-start dates under the chart, then the last day ("Today" or its date).
private struct TodayTrendAxis: View {
    let trend: TodayTrend

    var body: some View {
        GeometryReader { proxy in
            let slot = proxy.size.width / CGFloat(max(trend.days.count, 1))
            ForEach(trend.axisLabels, id: \.index) { label in
                let isLast = label.index == trend.days.count - 1
                Text(label.text)
                    .font(PosterFont.text(10, .extraBold, relativeTo: .caption2))
                    .foregroundStyle(Poster.onCobalt)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: isLast ? proxy.size.width : nil, alignment: isLast ? .trailing : .leading)
                    .offset(x: isLast ? 0 : slot * CGFloat(label.index))
            }
        }
        .frame(height: 14)
        .padding(.horizontal, TodayTrendGeometry.inset)
        // Fixed slots: larger labels collide. The block's summary carries the dates.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// One "What's driving it" row. Tapping opens the coach on its pillar.
struct TodayDriverRow: View {
    let name: String
    let value: String
    let tag: TodayDriver.Tag?
    let alarm: Bool
    let caption: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(name)
                            .font(PosterFont.text(15, .extraBold, relativeTo: .headline))
                            .fixedSize(horizontal: false, vertical: true)
                        if let tag { PosterTag(text: tag.rawValue, alarm: alarm) }
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    Text(value)
                        .font(PosterFont.display(22, relativeTo: .title2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(caption)
                    .font(PosterFont.text(13.5, .medium, relativeTo: .footnote))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Poster.ink)
            .padding(.top, 11)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { PosterRule() }
        .accessibilityLabel([name, value, tag?.rawValue, caption].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Asks the coach about \(name.lowercased())")
    }
}

/// "For today": the advisor's prescription, what happens if it's ignored, the
/// one main button, and a way to Train.
struct TodayPlanCard: View {
    let note: AdvisorNote
    let askCoach: () -> Void
    let openTrain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("For today")
            Text(note.prescription)
                .font(PosterFont.display(20, relativeTo: .title3))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            if !note.ifIgnored.isEmpty {
                Text(note.ifIgnored)
                    .font(PosterFont.text(15, .medium))
                    .foregroundStyle(Poster.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            Button("Ask the coach →", action: askCoach)
                .buttonStyle(PosterButtonStyle())
                .padding(.trailing, 5)
                .padding(.top, 14)
                .padding(.bottom, 5)
            DashedLine()
                .stroke(Poster.ink, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                .frame(height: 2)
                .padding(.top, 12)
                .accessibilityHidden(true)
            PosterSplitRow {
                Text("Your workouts and load")
                    .font(PosterFont.text(14, .bold, relativeTo: .subheadline))
                    .foregroundStyle(Poster.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } trailing: {
                Button("Train →", action: openTrain)
                    .buttonStyle(PosterLinkStyle())
                    .accessibilityLabel("Open Train")
            }
        }
        .posterCard()
    }
}

/// Placeholder in the shape of the Poster Today screen while the first sync runs.
struct TodayPosterSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(width: 210, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 240, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 170, height: 46, cornerRadius: 4)
            }
            SkeletonLines(count: 2, lineHeight: 14)
            SkeletonBlock(height: 190, cornerRadius: Poster.radius)
            SkeletonLines(count: 3, lineHeight: 18)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading today")
    }
}
