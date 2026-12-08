import Accessibility
import SwiftUI

/// The recovery headline with the recovery sticker beside it, or under it at
/// accessibility sizes and wherever the headline can't shrink to fit beside
/// it. The sticker opens the coach on recovery.
struct RecoveryPosterHead: View {
    let today: TodayDTO
    let currentDay: String
    let openCoach: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let score = Pillar.recovery.score(in: today.pillars).score
        let words = RecoveryPosterModel.headline(score: score, scoredDay: today.date, currentDay: currentDay)
        let head = PillarHeadModel(pillar: .recovery, today: today, currentDay: currentDay)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(PosterHeadLayout())
        VStack(alignment: .leading, spacing: 12) {
            layout {
                PosterHeadline(lead: words.lead, highlight: words.highlight, tail: words.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: openCoach) {
                    PosterSticker(top: "Recovery", value: "\(Int(score.rounded()))", bottom: "of 100")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(head.hasCaveat ? "Recovery \(Int(score.rounded())) of 100. \(head.note)." : "Recovery \(Int(score.rounded())) of 100")
                .accessibilityHint("Asks the coach about this recovery score")
            }
            if head.hasCaveat {
                Label(head.note, systemImage: "exclamationmark.circle")
                    .font(PosterFont.text(13, .medium, relativeTo: .footnote))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A headline and its sticker, bottom-aligned side by side while the headline
/// can shrink to fit beside the sticker, and stacked once it can't.
struct PosterHeadLayout: Layout {
    var spacing: CGFloat = 8
    var stackedSpacing: CGFloat = 16
    /// `PosterHeadline` shrinks its lines to half size. A little over half
    /// leaves room for the highlight's padding, which doesn't shrink.
    var minimumScale: CGFloat = 0.55

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let headIdeal = subviews[0].sizeThatFits(.unspecified)
        let sticker = subviews[1].sizeThatFits(.unspecified)
        let width = proposal.width ?? headIdeal.width + spacing + sticker.width
        if sideBySide(width: width, head: headIdeal.width, sticker: sticker.width) {
            let head = subviews[0].sizeThatFits(ProposedViewSize(width: width - spacing - sticker.width, height: nil))
            return CGSize(width: width, height: max(head.height, sticker.height))
        }
        let head = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: head.height + stackedSpacing + sticker.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let headIdeal = subviews[0].sizeThatFits(.unspecified)
        let sticker = subviews[1].sizeThatFits(.unspecified)
        if sideBySide(width: bounds.width, head: headIdeal.width, sticker: sticker.width) {
            let headWidth = bounds.width - spacing - sticker.width
            let head = subviews[0].sizeThatFits(ProposedViewSize(width: headWidth, height: nil))
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.maxY - head.height),
                proposal: ProposedViewSize(width: headWidth, height: head.height)
            )
            subviews[1].place(
                at: CGPoint(x: bounds.maxX - sticker.width, y: bounds.maxY - sticker.height),
                proposal: ProposedViewSize(sticker)
            )
        } else {
            let head = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: head.height))
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + head.height + stackedSpacing),
                proposal: ProposedViewSize(sticker)
            )
        }
    }

    func sideBySide(width: CGFloat, head: CGFloat, sticker: CGFloat) -> Bool {
        head * minimumScale + spacing + sticker <= width
    }
}

