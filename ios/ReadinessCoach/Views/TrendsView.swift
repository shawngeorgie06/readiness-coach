import SwiftUI
import UIKit

/// History in Poster style (docs/design/poster/history.html), pushed from each
/// tab's head: how this range went, the readiness line on cobalt (drag to
/// pick a day, tap it for its summary), week by week, what moved it, and the
/// sleep pattern. Reads the store only.
struct TrendsView: View {
    @Environment(AppStore.self) private var store
    @State private var rangeIndex = 1
    @State private var selectedPointID: String?
    @State private var summary: DaySummary?
    @State private var coachRequest: CoachRequest?
    @State private var refreshAfterCoach = false
    @State private var derived = Derived<SeriesStamp, HistoryPoster?>()

    private let rangeDays = [7, 30, 90]

    private var days: Int { rangeDays[rangeIndex] }
    private var key: ResourceKey { .history(days: days) }
    private var resource: Resource<ReadinessHistoryResponse> { store.history[days] ?? Resource() }

    var body: some View {
        let poster = self.poster
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topRow
                if let poster {
                    staleNotice.padding(.top, 10)
                    HistoryPosterHead(poster: poster).padding(.top, 14)
                    Text(poster.lede)
                        .font(PosterFont.text(16, .medium))
                        .foregroundStyle(Poster.ink)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                    readinessBlock {
                        HistoryChartSection(poster: poster, selectedPointID: $selectedPointID, open: open)
                    }
                    .padding(.top, 22)
                    if !poster.weeks.isEmpty {
                        PosterLabel("Week by week")
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 30)
                            .padding(.bottom, 8)
                        HistoryWeekTable(rows: poster.weeks)
                    }
                    HistoryInputsSection(poster: poster).padding(.top, 34)
                    HistoryPatternCard(pattern: poster.pattern, askCoach: askCoach)
                        .padding(.top, 28)
                } else if resource.value == nil, let error = resource.error {
                    readinessBlock { EmptyView() }.padding(.top, 14)
                    InlineNotice(
                        title: "Couldn't load history",
                        message: error,
                        actionTitle: "Retry",
                        action: retry
                    )
                    .padding(.top, 14)
                } else if resource.value == nil {
                    SkeletonHead().padding(.top, 14)
                    readinessBlock {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Poster.onCobalt.opacity(0.14))
                            .frame(height: 150)
                            .padding(.top, 12)
                            .accessibilityElement()
                            .accessibilityLabel("Loading history")
                    }
                    .padding(.top, 22)
                } else {
                    readinessBlock { EmptyView() }.padding(.top, 14)
                    ContentUnavailableCompat(
                        title: "No trend yet",
                        message: "Sync a few days of data to see your readiness trend.",
                        systemImage: "chart.bar.fill"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(Poster.paper.ignoresSafeArea())
        .environment(\.inkTones, .poster)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selectedPointID)
        .onChange(of: rangeIndex) { _, _ in selectedPointID = nil }
        .navigationDestination(item: $summary) { DaySummaryView(summary: $0) }
        .sheet(item: $coachRequest, onDismiss: {
            if refreshAfterCoach {
                refreshAfterCoach = false
                Task { await store.refresh(.today, force: true) }
            }
        }) { request in
            CoachView(
                today: request.today, focus: request.focus, autoAsk: request.autoAsk,
                // History is already open behind the coach.
                onShowHistory: { coachRequest = nil },
                onRefreshToday: {
                    refreshAfterCoach = true
                    coachRequest = nil
                }
            )
        }
        .task(id: store.taskID(key)) { await store.refresh(key) }
        .refreshable { await store.refresh(key, force: true) }
    }

    /// This range's poster, rebuilt only when the resource changes.
    private var poster: HistoryPoster? {
        let response = resource.value
        let requestedDay = resource.day
        let requestedDays = days
        return derived.series(days: requestedDays, fetchedAt: resource.fetchedAt) { _ in
            Self.points(in: response, requestedDays: requestedDays).flatMap {
                HistoryPoster(points: $0, days: requestedDays, endingOn: requestedDay)
            }
        }
    }

    static func points(in response: ReadinessHistoryResponse?, requestedDays: Int) -> [ReadinessPoint]? {
        guard let response, response.days == requestedDays else { return nil }
        return response.data
    }

    private func retry() { Task { await store.refresh(key, force: true) } }

    private func open(_ point: ReadinessPoint) { summary = DaySummary(point) }

    /// Opens the coach on the sleep question, once today has loaded.
    private var askCoach: (() -> Void)? {
        guard let today = store.today.value else { return nil }
        return {
            coachRequest = CoachRequest(
                today: today, focus: .pillar(.sleep),
                autoAsk: HistoryPatternCard.coachQuestion, fromNumber: false
            )
        }
    }

    private var topRow: some View {
        HStack {
            PosterLabel("Last \(HistoryModel.rangeLabel(days: days))")
            Spacer(minLength: 8)
            PosterLabel("History").accessibilityAddTraits(.isHeader)
        }
        .frame(minHeight: Space.target)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func readinessBlock<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HistoryReadinessBlock(rangeIndex: $rangeIndex, ranges: rangeDays, content: content)
    }

    @ViewBuilder
    private var staleNotice: some View {
        if resource.value != nil, resource.error != nil {
            InlineNotice(
                title: "Couldn't refresh",
                message: HistoryModel.staleMessage(fetchedAt: resource.fetchedAt),
                actionTitle: "Retry",
                action: retry
            )
        }
    }
}

