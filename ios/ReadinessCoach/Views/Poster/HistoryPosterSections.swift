import Accessibility
import SwiftUI

/// The History headline with the range average on a sticker beside it, or
/// under it at accessibility sizes.
struct HistoryPosterHead: View {
    let poster: HistoryPoster
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let sticker = poster.sticker
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(PosterHeadLayout())
        layout {
            PosterHeadline(lines: poster.headline.lines, highlight: poster.headline.highlight, spoken: poster.headline.spoken)
                .frame(maxWidth: .infinity, alignment: .leading)
            PosterSticker(top: sticker.top, value: sticker.value, bottom: sticker.bottom)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(poster.days)-day average readiness, \(sticker.value)")
        }
    }
}

/// The cobalt Readiness block: its label and range pills over whatever the
/// range has to show.
struct HistoryReadinessBlock<Content: View>: View {
    @Binding var rangeIndex: Int
    let ranges: [Int]
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterSplitRow {
                PosterLabel("Readiness", color: Poster.onCobalt)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                HistoryRangeToggle(selection: $rangeIndex, ranges: ranges)
            }
            content
        }
        .posterBlock()
    }
}

/// 1W / 1M / 3M on cobalt: the selected range filled cream. Each option is its
/// own 44pt button with a spoken day count and the selected trait.
struct HistoryRangeToggle: View {
    @Binding var selection: Int
    let ranges: [Int]