/// "Last 30 days" of HRV or resting heart rate against your usual range, on cobalt.
struct RecoveryTrendBlock: View {
    let trend: RecoveryTrend
    @Binding var metric: RecoveryMetric
    let isLoading: Bool
    let failed: Bool
    let retry: () -> Void
    /// Kept above the data branch so a metric with no readings doesn't reset it.
    @State private var entrance: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterSplitRow {
                PosterLabel("Last 30 days", color: Poster.onCobalt)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                RecoveryMetricToggle(metric: $metric)
            }
            if trend.hasData {
                legend.padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    RecoveryTrendChart(trend: trend, reveal: reduceMotion ? 1 : entrance)
                        .opacity(reduceMotion ? entrance : 1)
                        .frame(height: 132)
                    RecoveryTrendAxis(trend: trend)
                }
                .padding(.top, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(trend.accessibilitySummary)
                .accessibilityChartDescriptor(RecoveryTrendChartDescriptor(trend: trend))
                if failed { failure("Couldn't refresh this chart.") }
            } else if failed {
                failure("Couldn't load your last 30 days.")
            } else {
                message(isLoading
                    ? "Loading your last 30 days…"
                    : "No \(trend.metric.title) readings in the last 30 days. They appear after your Watch records them and Today syncs Health.")
            }
        }
        .posterEntrance($entrance, when: trend.hasData)
        .posterBlock()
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
                .accessibilityLabel("Retry loading recovery data")
        }
    }

    @ViewBuilder private var legend: some View {
        if trend.bandLabel != nil || trend.hasOffDays {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { legendItems }.lineLimit(1)
                // Stacked items wrap rather than truncate at large text sizes.
                VStack(alignment: .leading, spacing: 4) { legendItems }
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(PosterFont.text(11, .bold, relativeTo: .caption))
            .foregroundStyle(Poster.onCobalt)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var legendItems: some View {
        if let band = trend.bandLabel {
            legendItem(band) {
                Rectangle()
                    .fill(Poster.onCobalt.opacity(0.3))
                    .overlay(Rectangle().strokeBorder(Poster.onCobalt.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
                    .frame(width: 14, height: 9)
            }
        }
        if trend.hasOffDays {
            legendItem(trend.offLabel) {
                Circle()
                    .fill(Poster.tomato)
                    .overlay(Circle().strokeBorder(Poster.onTomato, lineWidth: 1.25))
                    .frame(width: 9, height: 9)
            }
        }
    }

    private func legendItem<Swatch: View>(_ text: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 5) {
            swatch()
            Text(text)
        }
    }
}

/// The HRV / Resting HR pills.
struct RecoveryMetricToggle: View {
    @Binding var metric: RecoveryMetric

    var body: some View {
        HStack(spacing: 4) {
            ForEach(RecoveryMetric.allCases, id: \.self) { option in
                let isOn = option == metric
                Button { metric = option } label: {
                    Text(option.shortTitle.uppercased())
                        .font(PosterFont.text(10.5, .extraBold, relativeTo: .caption))
                        .tracking(0.4)
                        .lineLimit(1)
                        .foregroundStyle(isOn ? Poster.onTomato : Poster.onCobalt)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(isOn ? Poster.onCobalt : Color.clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(isOn ? Poster.onTomato : Poster.onCobalt, lineWidth: Poster.rule))
                        .frame(minHeight: Space.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityHint(isOn ? "" : "Shows \(option.title) in the chart")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// The value line over your usual band. Days outside it on the side that is
/// worse for you get tomato dots; missing days stay gaps.
struct RecoveryTrendChart: View, Animatable {
    let trend: RecoveryTrend
    /// The entrance, 0…1; drawn finished at 1.
    var reveal: Double = 1

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let geometry = RecoveryTrendGeometry(trend: trend, size: size)
            let dash = StrokeStyle(lineWidth: 1.25, dash: [4, 3])
            let draw = PosterMotion.lineDraw(reveal, start: PosterMotion.lineOnlyStart)
            let drawnX = size.width * draw

            // The band fades in, the line draws on, and each dot pops as the line reaches it.
            context.opacity = PosterMotion.easeOut(PosterMotion.window(reveal, start: 0, length: 0.24))
            if let band = geometry.band {
                context.fill(Path(band), with: .color(Poster.onCobalt.opacity(0.16)))
                for y in [band.minY, band.maxY] {
                    var line = Path()
                    line.move(to: CGPoint(x: band.minX, y: y))
                    line.addLine(to: CGPoint(x: band.maxX, y: y))
                    context.stroke(line, with: .color(Poster.onCobalt.opacity(0.7)), style: dash)
                }
            }
            for label in geometry.bandLabels {
                let text = Text(label.text)
                    .font(PosterFont.text(10, .extraBold, relativeTo: .caption2))
                    .foregroundColor(Poster.onCobalt)
                context.draw(text, at: CGPoint(x: size.width, y: label.y), anchor: label.anchor)
            }
            context.opacity = 1

            if draw > 0 {
                context.drawLayer { layer in
                    if draw < 1 {
                        layer.clip(to: Path(CGRect(x: 0, y: 0, width: drawnX, height: size.height)))
                    }
                    for run in geometry.runs {
                        if run.count == 1, let point = run.first {
                            let dot = Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
                            layer.fill(dot, with: .color(Poster.onCobalt))
                        } else {
                            var line = Path()
                            line.addLines(run)
                            layer.stroke(line, with: .color(Poster.onCobalt), style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
            }

            for point in geometry.offPoints where draw >= 1 || point.x <= drawnX {
                // Pops over the next tenth of the chart's width the line covers.
                let pop = draw >= 1 ? 1 : PosterMotion.backOut(Double((drawnX - point.x) / max(size.width * 0.1, 1)))
                let radius = 3.2 * pop
                let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(Poster.tomato))
                context.stroke(dot, with: .color(Poster.onTomato), lineWidth: 1.25)
            }

            let pop = PosterMotion.endPop(reveal, lineStart: PosterMotion.lineOnlyStart)
            if pop > 0, let end = geometry.end, let last = trend.days.last, let value = last.value {
                let radius = 5 * pop
                let dot = Path(ellipseIn: CGRect(x: end.x - radius, y: end.y - radius, width: radius * 2, height: radius * 2))
                context.opacity = min(pop, 1)
                context.fill(dot, with: .color(last.isOff ? Poster.tomato : Poster.onCobalt))
                context.stroke(dot, with: .color(Poster.onTomato), lineWidth: 1.5)
                let label = Text("\(trend.metric.vital.format(value)) \(trend.metric.unit)")
                    .font(PosterFont.display(13, relativeTo: .caption))
                    .foregroundColor(Poster.onCobalt)
                // On a cobalt patch so an earlier stretch of the line can't cut it.
                let text = context.resolve(label)
                let textSize = text.measure(in: CGSize(width: 80, height: 40))
                let below = geometry.endLabelBelow
                let frame = CGRect(
                    x: end.x + 6 - textSize.width,
                    y: below ? end.y + 8 : end.y - 8 - textSize.height,
                    width: textSize.width, height: textSize.height
                )
                context.fill(Path(roundedRect: frame.insetBy(dx: -3, dy: -1), cornerRadius: 3), with: .color(Poster.cobalt))
                context.draw(text, in: frame)
            }
        }
        // Labels sit in fixed lanes; the summary and descriptor read the values.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// Where the chart's marks go for a given size. Separate from drawing so the
/// band, gaps and off-band dots can be tested.
struct RecoveryTrendGeometry {
    struct BandLabel: Equatable {
        let text: String
        let y: CGFloat
        /// Centred on its rule, or pushed outside the band when the two rules
        /// are too close for both labels.
        let anchor: UnitPoint
    }

    let runs: [[CGPoint]]
    /// Days outside the band on the worse side, except the last day, which
    /// gets the end marker.
    let offPoints: [CGPoint]
    let end: CGPoint?
    let band: CGRect?
    let bandLabels: [BandLabel]
    /// The end value goes on the side the line is heading when it's worse:
    /// under the dot for HRV, over it for resting heart rate.
    let endLabelBelow: Bool

    /// Room on the left so the first dot isn't clipped.
    static let inset: CGFloat = 6
    /// Room on the right for the band labels.
    static let labelLane: CGFloat = 34
    /// Room above and below the line for the end label.
    static let verticalPad: CGFloat = 22
    /// Rules closer than this push their labels apart.
    static let bandLabelGap: CGFloat = 14

    init(trend: RecoveryTrend, size: CGSize) {
        let count = max(trend.days.count, 1)
        let plotWidth = max(size.width - Self.inset - Self.labelLane, 0)
        let slot = plotWidth / CGFloat(count)
        let top = Self.verticalPad
        let height = max(size.height - top * 2, 0)
        let values = trend.days.map(\.value)
        let bandValues = trend.band.map { [$0.low, $0.high] } ?? []
        let present = values.compactMap { $0 } + bandValues
        let low = present.min() ?? 0
        let high = present.max() ?? 1
        let pad = max((high - low) * 0.1, 1)
        let domain = (low - pad)...(high + pad)

        func x(_ index: Int) -> CGFloat { Self.inset + slot * (CGFloat(index) + 0.5) }
        func y(_ value: Double) -> CGFloat {
            let fraction = (value - domain.lowerBound) / (domain.upperBound - domain.lowerBound)
            return top + CGFloat(1 - fraction) * height
        }

        runs = SparklineGeometry.runs(values).map { run in run.map { CGPoint(x: x($0.index), y: y($0.value)) } }
        offPoints = trend.days.enumerated().compactMap { index, day in
            guard day.isOff, index < trend.days.count - 1, let value = day.value else { return nil }
            return CGPoint(x: x(index), y: y(value))
        }
        end = trend.days.last?.value.map { CGPoint(x: x(trend.days.count - 1), y: y($0)) }
        if let range = trend.band {
            let highY = y(range.high), lowY = y(range.low)
            band = CGRect(x: 0, y: highY, width: Self.inset + plotWidth, height: lowY - highY)
            let tight = lowY - highY < Self.bandLabelGap
            bandLabels = [
                BandLabel(text: trend.metric.vital.format(range.high), y: highY, anchor: tight ? .bottomTrailing : .trailing),
                BandLabel(text: trend.metric.vital.format(range.low), y: lowY, anchor: tight ? .topTrailing : .trailing),
            ]
        } else {
            band = nil
            bandLabels = []
        }
        endLabelBelow = trend.metric == .hrv
    }
}

/// The chart for VoiceOver's chart rotor and Audio Graphs: the value per dated day.
struct RecoveryTrendChartDescriptor: AXChartDescriptorRepresentable {
    let trend: RecoveryTrend

    func makeChartDescriptor() -> AXChartDescriptor {
        let metric = trend.metric
        let names = trend.days.map { TodayTrend.shortDate($0.date) }
        let points = trend.days.enumerated().compactMap { index, day in
            day.value.map { value in
                AXDataPoint(
                    x: names[index], y: value,
                    label: "\(metric.vital.format(value)) \(metric.spokenUnit)\(day.isOff ? ", \(trend.offLabel.lowercased())" : "")"
                )
            }
        }
        let values = trend.days.compactMap(\.value) + (trend.band.map { [$0.low, $0.high] } ?? [])
        let low = (values.min() ?? 0).rounded(.down)
        let high = max((values.max() ?? 1).rounded(.up), low + 1)
        return AXChartDescriptor(
            title: "\(metric.title), last 30 days",
            summary: trend.accessibilitySummary,
            xAxis: AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: names),
            yAxis: AXNumericDataAxisDescriptor(
                title: "\(metric.title) in \(metric.spokenUnit)", range: low...high,
                gridlinePositions: trend.band.map { [$0.low, $0.high] } ?? []
            ) { metric.vital.format($0) },
            additionalAxes: [],
            series: [AXDataSeriesDescriptor(name: metric.title, isContinuous: !trend.hasGaps, dataPoints: points)]
        )
    }

    /// VoiceOver keeps the descriptor it built; refresh it when the chart redraws.
    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let current = makeChartDescriptor()
        descriptor.title = current.title
        descriptor.summary = current.summary
        descriptor.xAxis = current.xAxis
        descriptor.yAxis = current.yAxis
        descriptor.series = current.series
    }
}

/// Week-start dates under the chart, then "Today".
private struct RecoveryTrendAxis: View {
    let trend: RecoveryTrend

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
        .padding(.leading, RecoveryTrendGeometry.inset)
        .padding(.trailing, RecoveryTrendGeometry.labelLane)
        // Fixed slots: larger labels collide. The block's summary carries the dates.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// "Day by day": HRV and resting heart rate for the last seven days, oldest
/// first. Values outside your usual range on the worse side are tomato.
struct RecoveryWeekTable: View {
    let rows: [RecoveryWeekRow]
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var hrvWidth: CGFloat = 92
    @ScaledMetric(relativeTo: .body) private var restingWidth: CGFloat = 104

    var body: some View {
        if typeSize.isAccessibilitySize {
            table(stacked: true)
        } else {
            // Stacks when the weekday, its Today tag and both columns don't
            // fit on one line, as at the largest standard sizes on a narrow phone.
            ViewThatFits(in: .horizontal) {
                table(stacked: false)
                table(stacked: true)
            }
        }
    }

    private func table(stacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !stacked {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    header("HRV").frame(width: hrvWidth, alignment: .leading)
                    header("Resting HR").frame(width: restingWidth, alignment: .leading)
                }
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            }
            ForEach(rows) { row in
                rowView(row, stacked: stacked)
                    .overlay(alignment: .top) { PosterRule() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.accessibilityLabel)
            }
            PosterRule()
        }
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(PosterFont.text(10.5, .extraBold, relativeTo: .caption))
            .tracking(0.5)
            .foregroundStyle(Poster.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.leading, 7)
    }

    @ViewBuilder
    private func rowView(_ row: RecoveryWeekRow, stacked: Bool) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: 6) {
                day(row)
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow { Text("HRV").font(label); cell(row.hrv, unit: "ms") }
                    GridRow { Text("Resting HR").font(label); cell(row.restingHr, unit: "bpm") }
                }
            }
            .foregroundStyle(Poster.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        } else {
            HStack(spacing: 0) {
                day(row).frame(maxWidth: .infinity, alignment: .leading)
                cell(row.hrv, unit: "ms").frame(width: hrvWidth, alignment: .leading)
                cell(row.restingHr, unit: "bpm").frame(width: restingWidth, alignment: .leading)
            }
            .frame(minHeight: Space.target)
            .padding(.vertical, 2)
        }
    }

    private var label: Font { PosterFont.text(13, .bold, relativeTo: .footnote) }

    private func day(_ row: RecoveryWeekRow) -> some View {
        HStack(spacing: 6) {
            Text(row.weekday)
                .font(PosterFont.text(15, .bold, relativeTo: .body))
                .foregroundStyle(Poster.ink)
                .lineLimit(1)
            if row.isToday { PosterTag(text: "Today") }
        }
    }

    @ViewBuilder
    private func cell(_ cell: RecoveryWeekRow.Cell, unit: String) -> some View {
        if let value = cell.value {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(value.rounded()))")
                    .font(PosterFont.display(17, relativeTo: .body))
                Text(unit)
                    .font(PosterFont.text(11, .bold, relativeTo: .caption))
            }
            .lineLimit(1)
            .foregroundStyle(cell.isOff ? Poster.onTomato : Poster.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background {
                if cell.isOff {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Poster.tomato)
                    RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Poster.onTomato, lineWidth: Poster.rule)
                }
            }
        } else {
            Text("—")
                .font(PosterFont.display(17, relativeTo: .body))
                .foregroundStyle(Poster.inkMuted)
                .padding(.horizontal, 7)
        }
    }
}

/// "What usually helps": your HRV after full nights against short ones when
/// the saved days show it, else a way into the coach about recovery.
struct RecoveryHelpsCard: View {
    let habit: RecoveryHabit?
    let askCoach: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel(habit == nil ? "What helps" : "What usually helps")
            Text(habit?.title ?? "Ask what would help.")
                .font(PosterFont.display(20, relativeTo: .title3))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            Text(habit?.body ?? "The coach sees the HRV, resting heart rate and usual ranges behind this score.")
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

/// Placeholder in the shape of the recovery head while today's score loads.
struct RecoveryHeadSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(width: 190, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 220, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 160, height: 46, cornerRadius: 4)
            }
            SkeletonLines(count: 2, lineHeight: 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading recovery")
    }
}
