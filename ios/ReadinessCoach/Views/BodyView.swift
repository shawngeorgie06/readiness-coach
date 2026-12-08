import SwiftUI

/// Recovery in Poster style (docs/design/poster/recovery.html): the recovery
/// headline and sticker, the last 30 days of HRV or resting heart rate against
/// your usual range, today against normal, the run of days off your usual,
/// the last seven days, and a way into the coach.
struct BodyView: View {
    @EnvironmentObject private var tabs: TabRouter
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var metric = RecoveryMetric.hrv
    @State private var refreshCount = 0
    @State private var coachRequest: CoachRequest?
    @State private var showHistoryAfterCoach = false
    @State private var refreshAfterCoach = false
    @State private var showHistory = false
    @Namespace private var coachZoom

    private var resource: Resource<BodyResponse> { store.body }

    /// The last 30 days' sleep, HRV and strain, behind the lede's likely
    /// cause and "What usually helps". Empty until History loads.
    private static let historyKey = ResourceKey.history(days: 30)
    private var history: [ReadinessPoint] {
        TrendsView.points(in: store.history[30]?.value, requestedDays: 30) ?? []
    }

    /// True once real content (or an empty/error state) replaces the skeleton.
    private var perfContentReady: Bool { resource.value != nil || resource.error != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topRow
                    content.padding(.top, 14)
                }
                .padding(.horizontal, Space.margin)
                .padding(.bottom, 24)
            }
            .refreshable { await refreshAll() }
            .scrollContentBackground(.hidden)
            .background(Poster.paper.ignoresSafeArea())
            .environment(\.inkTones, .poster)
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.success, trigger: refreshCount)
            .navigationDestination(isPresented: $showHistory) { TrendsView() }
            .sheet(item: $coachRequest, onDismiss: {
                // Presenting while a sheet is still dismissing silently fails,
                // so history waits for the dismissal to finish.
                if showHistoryAfterCoach {
                    showHistoryAfterCoach = false
                    showHistory = true
                }
                if refreshAfterCoach {
                    refreshAfterCoach = false
                    Task { await refreshAll() }
                }
            }) { request in
                CoachView(
                    today: request.today, focus: request.focus, autoAsk: request.autoAsk,
                    onShowHistory: {
                        showHistoryAfterCoach = true
                        coachRequest = nil
                    },
                    onRefreshToday: {
                        refreshAfterCoach = true
                        coachRequest = nil
                    }
                )
                .modifier(CoachZoomDestination(
                    id: request.focus, namespace: coachZoom,
                    enabled: request.fromNumber && !reduceMotion
                ))
            }
            .task(id: store.taskID(.body)) { await store.refresh(.body) }
            .task(id: store.taskID(Self.historyKey)) { await store.refresh(Self.historyKey) }
            .onAppear { if perfContentReady { PerfSignpost.endTabSwitchIfNeeded(tab: "recovery") } }
            .onChange(of: perfContentReady) { _, ready in
                if ready { PerfSignpost.endTabSwitchIfNeeded(tab: "recovery") }
            }
        }
    }

    private func refresh() async {
        if await store.refresh(.body, force: true) { refreshCount += 1 }
    }

    /// Today's score and band with the body rows, so a pull never pairs new
    /// readings with an old score.
    private func refreshAll() async {
        async let today = store.refresh(.today, force: true)
        async let history = store.refresh(Self.historyKey, force: true)
        let body = await store.refresh(.body, force: true)
        _ = await history
        if await today, body { refreshCount += 1 }
    }

    // MARK: Sections

    private var topRow: some View {
        HStack {
            PosterLabel(dateLabel)
            Spacer(minLength: 8)
            PosterLabel("Recovery").accessibilityAddTraits(.isHeader)
        }
        .frame(minHeight: Space.target)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private var content: some View {
        let today = store.today.value
        if let today {
            RecoveryPosterHead(today: today, currentDay: store.currentDay.date) {
                openCoach(today: today, fromNumber: true)
            }
            .modifier(CoachZoomSource(id: .pillar(.recovery), namespace: coachZoom, enabled: !reduceMotion))

            Text(RecoveryPosterModel.lede(today, history: history))
                .font(PosterFont.text(16, .medium))
                .foregroundStyle(Poster.ink)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
        } else if store.today.error == nil {
            RecoveryHeadSkeleton()
        }

        if hasNotices { notices.padding(.top, 16) }

        if let response = resource.value {
            loaded(response.daily, today: today)
        } else if resource.error == nil {
            RecoveryTrendBlock(
                trend: trend(rows: [], today: today), metric: $metric,
                isLoading: true, failed: false, retry: {}
            )
            .padding(.top, 18)
            .redacted(reason: .placeholder)
            .accessibilityLabel("Loading recovery trends")
        }
    }

    /// Empty notices still take the stack's spacing, so they are left out.
    private var hasNotices: Bool {
        let day = store.currentDay.date
        return ResourceNoticeState.of(store.today, currentDay: day, errorsOnly: true) != nil
            || ResourceNoticeState.of(resource, currentDay: day, errorsOnly: false) != nil
    }

    @ViewBuilder
    private var notices: some View {
        VStack(alignment: .leading, spacing: 12) {
            ResourceNotice(resource: store.today, noun: "your score", currentDay: store.currentDay.date, errorsOnly: true) {
                Task { await store.refresh(.today, force: true) }
            }
            ResourceNotice(resource: resource, noun: "recovery data", currentDay: store.currentDay.date) {
                Task { await refresh() }
            }
        }
    }

    @ViewBuilder
    private func loaded(_ rows: [BodyDaily], today: TodayDTO?) -> some View {
        let chart = trend(rows: rows, today: today)
        if rows.isEmpty {
            emptyState.padding(.top, 18)
        } else {
            RecoveryTrendBlock(
                trend: chart, metric: $metric,
                isLoading: false, failed: resource.error != nil,
                retry: { Task { await refresh() } }
            )
            .padding(.top, 18)
        }

        if let today {
            compared(rows: rows, today: today).padding(.top, 26)
        }

        if !rows.isEmpty {
            let week = RecoveryWeekRow.week(
                hrv: readings(.hrv, rows: rows, today: today),
                restingHr: readings(.restingHr, rows: rows, today: today),
                endingOn: store.currentDay.date
            )
            if week.contains(where: \.hasReading) {
                let streak = RecoveryWeekRow.streak(
                    hrv: readings(.hrv, rows: rows, today: today),
                    restingHr: readings(.restingHr, rows: rows, today: today),
                    endingOn: store.currentDay.date
                )
                if let title = RecoveryPosterModel.streakTitle(streak) {
                    Text(title.uppercased())
                        .font(PosterFont.display(40, relativeTo: .largeTitle))
                        .foregroundStyle(Poster.ink)
                        .lineSpacing(-4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 28)
                }
                VStack(alignment: .leading, spacing: 6) {
                    PosterLabel("Day by day").accessibilityAddTraits(.isHeader)
                    RecoveryWeekTable(rows: week)
                }
                .padding(.top, 22)
            }
        }

        if let today {
            RecoveryHelpsCard(habit: RecoveryHabit(history: history)) { openCoach(today: today, fromNumber: false) }
                .padding(.top, 24)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No recovery readings yet.")
                .font(PosterFont.display(22, relativeTo: .title2))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("HRV and resting heart rate appear after your Watch records them and Today syncs Health.")
                .font(PosterFont.text(15, .medium))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button("Go to Today →") { tabs.go(to: .today) }
                .buttonStyle(PosterLinkStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .posterCard()
    }

    /// HRV and resting heart rate against the server's usual range, then
    /// yesterday's heart-rate range. Every row asks the coach about recovery.
    private func compared(rows: [BodyDaily], today: TodayDTO) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterLabel(RecoveryPosterModel.dayName(today.date, currentDay: store.currentDay.date)
                .map { "Compared with your normal · \($0)" } ?? "Compared with your normal")
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
            if let baselines = today.baselines {
                ForEach([VitalMetric.hrv, .restingHr], id: \.self) { vital in
                    let baseline = vital.baseline(in: baselines)
                    let driver = TodayDriver(comparison: MetricComparison(metric: vital, baseline: baseline), band: baseline.neutralBand)
                    TodayDriverRow(
                        name: driver.name, value: driver.value, tag: driver.tag, alarm: driver.alarm,
                        caption: RecoveryPosterModel.comparisonCaption(
                            driver.caption, hasReading: baseline.today != nil,
                            scoredDay: today.date, currentDay: store.currentDay.date
                        )
                    ) { openCoach(today: today, fromNumber: false) }
                }
            } else {
                Text("Your usual ranges aren't available from the server yet.")
                    .font(PosterFont.text(14, .medium))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 10)
            }
            if let range = RecoveryHeartRange(rows: rows, before: store.currentDay.date) {
                TodayDriverRow(
                    name: "Heart rate, yesterday", value: range.value, tag: nil,
                    alarm: false, caption: range.caption
                ) { openCoach(today: today, fromNumber: false) }
                .accessibilityValue(range.accessibilityValue)
            }
            PosterRule()
        }
    }

    // MARK: Data

    private func readings(_ metric: RecoveryMetric, rows: [BodyDaily], today: TodayDTO?) -> RecoveryReadings {
        RecoveryReadings(metric: metric, rows: rows, baselines: today?.baselines, scoredDay: today?.date)
    }

    private func trend(rows: [BodyDaily], today: TodayDTO?) -> RecoveryTrend {
        RecoveryTrend(readings: readings(metric, rows: rows, today: today), endingOn: store.currentDay.date)
    }

    private func openCoach(today: TodayDTO, fromNumber: Bool) {
        coachRequest = CoachRequest(
            today: today, focus: .pillar(.recovery),
            autoAsk: fromNumber ? RecoveryPosterModel.coachQuestion(today, currentDay: store.currentDay.date) : nil,
            fromNumber: fromNumber
        )
    }

    private var dateLabel: String {
        Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// The two Recovery trend metrics.
enum RecoveryMetric: CaseIterable {
    case hrv, restingHr

    var title: String { self == .hrv ? "HRV" : "Resting heart rate" }
    var shortTitle: String { self == .hrv ? "HRV" : "Resting HR" }
    var unit: String { self == .hrv ? "ms" : "bpm" }
    var spokenUnit: String { self == .hrv ? "milliseconds" : "beats per minute" }
    var vital: VitalMetric { self == .hrv ? .hrv : .restingHr }
    /// The `type` of this metric's rows in `/body`.
    var serverType: String { self == .hrv ? "hrv_sdnn" : "resting_heart_rate" }
}