    static func shortLabel(days: Int) -> String {
        switch days {
        case 7: return "1W"
        case 30: return "1M"
        case 90: return "3M"
        default: return "\(days)D"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ranges.indices, id: \.self) { index in
                let isOn = index == selection
                Button { selection = index } label: {
                    Text(Self.shortLabel(days: ranges[index]))
                        .font(PosterFont.text(10.5, .extraBold, relativeTo: .caption))
                        .tracking(0.4)
                        .lineLimit(1)
                        .monospacedDigit()
                        .foregroundStyle(isOn ? Poster.onTomato : Poster.onCobalt)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(isOn ? Poster.onCobalt : Color.clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(isOn ? Poster.onTomato : Poster.onCobalt, lineWidth: Poster.rule))
                        .frame(minWidth: Space.target, minHeight: Space.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HistoryModel.rangeLabel(days: ranges[index]))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// The range's readiness line inside the Readiness block: drag to pick a day,
/// tap to open it, then how many days landed in each band.
struct HistoryChartSection: View {
    let poster: HistoryPoster
    @Binding var selectedPointID: String?
    let open: (ReadinessPoint) -> Void
    @State private var entrance: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let points = poster.points
        let selected = HistoryModel.selected(selectedPointID, in: points)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HistoryChart(
                    poster: poster,
                    selectedID: selectedPointID,
                    reveal: reduceMotion ? 1 : entrance
                )
                .opacity(reduceMotion ? entrance : 1)
                .frame(height: 150)
                .overlay {
                    GeometryReader { geo in
                        HistoryScrubSurface(
                            onSelect: { select(atX: $0, width: geo.size.width) },
                            onTap: { x in
                                if let point = select(atX: x, width: geo.size.width) { open(point) }
                            }
                        )
                    }
                }
                HistoryChartAxis(poster: poster)
            }
            .padding(.top, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Readiness by day, last \(poster.days) days")
            .accessibilityValue(selected.map { DaySummary($0).accessibilityLabel } ?? "")
            .accessibilityHint("Swipe up or down to change the day.")
            .accessibilityAdjustableAction { direction in
                guard let selected else { return }
                let step = direction == .increment ? 1 : (direction == .decrement ? -1 : 0)
                selectedPointID = HistoryModel.step(from: selected.id, by: step, in: points)
            }
            .accessibilityAction(named: "Open day summary") { if let selected { open(selected) } }
            .accessibilityChartDescriptor(HistoryChartDescriptor(poster: poster))

            if let selected { readout(selected).padding(.top, 10) }

            HistoryBandSplit(bands: poster.bands, stacked: typeSize.isAccessibilitySize)
                .padding(.top, 12)
        }
        .posterEntrance($entrance)
    }

    /// "Oct 14 · 68 · Maintain", with a way into that day's summary.
    private func readout(_ point: ReadinessPoint) -> some View {
        PosterSplitRow {
            Text("\(TodayTrend.shortDate(point.date)) · \(Int(point.readiness.rounded())) · \(point.decision.title)")
                .font(PosterFont.text(13, .extraBold, relativeTo: .footnote))
                .monospacedDigit()
                .foregroundStyle(Poster.onCobalt)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        } trailing: {
            Button("Day summary →") { open(point) }
                .buttonStyle(PosterLinkStyle(color: Poster.onCobalt))
                .accessibilityLabel("Open the summary for \(DaySummary(point).dayText)")
        }
    }

    /// Selects the saved day nearest `x` without animating, and returns it.
    @discardableResult
    private func select(atX x: CGFloat, width: CGFloat) -> ReadinessPoint? {
        guard let point = HistoryChartGeometry.nearestPoint(atX: x, poster: poster, width: width) else { return nil }
        if point.id != selectedPointID {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { selectedPointID = point.id }
        }
        return point
    }
}

/// The readiness line on cobalt: the push zone shaded above 75, dashed 75 and
/// 50 cutoffs, cream dots on push days and a tomato dot on the latest day.
struct HistoryChart: View, Animatable {
    let poster: HistoryPoster
    let selectedID: String?
    var reveal: Double = 1

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let geometry = HistoryChartGeometry(poster: poster, size: size)
            let draw = PosterMotion.lineDraw(reveal, start: PosterMotion.lineOnlyStart)
            let drawnX = size.width * draw
            let dash = StrokeStyle(lineWidth: 1.25, dash: [4, 3])
            let left = HistoryChartGeometry.inset
            let right = left + geometry.plotWidth

            context.opacity = PosterMotion.easeOut(PosterMotion.window(reveal, start: 0, length: 0.24))
            context.fill(Path(geometry.pushZone), with: .color(Poster.onCobalt.opacity(0.16)))
            for cutoff in [75.0, 50.0] {
                var line = Path()
                line.move(to: CGPoint(x: left, y: geometry.y(cutoff)))
                line.addLine(to: CGPoint(x: right, y: geometry.y(cutoff)))
                context.stroke(line, with: .color(Poster.onCobalt.opacity(0.7)), style: dash)
            }
            for label in geometry.bandLabels {
                let text = Text(label.text)
                    .font(PosterFont.text(9.5, .extraBold, relativeTo: .caption2))
                    .foregroundColor(Poster.onCobalt)
                context.draw(text, at: CGPoint(x: size.width, y: label.y), anchor: .trailing)
            }
            context.opacity = 1

            if draw > 0 {
                context.drawLayer { layer in
                    if draw < 1 {
                        layer.clip(to: Path(CGRect(x: 0, y: 0, width: drawnX, height: size.height)))
                    }
                    for run in geometry.runs {
                        if run.count == 1, let point = run.first {
                            layer.fill(Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)), with: .color(Poster.onCobalt))
                        } else {
                            var line = Path()
                            line.addLines(run)
                            layer.stroke(line, with: .color(Poster.onCobalt), style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
            }

            for point in geometry.pushDots where draw >= 1 || point.x <= drawnX {
                let dot = Path(ellipseIn: CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7))
                context.fill(dot, with: .color(Poster.onCobalt))
                context.stroke(dot, with: .color(Poster.onTomato), lineWidth: 1.5)
            }

            if let selectedID,
               let index = poster.slots.firstIndex(where: { $0.point?.id == selectedID }),
               let point = poster.slots[index].point {
                let x = geometry.x(index)
                var rule = Path()
                rule.move(to: CGPoint(x: x, y: 0))
                rule.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(rule, with: .color(Poster.onCobalt.opacity(0.6)), lineWidth: 1.5)
                let y = geometry.y(point.readiness)
                let ring = Path(ellipseIn: CGRect(x: x - 7, y: y - 7, width: 14, height: 14))
                context.stroke(ring, with: .color(Poster.onCobalt), lineWidth: 2.5)
            }

            let pop = PosterMotion.endPop(reveal, lineStart: PosterMotion.lineOnlyStart)
            if pop > 0, let end = geometry.end, let last = poster.points.last {
                let radius = 5 * pop
                let dot = Path(ellipseIn: CGRect(x: end.x - radius, y: end.y - radius, width: radius * 2, height: radius * 2))
                context.opacity = min(pop, 1)
                context.fill(dot, with: .color(Poster.tomato))
                context.stroke(dot, with: .color(Poster.onTomato), lineWidth: 1.5)
                let label = Text("\(Int(last.readiness.rounded()))")
                    .font(PosterFont.display(13, relativeTo: .caption))
                    .foregroundColor(Poster.onCobalt)
                let text = context.resolve(label)
                let textSize = text.measure(in: CGSize(width: 80, height: 40))
                // On the side away from the line coming in, kept inside the
                // chart, on a cobalt patch so a crossing line can't cut it.
                let previous = geometry.runs.last.flatMap { $0.count >= 2 ? $0[$0.count - 2] : nil }
                var below = previous.map { $0.y < end.y } ?? false
                if below, end.y + 8 + textSize.height > size.height { below = false }
                if !below, end.y - 8 - textSize.height < 0 { below = true }
                let origin = CGPoint(x: end.x + 4 - textSize.width, y: below ? end.y + 8 : end.y - 8 - textSize.height)
                let frame = CGRect(origin: origin, size: textSize)
                context.fill(Path(roundedRect: frame.insetBy(dx: -3, dy: -1), cornerRadius: 3), with: .color(Poster.cobalt))
                context.draw(text, in: frame)
            }
        }
        // Labels sit in fixed lanes; the descriptor and readout carry the values.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// Dates under the chart in the same slots as the line, the last as a weekday.
private struct HistoryChartAxis: View {
    let poster: HistoryPoster

    var body: some View {
        GeometryReader { proxy in
            let labels = HistoryChartGeometry.axisLabels(poster.slots)
            let last = poster.slots.count - 1
            ForEach(labels, id: \.index) { label in
                let isLast = label.index == last
                let x = HistoryChartGeometry.x(label.index, width: proxy.size.width, count: poster.slots.count)
                Text(label.text)
                    .font(PosterFont.text(10, .extraBold, relativeTo: .caption2))
                    .foregroundStyle(Poster.onCobalt)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: isLast ? x + 16 : nil, alignment: isLast ? .trailing : .leading)
                    .offset(x: isLast ? 0 : max(x - 8, 0))
            }
        }
        .frame(height: 14)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// How many days landed in each band, as boxes sized by their share.
struct HistoryBandSplit: View {
    let bands: [HistoryPoster.BandCount]
    let stacked: Bool

    var body: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(ProportionalRowLayout(weights: bands.map { Double($0.count) }))
        layout {
            ForEach(bands) { band in
                box(band)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bands.map { "\($0.decision.title) \($0.count) \($0.count == 1 ? "day" : "days")" }.joined(separator: ", "))
    }

    private func box(_ band: HistoryPoster.BandCount) -> some View {
        let filled = band.decision != .maintain
        let fill: Color = band.decision == .push ? Poster.onCobalt : (band.decision == .recover ? Poster.tomato : .clear)
        let text: Color = filled ? Poster.onTomato : Poster.onCobalt
        let stroke: Color = filled ? Poster.onTomato : Poster.onCobalt
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(band.decision.title.uppercased())
                .font(PosterFont.text(10.5, .extraBold, relativeTo: .caption))
                .tracking(0.4)
            Text("\(band.count)")
                .font(PosterFont.display(17, relativeTo: .body))
                .monospacedDigit()
        }
        .lineLimit(1)
        .foregroundStyle(text)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(stroke, lineWidth: Poster.rule))
    }
}

/// Lays children in a row with widths in proportion to `weights`, never
/// narrower than a child needs.
struct ProportionalRowLayout: Layout {
    let weights: [Double]
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? (ideal.map(\.width).reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0)))
        let widths = Self.widths(total: width, minimums: ideal.map(\.width), weights: weights, spacing: spacing)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let widths = Self.widths(total: bounds.width, minimums: ideal.map(\.width), weights: weights, spacing: spacing)
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    /// Shares of the width by weight; a child below its minimum gets the
    /// minimum and the rest is shared again among the others.
    static func widths(total: CGFloat, minimums: [CGFloat], weights: [Double], spacing: CGFloat) -> [CGFloat] {
        let count = minimums.count
        guard count > 0 else { return [] }
        let available = max(total - spacing * CGFloat(count - 1), 0)
        var fixed = [CGFloat?](repeating: nil, count: count)
        while true {
            let free = available - fixed.compactMap { $0 }.reduce(0, +)
            let open = (0..<count).filter { fixed[$0] == nil }
            let weightSum = open.map { max(weights.indices.contains($0) ? weights[$0] : 1, 0) }.reduce(0, +)
            var changed = false
            for index in open {
                let weight = max(weights.indices.contains(index) ? weights[index] : 1, 0)
                let share = weightSum > 0 ? free * CGFloat(weight / weightSum) : free / CGFloat(open.count)
                if share < minimums[index] {
                    fixed[index] = minimums[index]
                    changed = true
                }
            }
            if !changed {
                return (0..<count).map { index in
                    if let width = fixed[index] { return width }
                    let weight = max(weights.indices.contains(index) ? weights[index] : 1, 0)
                    return weightSum > 0 ? free * CGFloat(weight / weightSum) : free / CGFloat(open.count)
                }
            }
        }
    }
}