/// A History chart's touch surface: a tap, a touch and hold, or a sideways
/// drag picks a day at an overlay x, and a tap can also open it; a vertical
/// drag belongs to the page. UIKit recognizers, because a SwiftUI gesture on
/// scroll content keeps the touch from the enclosing scroll view.
struct HistoryScrubSurface: UIViewRepresentable {
    let onSelect: (CGFloat) -> Void
    /// What a tap does instead of selecting, when set.
    var onTap: ((CGFloat) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect, onTap: onTap) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        context.coordinator.install(on: view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.onTap = onTap
    }

    enum Response { case select, tap }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSelect: (CGFloat) -> Void
        var onTap: ((CGFloat) -> Void)?
        let tap = UITapGestureRecognizer()
        let hold = UILongPressGestureRecognizer()
        let pan = UIPanGestureRecognizer()

        init(onSelect: @escaping (CGFloat) -> Void, onTap: ((CGFloat) -> Void)?) {
            self.onSelect = onSelect
            self.onTap = onTap
            super.init()
            hold.minimumPressDuration = 0.25
            for recognizer in [tap, hold, pan] as [UIGestureRecognizer] {
                recognizer.addTarget(self, action: #selector(handle(_:)))
                recognizer.delegate = self
            }
        }

        func install(on view: UIView) {
            for recognizer in [tap, hold, pan] as [UIGestureRecognizer] { view.addGestureRecognizer(recognizer) }
        }

        /// A tap lands once it ends; a hold marks its day once, and moving
        /// afterwards is the pan's or the page's; a pan follows the finger.
        func response(to recognizer: UIGestureRecognizer) -> Response? {
            switch (recognizer, recognizer.state) {
            case (tap, .ended): .tap
            case (hold, .began), (pan, .began), (pan, .changed): .select
            default: nil
            }
        }

        @objc func handle(_ recognizer: UIGestureRecognizer) {
            let x = recognizer.location(in: recognizer.view).x
            switch response(to: recognizer) {
            case .tap: (onTap ?? onSelect)(x)
            case .select: onSelect(x)
            case nil: break
            }
        }

        /// The pan starts only for a mostly sideways movement.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard recognizer === pan else { return true }
            let translation = pan.translation(in: pan.view)
            return Self.isSideways(translation == .zero ? pan.velocity(in: pan.view) : translation)
        }

        static func isSideways(_ movement: CGPoint) -> Bool {
            abs(movement.x) > abs(movement.y)
        }

        /// The hold never takes the touch away from the page or the pan.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (recognizer === hold || other === hold) && recognizer !== tap && other !== tap
        }

        /// A tap waits for the hold to fail, so releasing a hold never opens
        /// the day it marked. A short press fails the hold as it lifts.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
            recognizer === tap && other === hold
        }

        /// The page's scroll waits for the pan to decline, so a vertical drag
        /// still scrolls and a sideways one scrubs without moving the page.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            recognizer === pan && other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

/// Pure History logic, kept out of the view so it can be tested. Every number
/// comes from the history response; nothing is fetched or invented here.
enum HistoryModel {
    /// The selected point, or the latest when nothing (or a day outside this
    /// range) is selected.
    static func selected(_ id: String?, in points: [ReadinessPoint]) -> ReadinessPoint? {
        if let id, let hit = points.first(where: { $0.id == id }) { return hit }
        return points.last
    }

    /// Moves the selection one day, clamped to the range.
    static func step(from id: String, by offset: Int, in points: [ReadinessPoint]) -> String? {
        guard let index = points.firstIndex(where: { $0.id == id }) else { return points.last?.id }
        return points[min(max(index + offset, 0), points.count - 1)].id
    }

    /// Spoken name of a range option: "7 days".
    static func rangeLabel(days: Int) -> String { "\(days) days" }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    static func staleMessage(fetchedAt: Date?, now: Date = Date()) -> String {
        guard let fetchedAt else { return "Showing saved data." }
        return "Showing data from \(relative.localizedString(for: fetchedAt, relativeTo: now))."
    }
}
