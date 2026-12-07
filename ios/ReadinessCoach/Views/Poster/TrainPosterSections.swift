import SwiftUI

// MARK: - Head

/// The headline and today's readiness sticker. When the plan changes, the old
/// headline lifts out, the new one rises in and sweeps its box on, and the
/// sticker wobbles.
struct TrainPosterHead: View {
    let headline: TrainPosterModel.Headline
    let stateKey: String
    let score: Double?
    let openCoach: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Kept here: the sticker becomes a button when the score arrives.
    @State private var stickerEntrance: Double = 0
    @State private var wobbles = 0

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(PosterHeadLayout())
        layout {
            ZStack(alignment: .topLeading) {
                PosterHeadline(lines: headline.lines, highlight: headline.highlight, spoken: headline.spoken)
                    .id(stateKey)
                    .transition(.asymmetric(
                        insertion: .identity,
                        removal: reduceMotion
                            ? .opacity.animation(PosterMotion.fade)
                            : .opacity.combined(with: .offset(y: -6)).animation(.easeOut(duration: 0.12))
                    ))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let openCoach {
                Button(action: openCoach) { sticker }
                    .buttonStyle(.plain)
                    .accessibilityLabel(stickerLabel)
                    .accessibilityHint("Asks the coach about your training")
            } else {
                sticker
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(stickerLabel)
            }
        }
        .onChange(of: stateKey) { if !reduceMotion { wobbles += 1 } }
    }

    private var sticker: some View {
        PosterSticker(
            top: "Ready",
            value: score.map { "\(Int($0.rounded()))" } ?? "–",
            bottom: "of 100",
            entrance: $stickerEntrance
        )
        // A wobble around its resting tilt: −3°, 5°, back to 4°.
        .keyframeAnimator(initialValue: Wobble(), trigger: wobbles) { content, wobble in
            content.scaleEffect(wobble.scale).rotationEffect(.degrees(wobble.degrees))
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                CubicKeyframe(1.08, duration: 0.14)
                CubicKeyframe(0.98, duration: 0.14)
                CubicKeyframe(1, duration: 0.14)
            }
            KeyframeTrack(\.degrees) {
                CubicKeyframe(-7, duration: 0.14)
                CubicKeyframe(1, duration: 0.14)
                CubicKeyframe(0, duration: 0.14)
            }
        }
    }

    private var stickerLabel: String {
        score.map { "Readiness \(Int($0.rounded())) of 100 today" } ?? "Today's readiness isn't in yet"
    }

    private struct Wobble {
        var scale = 1.0
        var degrees = 0.0
    }
}

/// Placeholder in the shape of the head and card while plans load.
struct TrainHeadSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(width: 190, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 220, height: 46, cornerRadius: 4)
                SkeletonBlock(width: 160, height: 46, cornerRadius: 4)
            }
            SkeletonLines(count: 2, lineHeight: 14)
            SkeletonBlock(height: 200, cornerRadius: Poster.radius)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading training")
    }
}

// MARK: - Chart