struct HistoryChartDescriptor: AXChartDescriptorRepresentable {
    let poster: HistoryPoster

    func makeChartDescriptor() -> AXChartDescriptor {
        let names = poster.points.map { TodayTrend.shortDate($0.date) }
        let points = poster.points.map { point in
            AXDataPoint(x: TodayTrend.shortDate(point.date), y: point.readiness, label: point.decision.title)
        }
        return AXChartDescriptor(
            title: "Readiness, last \(poster.days) days",
            summary: poster.lede,
            xAxis: AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: names),
            yAxis: AXNumericDataAxisDescriptor(title: "Readiness", range: 0...100, gridlinePositions: [50, 75]) { "\(Int($0))" },
            additionalAxes: [],
            series: [AXDataSeriesDescriptor(name: "Readiness", isContinuous: poster.points.count == poster.slots.count, dataPoints: points)]
        )
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let current = makeChartDescriptor()
        descriptor.title = current.title
        descriptor.summary = current.summary
        descriptor.xAxis = current.xAxis
        descriptor.yAxis = current.yAxis
        descriptor.series = current.series
    }
}

/// "Week by week": average readiness and sleep for each seven-day block.
/// Readiness well under the range average and sleep under 7 hours are tomato.
struct HistoryWeekTable: View {
    let rows: [HistoryPoster.WeekRow]
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var readinessWidth: CGFloat = 96
    @ScaledMetric(relativeTo: .body) private var sleepWidth: CGFloat = 92

