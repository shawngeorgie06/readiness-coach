import SwiftUI

/// The decision in Poster style (docs/design/poster): the headline and readiness
/// sticker, the last four weeks, what's driving today, and the plan. Cream with
/// ink type; everything pushed or presented from here stays dark.
struct TodayView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var tabs: TabRouter
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var coachRequest: CoachRequest?
    @State private var showHistoryAfterCoach = false
    @State private var refreshAfterCoach = false
    @State private var showHistory = false
    @State private var showSettings = false
    @Namespace private var coachZoom
    @State private var showScoringDrivers = false
    @State private var healthStatus: HealthKitService.AccessStatus?
    @State private var healthRequestError: HealthAccessMessage?
    @State private var refreshCount = 0
    @State private var pillarJumps = 0
    /// The day the chart last started a sync to unblock history, so it starts
    /// at most one per day on its own; after that, Retry or a refresh does.
    @State private var trendSyncDay: LocalDay?

    private let health = HealthKitService()
    /// The chart covers 28 days; the 30-day resources already back History.
    private static let trendDays = 30

    private var statusItems: [StatusItem] {
        StatusLineModel.items(.init(
            freshness: sync.freshness(using: settings),
            today: sync.today,
            healthStatus: healthStatus,
            healthSyncFailed: sync.healthSyncFailed,
            healthSyncSucceeded: sync.healthSyncSucceeded,
            uploadFailed: sync.healthUploadFailed
        ))
    }

    private func perfTodayContentShown() {
        PerfSignpost.endLaunchIfNeeded()
        PerfSignpost.endTabSwitchIfNeeded(tab: "today")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topRow
                    StatusLine(items: statusItems, onHealthAction: healthAction)
                        .padding(.top, 4)

                    if let today = sync.today {
                        content(today)
                    } else if sync.isSyncing {
                        TodayPosterSkeleton().padding(.top, 16)
                    } else {
                        ContentUnavailableCompat(
                            title: "No readiness yet",
                            message: "Sync your Health data to compute today's score.",
                            systemImage: "sun.max"
                        )
                        .frame(maxWidth: .infinity)
                        Button("Readiness history →") { showHistory = true }
                            .buttonStyle(PosterLinkStyle())
                            .frame(maxWidth: .infinity)
                            .padding(.top, 16)
                    }

                    if let error = sync.todayError {
                        InlineNotice(
                            title: "Couldn't refresh",
                            message: error,
                            actionTitle: "Retry",
                            action: { Task { await refresh() } }
                        )
                        .padding(.top, 22)
                    }

                    syncDetail.padding(.top, 16)
                }
                .padding(.horizontal, Space.margin)
                .padding(.bottom, 24)
            }
            .refreshable { await refresh() }
            .scrollContentBackground(.hidden)
            .background(Poster.cream.ignoresSafeArea())
            .environment(\.inkTones, .poster)
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.success, trigger: refreshCount)
            .sensoryFeedback(.selection, trigger: pillarJumps)
            .navigationDestination(isPresented: $showHistory) { TrendsView() }
            .navigationDestination(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $coachRequest, onDismiss: {
                // Presenting while a sheet is still dismissing silently fails,
                // so history waits for the dismissal to finish.
                if showHistoryAfterCoach {
                    showHistoryAfterCoach = false
                    showHistory = true
                }
                if refreshAfterCoach {
                    refreshAfterCoach = false
                    Task { await refresh() }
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
                .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showScoringDrivers) {
                if let today = sync.today {
                    ScoringDriversSheet(pillars: today.pillars).preferredColorScheme(.dark)
                }
            }
            .sheet(item: $healthRequestError) { error in
                MessageSheet(
                    title: "Health access",
                    message: error.message,
                    systemImage: "heart.text.square",
                    tone: .danger,
                    context: "Health connection"
                )
                .preferredColorScheme(.dark)
            }
            .task { healthStatus = await health.accessStatus() }
            .task(id: trendTaskID) { await loadTrend(trendTaskID) }
            .onAppear { if sync.today != nil { perfTodayContentShown() } }
            .onChange(of: sync.today != nil) { _, hasToday in
                if hasToday { perfTodayContentShown() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { healthStatus = await health.accessStatus() } }
            }
            .onChange(of: sync.lastSyncSummary) { _, _ in
                Task { healthStatus = await health.accessStatus() }
            }
            .onChange(of: showHistory || showSettings, initial: true) { _, pushed in
                tabs.todayOnRoot = !pushed
            }
        }
    }

    /// A user-started refresh (pull, sync button, retry) buzzes only when it
    /// fully succeeded. Background and foreground syncs don't buzz. The chart's
    /// resources refetch with it, since a sync changes their days too.
    private func refresh() async {
        let result = await sync.syncNow(settings)
        async let sleep = store.refresh(.sleep(days: Self.trendDays), force: true)
        if historyReady { await store.refresh(.history(days: Self.trendDays), force: true) }
        _ = await sleep
        if result == .succeeded { refreshCount += 1 }
    }

    // MARK: Sections

    private var topRow: some View {
        HStack(spacing: 4) {
            PosterLabel(dateLabel)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button {
                Task { await refresh() }
            } label: {
                Group {
                    if sync.isSyncing {
                        ProgressView().tint(Poster.ink)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .bold))
                    }
                }
                .foregroundStyle(Poster.ink)
                .frame(minWidth: Space.target, minHeight: Space.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(sync.isSyncing)
            .accessibilityLabel("Sync now")
            Button { showSettings = true } label: {
                Text(initials)
                    .font(PosterFont.text(12, .black, relativeTo: .caption))
                    .foregroundStyle(Poster.cream)
                    .frame(width: 32, height: 32)
                    .background(Poster.ink, in: Circle())
                    .frame(minWidth: Space.target, minHeight: Space.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile and settings")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private func content(_ today: TodayDTO) -> some View {
        TodayPosterHead(today: today) {
            pillarJumps += 1
            coachRequest = CoachRequest(
                today: today, focus: .readiness,
                autoAsk: CoachPrompts.autoQuestion(for: .readiness, today: today),
                fromNumber: true
            )
        }
        .modifier(CoachZoomSource(id: .readiness, namespace: coachZoom, enabled: !reduceMotion))
        .padding(.top, 14)

        Text(TodayPosterModel.lede(today))
            .font(PosterFont.text(16, .medium))
            .foregroundStyle(Poster.ink)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 18)

        let chart = trend(endingOn: today.date)
        TodayTrendBlock(
            trend: chart,
            state: trendState(chart),
            retry: { Task { await retryTrend() } },
            showHistory: { showHistory = true }
        )
        .padding(.top, 22)

        drivers(today).padding(.top, 26)

        TodayPlanCard(
            note: today.advisor,
            askCoach: {
                coachRequest = CoachRequest(today: today, focus: .readiness, autoAsk: nil, fromNumber: false)
            },
            openTrain: { tabs.go(to: .train) }
        )
        .padding(.top, 24)
    }

    private func drivers(_ today: TodayDTO) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterSplitRow {
                PosterLabel("What's driving it").accessibilityAddTraits(.isHeader)
            } trailing: {
                Button("Score breakdown →") { showScoringDrivers = true }
                    .buttonStyle(PosterLinkStyle())
                    .accessibilityLabel("All scoring drivers")
            }
            if let rows = TodayDriver.rows(from: today.baselines) {
                ForEach(rows) { row in
                    TodayDriverRow(
                        name: row.name, value: row.value, tag: row.tag, alarm: row.alarm, caption: row.caption
                    ) { openCoach(on: row.pillar, today: today) }
                }
            } else {
                // Older servers send no baselines: fall back to the pillar scores.
                ForEach(Pillar.allCases) { pillar in
                    TodayDriverRow(
                        name: pillar.title,
                        value: "\(Int(pillar.score(in: today.pillars).score.rounded()))",
                        tag: nil, alarm: false,
                        caption: "\(pillar.weightPercent)% of readiness."
                    ) { openCoach(on: pillar, today: today) }
                }
            }
            PosterRule()
        }
    }

    private func openCoach(on pillar: Pillar, today: TodayDTO) {
        pillarJumps += 1
        coachRequest = CoachRequest(
            today: today, focus: .pillar(pillar),
            autoAsk: CoachPrompts.autoQuestion(for: .pillar(pillar), today: today),
            fromNumber: false
        )
    }

    @ViewBuilder
    private var syncDetail: some View {
        if let count = sync.uploadingCount {
            Label("Uploading \(count) samples…", systemImage: "arrow.up.circle")
                .font(PosterFont.text(12, .medium, relativeTo: .caption))
                .foregroundStyle(Poster.inkSoft)
        } else if let detail = SyncFreshness.detailLine(
            sync.freshness(using: settings),
            settings: settings,
            summary: sync.lastSyncSummary,
            uploadError: sync.lastUploadError
        ) {
            Text(detail)
                .font(PosterFont.text(12, .medium, relativeTo: .caption))
                .foregroundStyle(Poster.inkSoft)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Data

    /// Ends on Today's day, which is yesterday while tonight's sleep is pending.
    private func trend(endingOn day: String) -> TodayTrend {
        TodayTrend(
            endingOn: day,
            history: store.history[Self.trendDays]?.value?.data,
            sleep: store.sleep[Self.trendDays]?.value?.data,
            today: store.currentDay.date
        )
    }

    private func trendState(_ trend: TodayTrend) -> TodayTrendBlock.State {
        let history = store.history[Self.trendDays]
        let sleep = store.sleep[Self.trendDays]
        return TodayTrendBlock.State(
            history: history.map { ($0.value != nil, trend.hasReadiness, $0.error != nil || historyBlocked) }
                ?? (historyBlocked ? (false, false, true) : nil),
            sleep: sleep.map { ($0.value != nil, trend.hasSleep, $0.error != nil) }
        )
    }

    /// History is safe to fetch once a sync today left no Health samples waiting
    /// to upload and no sync is running: the server stores the scores it backfills, so an
    /// earlier fetch would keep scores missing those samples.
    private var historyReady: Bool {
        !sync.isSyncing && sync.healthSettledDay == store.currentDay
    }

    /// The chart started a sync for today and its upload stopped part-way.
    private var historyBlocked: Bool {
        !sync.isSyncing && !historyReady && trendSyncDay == store.currentDay
    }

    /// The chart refetches on a new day, after an upload (`dataVersion`), and
    /// when history becomes safe to fetch.
    private var trendTaskID: TrendTaskID {
        TrendTaskID(
            history: store.taskID(.history(days: Self.trendDays)),
            sleep: store.taskID(.sleep(days: Self.trendDays)),
            dataVersion: store.dataVersion,
            historyReady: historyReady,
            syncing: sync.isSyncing
        )
    }

    private func loadTrend(_ id: TrendTaskID) async {
        async let sleep = store.refresh(.sleep(days: Self.trendDays))
        if id.historyReady {
            await store.refresh(.history(days: Self.trendDays))
        } else if !id.syncing, trendSyncDay != store.currentDay, settings.isReady {
            // Launch before autoSync starts, or a new day while open: upload
            // first. Joins a sync that's already starting.
            trendSyncDay = store.currentDay
            _ = await sync.syncNow(settings)
        }
        _ = await sleep
    }

    private func retryTrend() async {
        async let sleep = store.refresh(.sleep(days: Self.trendDays), force: true)
        if historyReady {
            await store.refresh(.history(days: Self.trendDays), force: true)
        } else if !sync.isSyncing {
            // History unblocks when this sync's upload finishes.
            trendSyncDay = store.currentDay
            _ = await sync.syncNow(settings)
        }
        _ = await sleep
    }

    private var dateLabel: String {
        Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private var initials: String {
        let name = settings.appleDisplayName?.trimmingCharacters(in: .whitespaces) ?? ""
        if !name.isEmpty {
            let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }
            return String(parts).uppercased()
        }
        let id = settings.userId
        return id.isEmpty ? "RC" : String(id.prefix(2)).uppercased()
    }

    private func healthAction() {
        if healthStatus == .needsPermission {
            Task {
                do {
                    try await health.requestAuthorization()
                    healthStatus = await health.accessStatus()
                    await sync.syncNow(settings)
                } catch {
                    healthRequestError = HealthAccessMessage(message: error.localizedDescription)
                }
            }
        } else if let url = URL(string: "x-apple-health://") {
            openURL(url)
        }
    }
}

/// One opening of the coach sheet. `fromNumber` is true when a score was
/// tapped, which is when the number zooms into the coach header.
private struct CoachRequest: Identifiable {
    let id = UUID()
    /// Frozen at the tap so a refresh cannot change the day mid-conversation.
    let today: TodayDTO
    let focus: CoachFocus
    let autoAsk: String?
    let fromNumber: Bool
}

private struct TrendTaskID: Hashable {
    let history: ResourceTaskID
    let sleep: ResourceTaskID
    let dataVersion: Int
    let historyReady: Bool
    let syncing: Bool
}

private struct HealthAccessMessage: Identifiable {
    let id = UUID()
    let message: String
}

/// Small back-compat wrapper so the empty state renders on iOS 17.
struct ContentUnavailableCompat: View {
    let title: String
    let message: String
    let systemImage: String
    @Environment(\.inkTones) private var tones

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.largeTitle)
                .foregroundStyle(tones.tertiary)
            Text(title).font(.headline).foregroundStyle(tones.primary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(tones.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 60)
    }
}