/// Four weeks of minutes by effort with readiness over them, and the next six
/// days with what's planned. The session the card is about moves on this chart.
struct TrainChartBlock: View {
    let chart: TrainChart
    /// "SAT → SUN" while a session sits moved.
    let chip: String?
    /// 0 with the session on today, 1 with it on its new day.
    let move: Double
    /// Holds the entrance until the workouts are in.
    let isLoading: Bool
    /// Changes when the plan state does; Reduced Motion crossfades on it.
    let stateKey: String
    @State private var entrance: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                PosterLabel("Four weeks", color: Poster.onCobalt)
                Spacer(minLength: 8)
                if let chip {
                    PosterTag(text: chip, alarm: true)
                        .accessibilityLabel(chip.replacingOccurrences(of: "→", with: "moved to"))
                        .transition(.asymmetric(
                            insertion: reduceMotion
                                ? .opacity.animation(PosterMotion.fade)
                                : .scale(scale: 0.85).combined(with: .opacity).animation(PosterMotion.snap(0.3).delay(0.3)),
                            removal: .opacity.animation(.easeOut(duration: 0.11))
                        ))
                }
            }
            .frame(minHeight: 22)
            legend.padding(.top, 6)
            VStack(alignment: .leading, spacing: 6) {
                TrainChartCanvas(chart: chart, entrance: entrance, move: move, fades: reduceMotion)
                    .id(reduceMotion ? stateKey : "chart")
                    .transition(.opacity.animation(PosterMotion.fade))
                    .frame(height: 150)
                axis
            }
            .padding(.top, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chart.accessibilitySummary)
        }
        .posterEntrance($entrance, when: !isLoading)
        .posterBlock()
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { legendItems }
            VStack(alignment: .leading, spacing: 4) { legendItems }
        }
        .font(PosterFont.text(11, .bold, relativeTo: .caption))
        .foregroundStyle(Poster.onCobalt)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var legendItems: some View {
        legendItem("Easy") { swatch(Poster.onCobalt) }
        legendItem("Hard") { swatch(Poster.tomato) }
        if chart.hasUnzoned {
            legendItem("No HR") { swatch(Poster.onCobalt.opacity(0.5)) }
        }
        legendItem("Planned") {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(Poster.onCobalt.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                .frame(width: 8, height: 10)
        }
        if chart.hasReadiness {
            legendItem("Readiness") { Capsule().fill(Poster.onCobalt).frame(width: 14, height: 2.5) }
        }
    }

    private func swatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Poster.onTomato, lineWidth: 1.5))
            .frame(width: 8, height: 10)
    }

    private func legendItem<Swatch: View>(_ text: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 5) {
            swatch()
            Text(text).lineLimit(1)
        }
    }

    /// A label under the first day of each week; the last week starts today.
    private var axis: some View {
        HStack(spacing: 0) {
            ForEach(Array(chart.weekLabels.enumerated()), id: \.offset) { index, label in
                Text(index == chart.weekLabels.count - 1 ? "Today" : label)
                    .font(PosterFont.text(10, .bold, relativeTo: .caption2))
                    .foregroundStyle(Poster.onCobalt)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, TrainChartGeometry.inset)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}

/// Where the chart's marks go for a size; separate from drawing so it can be tested.
struct TrainChartGeometry {
    static let inset: CGFloat = 6

    let size: CGSize
    let slot: CGFloat
    let barWidth: CGFloat
    let base: CGFloat
    let perMinute: CGFloat
    private let readinessLow: Double
    private let readinessHigh: Double

    init(chart: TrainChart, size: CGSize) {
        self.size = size
        slot = max(size.width - Self.inset * 2, 0) / CGFloat(TrainChart.count)
        barWidth = min(7, slot * 0.62)
        base = size.height - 1
        // Bars keep to the bottom 58% so the readiness lane above stays clear.
        perMinute = size.height * 0.58 / CGFloat(chart.scaleMinutes)
        let scores = chart.days.compactMap(\.readiness)
        readinessLow = min(50, scores.min() ?? 50)
        readinessHigh = max(85, scores.max() ?? 85)
    }

    func x(_ index: Int) -> CGFloat { Self.inset + slot * (CGFloat(index) + 0.5) }

    func height(_ minutes: Double) -> CGFloat { CGFloat(minutes) * perMinute }

    /// Readiness sits in the top 30%.
    func readinessY(_ value: Double) -> CGFloat {
        let top: CGFloat = 6
        let bottom = size.height * 0.30
        let span = readinessHigh - readinessLow
        let fraction = span > 0 ? (value - readinessLow) / span : 0.5
        return bottom - CGFloat(min(max(fraction, 0), 1)) * (bottom - top)
    }

    func bar(at index: Int, bottom: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: x(index) - barWidth / 2, y: bottom - height, width: barWidth, height: height)
    }
}