    var body: some View {
        if typeSize.isAccessibilitySize {
            table(stacked: true)
        } else {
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
                    header("Readiness").frame(width: readinessWidth, alignment: .leading)
                    header("Sleep").frame(width: sleepWidth, alignment: .leading)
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
    private func rowView(_ row: HistoryPoster.WeekRow, stacked: Bool) -> some View {
        let readiness = row.readiness.map { "\(Int($0.rounded()))" }
        let sleep = row.sleepHours.map(DurationFormat.short)
        if stacked {
            VStack(alignment: .leading, spacing: 6) {
                label(row)
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow { Text("Readiness").font(small); cell(readiness, low: row.readinessLow) }
                    GridRow { Text("Sleep").font(small); cell(sleep, low: row.sleepLow) }
                }
            }
            .foregroundStyle(Poster.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        } else {
            HStack(spacing: 0) {
                label(row).frame(maxWidth: .infinity, alignment: .leading)
                cell(readiness, low: row.readinessLow).frame(width: readinessWidth, alignment: .leading)
                cell(sleep, low: row.sleepLow).frame(width: sleepWidth, alignment: .leading)
            }
            .frame(minHeight: Space.target)
            .padding(.vertical, 2)
        }
    }

    private var small: Font { PosterFont.text(13, .bold, relativeTo: .footnote) }

    private func label(_ row: HistoryPoster.WeekRow) -> some View {
        Text(row.label)
            .font(PosterFont.text(15, .bold, relativeTo: .body))
            .foregroundStyle(Poster.ink)
            .lineLimit(1)
    }

    @ViewBuilder
    private func cell(_ text: String?, low: Bool) -> some View {
        if let text {
            Text(text)
                .font(PosterFont.display(17, relativeTo: .body))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(low ? Poster.onTomato : Poster.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background {
                    if low {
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

/// "What moved it.": each readiness input with its value, what it compares
/// to, and a small series for the range, this week in tomato.
struct HistoryInputsSection: View {
    let poster: HistoryPoster
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What moved it.".uppercased())
                .font(PosterFont.display(40, relativeTo: .largeTitle))
                .foregroundStyle(Poster.ink)
                .lineSpacing(-4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            PosterLabel("The three inputs · \(poster.rangeName)")
                .padding(.top, 10)
                .padding(.bottom, 6)
            ForEach(poster.inputs) { input in
                row(input).overlay(alignment: .top) { PosterRule() }
            }
            PosterRule()
        }
    }

    private func row(_ input: HistoryPoster.Input) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(input.pillar.title)
                        .font(PosterFont.text(15, .extraBold, relativeTo: .body))
                    Text("\(input.pillar.weightPercent)% of readiness")
                        .font(PosterFont.text(12, .bold, relativeTo: .caption))
                        .foregroundStyle(Poster.inkSoft)
                }
                Text(input.value)
                    .font(PosterFont.display(22, relativeTo: .title3))
                    .padding(.top, 2)
                Text(input.caption)
                    .font(PosterFont.text(13, .medium, relativeTo: .footnote))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Poster.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            if input.hasSeries {
                HistorySpark(series: input.series, bars: input.bars, marksLastWeek: poster.marksThisWeek)
                    .frame(width: 104, height: 34)
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(input.accessibilityLabel)
    }
}

/// A small line or bar series in ink, the last seven days in tomato.
struct HistorySpark: View {
    let series: [Double?]
    let bars: Bool
    let marksLastWeek: Bool

    var body: some View {
        Canvas { context, size in
            let count = max(series.count, 1)
            let recentFrom = marksLastWeek ? count - HistoryPoster.weekLength : count
            let step = size.width / CGFloat(count)
            if bars {
                let top = max(series.compactMap { $0 }.max() ?? 0, 14)
                for (index, value) in series.enumerated() {
                    guard let value, value > 0 else { continue }
                    let height = max(CGFloat(value / top) * size.height, 2)
                    let width = max(step - (count > 30 ? 0.5 : 1.5), 1)
                    let bar = CGRect(x: CGFloat(index) * step, y: size.height - height, width: width, height: height)
                    context.fill(Path(bar), with: .color(index >= recentFrom ? Poster.tomatoText : Poster.ink))
                }
                return
            }
            guard let domain = SparklineGeometry.domain(series) else { return }
            let span = max(domain.upperBound - domain.lowerBound, .ulpOfOne)
            func point(_ index: Int, _ value: Double) -> CGPoint {
                CGPoint(
                    x: step * (CGFloat(index) + 0.5),
                    y: 3 + (1 - CGFloat((value - domain.lowerBound) / span)) * (size.height - 6)
                )
            }
            for run in SparklineGeometry.runs(series) {
                if run.count == 1, let only = run.first {
                    let p = point(only.index, only.value)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 1.75, y: p.y - 1.75, width: 3.5, height: 3.5)),
                                 with: .color(only.index >= recentFrom ? Poster.tomatoText : Poster.ink))
                    continue
                }
                for (a, b) in zip(run, run.dropFirst()) {
                    var segment = Path()
                    segment.move(to: point(a.index, a.value))
                    segment.addLine(to: point(b.index, b.value))
                    let recent = b.index >= recentFrom && a.index >= recentFrom - 1
                    context.stroke(segment, with: .color(recent ? Poster.tomatoText : Poster.ink),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// "Pattern": readiness after nights of 7 hours or more against after shorter
/// ones, with a way to ask the coach about it.
struct HistoryPatternCard: View {
    let pattern: HistoryPoster.Pattern?
    let askCoach: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("Pattern")
            Text(pattern?.title ?? "Not enough nights yet.")
                .font(PosterFont.display(20, relativeTo: .title3))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            Group {
                if let pattern {
                    Text(Self.body(pattern)).accessibilityLabel(pattern.spoken)
                } else {
                    Text("This compares your readiness after nights of 7 hours or more with shorter ones, once the range has at least three of each.")
                }
            }
            .font(PosterFont.text(15, .medium))
            .foregroundStyle(Poster.ink)
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            if let askCoach {
                Button("Ask the coach →", action: askCoach)
                    .buttonStyle(PosterButtonStyle())
                    .padding(.trailing, 5)
                    .padding(.top, 14)
                    .padding(.bottom, 5)
            }
        }
        .posterCard()
    }

    /// The sentence with both averages on tomato.
    static func body(_ pattern: HistoryPoster.Pattern) -> AttributedString {
        func boxed(_ value: Double) -> AttributedString {
            var number = AttributedString(" \(Int(value.rounded())) ")
            number.backgroundColor = Poster.tomato
            number.foregroundColor = Poster.onTomato
            number.font = PosterFont.text(15, .black)
            return number
        }
        var text = AttributedString("After \(pattern.longNights) nights of 7 hours or more, your readiness averaged ")
        text += boxed(pattern.longAverage)
        text += AttributedString(". After the other \(pattern.shortNights), it averaged ")
        text += boxed(pattern.shortAverage)
        text += AttributedString(".")
        return text
    }

    static let coachQuestion = "Do nights under 7 hours lower my readiness?"
}