/// The chart's marks at a point in the entrance and the move.
struct TrainChartCanvas: View, Animatable {
    let chart: TrainChart
    var entrance: Double
    var move: Double
    /// Reduced Motion: drawn finished, fading in.
    var fades = false

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(entrance, move) }
        set { (entrance, move) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Canvas { context, size in
            let g = TrainChartGeometry(chart: chart, size: size)
            let shown = fades ? 1 : entrance
            let frame = TrainMotion.frame(move)
            context.opacity = fades ? entrance : 1

            // The line between what happened and what's planned.
            let divider = TrainChartGeometry.inset + g.slot * CGFloat(chart.todayIndex + 1)
            var line = Path()
            line.move(to: CGPoint(x: divider, y: size.height * 0.34))
            line.addLine(to: CGPoint(x: divider, y: g.base))
            context.stroke(line, with: .color(Poster.onCobalt.opacity(0.35 * PosterMotion.window(shown, start: 0, length: 0.2))),
                           style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

            // Recorded minutes stack up from the base: no HR, easy, hard.
            var tops = [CGFloat](repeating: g.base, count: chart.days.count)
            for (index, day) in chart.days.enumerated() {
                let rise = CGFloat(PosterMotion.barRise(shown, index: index, count: chart.days.count))
                guard rise > 0 else { continue }
                for (minutes, color) in [(day.unzoned, Poster.onCobalt.opacity(0.5)), (day.easy, Poster.onCobalt), (day.hard, Poster.tomato)] {
                    let height = g.height(minutes) * rise
                    guard height > 0.5 else { continue }
                    let rect = g.bar(at: index, bottom: tops[index], height: height)
                    fillBar(&context, rect, color)
                    tops[index] -= height
                }
                if day.planned > 0 {
                    let height = g.height(day.planned) * rise
                    let rect = g.bar(at: index, bottom: tops[index], height: height)
                    plannedBar(&context, rect, color: Poster.onCobalt.opacity(0.55))
                    tops[index] -= height
                }
            }

            guard let focus = chart.focus else {
                drawReadiness(&context, g, shown)
                return
            }
            let full = g.height(focus.minutes)
            let color = focus.hard ? Poster.tomato : Poster.onCobalt
            if let from = focus.from {
                let rise = CGFloat(PosterMotion.barRise(shown, index: from, count: chart.days.count))
                let height = full * rise * CGFloat(1 - frame.shrink)
                if height > 0.5 {
                    focusBar(&context, g.bar(at: from, bottom: tops[from], height: height), color)
                }
            }
            if let to = focus.to {
                let rise = CGFloat(PosterMotion.barRise(shown, index: to, count: chart.days.count))
                if focus.ghost, frame.ghost > 0 {
                    let rect = g.bar(at: to, bottom: tops[to], height: full * rise)
                    var ghost = context
                    ghost.opacity *= frame.ghost
                    plannedBar(&ghost, rect, color: Poster.tomato)
                }
                let height = full * rise * CGFloat(frame.land)
                if height > 0.5 {
                    focusBar(&context, g.bar(at: to, bottom: tops[to], height: height), color)
                }
                if let from = focus.from, frame.arrow > 0 {
                    drawArrow(&context, from: CGPoint(x: g.x(from), y: tops[from] - full - 8),
                              to: CGPoint(x: g.x(to), y: tops[to] - full - 8), progress: frame)
                }
            }
            drawReadiness(&context, g, shown)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }

    private func fillBar(_ context: inout GraphicsContext, _ rect: CGRect, _ color: Color) {
        let shape = Path(roundedRect: rect, cornerRadius: min(2, rect.height / 2))
        context.fill(shape, with: .color(color))
        context.stroke(shape, with: .color(Poster.onTomato), lineWidth: 1.5)
    }

    private func focusBar(_ context: inout GraphicsContext, _ rect: CGRect, _ color: Color) {
        let shape = Path(roundedRect: rect, cornerRadius: min(2, rect.height / 2))
        context.fill(shape, with: .color(color))
        context.stroke(shape, with: .color(Poster.onTomato), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
    }

    private func plannedBar(_ context: inout GraphicsContext, _ rect: CGRect, color: Color) {
        let shape = Path(roundedRect: rect, cornerRadius: min(2, rect.height / 2))
        context.fill(shape, with: .color(color.opacity(0.18)))
        context.stroke(shape, with: .color(color), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
    }

    /// An arc over the bars from today to the new day, drawing on; the head
    /// appears as it arrives.
    private func drawArrow(_ context: inout GraphicsContext, from: CGPoint, to: CGPoint, progress: TrainMotion.Frame) {
        let control = CGPoint(x: (from.x + to.x) / 2, y: max(min(from.y, to.y) - 24, 4))
        var arc = Path()
        arc.move(to: from)
        arc.addQuadCurve(to: to, control: control)
        context.stroke(arc.trimmedPath(from: 0, to: progress.arrow), with: .color(Poster.onCobalt),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round))
        guard progress.arrowHead > 0 else { return }
        let angle = atan2(to.y - control.y, to.x - control.x)
        let length: CGFloat = 6
        var head = Path()
        head.move(to: to)
        head.addLine(to: CGPoint(x: to.x - length * cos(angle - .pi / 6), y: to.y - length * sin(angle - .pi / 6)))
        head.move(to: to)
        head.addLine(to: CGPoint(x: to.x - length * cos(angle + .pi / 6), y: to.y - length * sin(angle + .pi / 6)))
        var layer = context
        layer.opacity *= progress.arrowHead
        layer.stroke(head, with: .color(Poster.onCobalt), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }

    /// Readiness up to today draws on after the bars; today's dot pops on its end.
    private func drawReadiness(_ context: inout GraphicsContext, _ g: TrainChartGeometry, _ shown: Double) {
        let past = chart.days.prefix(chart.todayIndex + 1).map(\.readiness)
        let runs = SparklineGeometry.runs(past)
        guard !runs.isEmpty else { return }
        let hasBars = chart.hasWorkouts || chart.focus != nil
        let start = hasBars ? PosterMotion.barsDone : PosterMotion.lineOnlyStart
        let draw = PosterMotion.lineDraw(shown, start: start)
        if draw > 0 {
            context.drawLayer { layer in
                if draw < 1 {
                    let right = TrainChartGeometry.inset + g.slot * CGFloat(chart.todayIndex + 1)
                    layer.clip(to: Path(CGRect(x: 0, y: 0, width: right * draw + 1, height: g.size.height)))
                }
                for run in runs {
                    let points = run.map { CGPoint(x: g.x($0.index), y: g.readinessY($0.value)) }
                    if points.count == 1, let point = points.first {
                        layer.fill(Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)), with: .color(Poster.onCobalt))
                    } else {
                        var path = Path()
                        path.addLines(points)
                        layer.stroke(path, with: .color(Poster.onCobalt), style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }
        let pop = PosterMotion.endPop(shown, lineStart: start)
        if pop > 0, let value = chart.days[chart.todayIndex].readiness {
            let center = CGPoint(x: g.x(chart.todayIndex), y: g.readinessY(value))
            let radius = 4.5 * pop
            let dot = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(Poster.tomato))
            context.stroke(dot, with: .color(Poster.onTomato), lineWidth: 1.5)
        }
    }
}

// MARK: - Card

/// Today's session and what to do about it.
struct TrainPlanCard: View {
    let state: TrainPlanState
    let today: TodayDTO?
    /// A change to the session is on its way; its buttons wait.
    let busy: Bool
    let onMove: () -> Void
    let onKeep: () -> Void
    let onUndo: () -> Void
    let onRemove: () -> Void
    let onPlan: () -> Void
    /// Nil until today's score is in: the coach needs it.
    let onCoach: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel(TrainPosterModel.cardLabel(state))
            Text(state.plan.map(TrainPosterModel.title) ?? "Nothing planned today.")
                .font(PosterFont.display(20, relativeTo: .title3))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            if let detail = TrainPosterModel.cardDetail(state, today: today) {
                Text(detail)
                    .font(PosterFont.text(15, .medium))
                    .foregroundStyle(Poster.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            if state.kind == .kept {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(TrainPosterModel.keptRules.enumerated()), id: \.offset) { index, rule in
                        TrainRuleRow(number: index + 1, text: rule, delay: 0.06 + Double(index) * 0.06)
                    }
                }
                .padding(.top, 8)
            }
            actions
        }
        .posterCard()
    }

    @ViewBuilder private var actions: some View {
        switch state {
        case let .suggest(_, to):
            primary("Move to \(TrainDays.shortWeekday(to)) →", action: onMove)
                .accessibilityLabel("Move to \(TrainDays.weekday(to))")
            link("Keep it today", action: onKeep)
        case .moved:
            coach
            link("Undo", action: onUndo).accessibilityLabel("Undo the move")
        case let .kept(_, to):
            coach
            link("Move to \(TrainDays.shortWeekday(to)) instead", action: onMove)
                .accessibilityLabel("Move to \(TrainDays.weekday(to)) instead")
        case .planned:
            coach
            link("Remove", action: onRemove).accessibilityLabel("Remove this session")
        case .none:
            primary("Plan a session →", action: onPlan)
        }
    }

    @ViewBuilder private var coach: some View {
        if let onCoach {
            primary("Ask the coach →", action: onCoach)
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PosterButtonStyle())
            .disabled(busy)
            .padding(.trailing, 5)
            .padding(.top, 14)
            .padding(.bottom, 5)
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PosterLinkStyle())
            .disabled(busy)
            .padding(.top, 4)
            .padding(.bottom, -8)
    }
}

/// A numbered line under a kept session, fading in after the one above.
private struct TrainRuleRow: View {
    let number: Int
    let text: String
    let delay: Double
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterRule(weight: 1.5)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)")
                    .font(PosterFont.display(15, relativeTo: .headline))
                    .foregroundStyle(Poster.tomato)
                    .accessibilityHidden(true)
                Text(text)
                    .font(PosterFont.text(15, .bold))
                    .foregroundStyle(Poster.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
        }
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.2).delay(delay)) { shown = true }
        }
    }
}

/// When saving or loading plans failed.
struct TrainPlanNotice: View {
    let retry: () -> Void
    /// Nil when plans never loaded: there is nothing to fall back on, so the
    /// notice stays until a retry works.
    let dismiss: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                PosterTag(text: "Not synced", alarm: true)
                Text("Your plans didn't sync.")
                    .font(PosterFont.text(14, .bold))
                    .foregroundStyle(Poster.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 18) {
                Button("Retry", action: retry)
                    .buttonStyle(PosterLinkStyle())
                    .accessibilityLabel("Retry loading your plans")
                if let dismiss {
                    Button("Dismiss", action: dismiss)
                        .buttonStyle(PosterLinkStyle(color: Poster.inkSoft))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Below the card

/// Sessions today besides the one on the card. A hard one on a day that
/// isn't Push gets its own Move and Keep, so none is left without a call.
struct TrainOtherToday: View {
    let plans: [PlannedSessionDTO]
    let decision: Decision?
    let busy: Set<String>
    let moveTarget: (PlannedSessionDTO) -> String
    let onMove: (PlannedSessionDTO, String) -> Void
    let onKeep: (PlannedSessionDTO) -> Void
    let onRemove: (PlannedSessionDTO) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel("Also today").accessibilityAddTraits(.isHeader)
            ForEach(plans) { plan in
                PosterRule()
                row(plan)
            }
            PosterRule()
        }
    }

    private func row(_ plan: PlannedSessionDTO) -> some View {
        let call = TrainPlanState.needsCall(plan, decision: decision)
        let movable = TrainPlanState.canReschedule(plan, decision: decision)
        let target = moveTarget(plan)
        let waiting = busy.contains(plan.id)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.title)
                        .font(PosterFont.text(15, .bold))
                        .foregroundStyle(Poster.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(plan.kept ? "\(plan.minutes) min · kept" : "\(plan.minutes) min")
                        .font(PosterFont.text(13, .medium))
                        .foregroundStyle(Poster.inkSoft)
                }
                Spacer(minLength: 8)
                PosterTag(text: plan.effort.title, alarm: plan.effort == .hard)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Today: \(plan.title), \(plan.minutes) minutes, \(plan.effort.rawValue)" + (plan.kept ? ", kept" : ""))
            .accessibilityAction(named: "Remove") { onRemove(plan) }
            if call {
                HStack(spacing: 18) {
                    Button("Move to \(TrainDays.shortWeekday(target)) →") { onMove(plan, target) }
                        .buttonStyle(PosterLinkStyle())
                        .accessibilityLabel("Move \(plan.title) to \(TrainDays.weekday(target))")
                    Button("Keep it today") { onKeep(plan) }
                        .buttonStyle(PosterLinkStyle(color: Poster.inkSoft))
                        .accessibilityLabel("Keep \(plan.title) today")
                }
                .disabled(waiting)
            } else if movable {
                Button("Move to \(TrainDays.shortWeekday(target)) instead") { onMove(plan, target) }
                    .buttonStyle(PosterLinkStyle(color: Poster.inkSoft))
                    .accessibilityLabel("Move \(plan.title) to \(TrainDays.weekday(target)) instead")
                    .disabled(waiting)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: Space.target)
        .opacity(waiting ? 0.5 : 1)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { onRemove(plan) }
        }
    }
}

/// Sessions planned for the next six days.
struct TrainComingUp: View {
    let plans: [PlannedSessionDTO]
    let today: String
    let busy: Set<String>
    let onMoveBack: (PlannedSessionDTO) -> Void
    let onRemove: (PlannedSessionDTO) -> Void
    let onPlan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterSplitRow {
                PosterLabel("Coming up").accessibilityAddTraits(.isHeader)
            } trailing: {
                Button("Plan a session →", action: onPlan).buttonStyle(PosterLinkStyle())
            }
            if plans.isEmpty {
                Text("Nothing planned for the next six days.")
                    .font(PosterFont.text(15, .medium))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
            ForEach(plans) { plan in
                PosterRule()
                row(plan)
            }
            if !plans.isEmpty { PosterRule() }
        }
    }

    private func row(_ plan: PlannedSessionDTO) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(TrainDays.shortWeekday(plan.date).uppercased())
                .font(PosterFont.display(15, relativeTo: .headline))
                .foregroundStyle(Poster.ink)
                .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.title)
                    .font(PosterFont.text(15, .bold))
                    .foregroundStyle(Poster.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle(plan))
                    .font(PosterFont.text(13, .medium))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            PosterTag(text: plan.effort.title, alarm: plan.effort == .hard)
        }
        .padding(.vertical, 10)
        .frame(minHeight: Space.target)
        .opacity(busy.contains(plan.id) ? 0.5 : 1)
        .contentShape(Rectangle())
        .contextMenu {
            if let back = backDay(plan) {
                Button("Move back to \(back)", systemImage: "arrow.uturn.backward") { onMoveBack(plan) }
            }
            Button("Remove", systemImage: "trash", role: .destructive) { onRemove(plan) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TrainDays.weekday(plan.date)): \(plan.title), \(plan.minutes) minutes, \(plan.effort.rawValue)"
            + (plan.movedFrom.map { ", moved from \(TrainDays.weekday($0))" } ?? ""))
        .accessibilityActions {
            if let back = backDay(plan) {
                Button("Move back to \(back)") { onMoveBack(plan) }
            }
            Button("Remove") { onRemove(plan) }
        }
    }

    /// A moved session can go back to its first day while that day hasn't passed.
    private func backDay(_ plan: PlannedSessionDTO) -> String? {
        guard let from = plan.movedFrom, from >= today else { return nil }
        return from == today ? "today" : TrainDays.weekday(from)
    }

    private func subtitle(_ plan: PlannedSessionDTO) -> String {
        var parts = ["\(plan.minutes) min"]
        if let from = plan.movedFrom { parts.append("moved from \(TrainDays.shortWeekday(from))") }
        return parts.joined(separator: " · ")
    }
}

/// Sessions, time and the hardest day in the last seven days.
struct TrainWeekStats: View {
    let series: TrainSeries

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PosterLabel("Last 7 days").accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 0) {
                stat("Sessions", "\(series.week.count)")
                stat("Time", TrainPosterModel.duration(series.weekMinutes))
                stat("Hardest", hardest)
            }
        }
    }

    private var hardest: String {
        guard let workout = series.weekHardest, let start = PillarTime.parse(workout.startAt) else { return "–" }
        return start.formatted(.dateTime.weekday(.abbreviated))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(PosterFont.display(24, relativeTo: .title2))
                .foregroundStyle(Poster.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label.uppercased())
                .font(PosterFont.label)
                .tracking(0.6)
                .foregroundStyle(Poster.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Recorded workouts by day; each opens its details.
struct TrainWorkoutList: View {
    let groups: [WorkoutDayGroup]
    let open: (WorkoutDTO) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 0) {
                    PosterLabel(group.title)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 6)
                    ForEach(group.workouts) { workout in
                        PosterRule()
                        row(workout)
                    }
                    PosterRule()
                }
            }
        }
    }

    private func row(_ workout: WorkoutDTO) -> some View {
        Button { open(workout) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(WorkoutSport.title(forKey: workout.sport))
                        .font(PosterFont.text(15, .bold))
                        .foregroundStyle(Poster.ink)
                        .multilineTextAlignment(.leading)
                    Text(TrainView.rowSubtitle(workout))
                        .font(PosterFont.text(13, .medium))
                        .foregroundStyle(Poster.inkSoft)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(pillarNumber(workout.strain))
                        .font(PosterFont.display(20, relativeTo: .title3))
                        .foregroundStyle(Poster.ink)
                    Text("STRAIN")
                        .font(PosterFont.label)
                        .foregroundStyle(Poster.inkSoft)
                }
                Image(systemName: "chevron.right")
                    .font(PosterFont.ui(.footnote, .extraBold))
                    .foregroundStyle(Poster.ink)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrainView.rowAccessibility(workout))
        .accessibilityHint("Opens workout details")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Plan form

/// Adds a session on one of the next seven days.
struct TrainPlanForm: View {
    let today: String
    let save: (NewPlan) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var day: String
    @State private var title = ""
    @State private var minutes = 45
    @State private var effort: PlanEffort = .easy
    @State private var saving = false
    @State private var failed = false

    static let maxTitle = 60

    init(today: String, save: @escaping (NewPlan) async -> Bool) {
        self.today = today
        self.save = save
        _day = State(initialValue: today)
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { !trimmed.isEmpty && trimmed.count <= Self.maxTitle }
    private var days: [String] { (0...TrainPlanState.horizon).map { TrainDays.add($0, to: today) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, like Intervals", text: $title)
                        .font(PosterFont.text(16, .bold))
                        .submitLabel(.done)
                        .onChange(of: title) { _, value in
                            if value.count > Self.maxTitle { title = String(value.prefix(Self.maxTitle)) }
                        }
                    Picker("Day", selection: $day) {
                        ForEach(days, id: \.self) { Text(label(for: $0)).tag($0) }
                    }
                    Stepper(value: $minutes, in: 5...600, step: 5) {
                        Text("\(minutes) min").font(PosterFont.text(16, .bold))
                    }
                    .accessibilityValue("\(minutes) minutes")
                    Picker("Effort", selection: $effort) {
                        ForEach(PlanEffort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Hard means intervals, tempo or a race effort. Train checks hard sessions against your readiness.")
                        .font(PosterFont.text(13, .medium))
                        .foregroundStyle(Poster.inkSoft)
                }
                .listRowBackground(Poster.paper)
                if failed {
                    Section {
                        HStack(spacing: 8) {
                            PosterTag(text: "Not saved", alarm: true)
                            Text("Check your connection and try again.")
                                .font(PosterFont.text(14, .bold))
                                .foregroundStyle(Poster.ink)
                        }
                    }
                    .listRowBackground(Poster.paper)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Poster.paper.ignoresSafeArea())
            .navigationTitle("Plan a session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button(saving ? "Saving…" : "Save →") { submit() }
                    .buttonStyle(PosterButtonStyle())
                    .disabled(!valid || saving)
                    .padding(.horizontal, Space.margin)
                    .padding(.trailing, 5)
                    .padding(.bottom, 12)
                    .background(Poster.paper)
            }
        }
        .tint(Poster.ink)
    }

    private func label(for day: String) -> String {
        switch TrainDays.distance(from: today, to: day) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "\(TrainDays.weekday(day)), \(TrainDays.shortDate(day))"
        }
    }

    private func submit() {
        guard valid, !saving else { return }
        saving = true
        failed = false
        let plan = NewPlan(date: day, title: trimmed, minutes: minutes, effort: effort)
        Task {
            let saved = await save(plan)
            saving = false
            if saved { dismiss() } else { failed = true }
        }
    }
}
