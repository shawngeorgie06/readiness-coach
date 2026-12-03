import SwiftUI

/// Sleep in Poster style (docs/design/poster/sleep.html): when you fell
/// asleep against your usual time, the latest night's stages through the
/// night, each stage against your usual, the last 14 nights, and tonight.
/// Usual times and ranges come from your own earlier nights.
struct SleepView: View {
    @EnvironmentObject private var tabs: TabRouter
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var refreshCount = 0
    @State private var coachRequest: CoachRequest?
    @State private var showHistoryAfterCoach = false
    @State private var refreshAfterCoach = false
    @State private var showHistory = false
    @Namespace private var coachZoom

    /// Thirty nights: the latest one, enough earlier ones for your usual,
    /// and the two weeks. Today reads the same range.
    private static let days = 30
    private var key: ResourceKey { .sleep(days: Self.days) }
    private var resource: Resource<SleepDetailResponse> { store.sleep[Self.days] ?? Resource() }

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
            .task(id: store.taskID(key)) { await store.refresh(key) }
            .onAppear { if perfContentReady { PerfSignpost.endTabSwitchIfNeeded(tab: "sleep") } }
            .onChange(of: perfContentReady) { _, ready in
                if ready { PerfSignpost.endTabSwitchIfNeeded(tab: "sleep") }
            }
        }
    }

    private func refresh() async {
        if await store.refresh(key, force: true) { refreshCount += 1 }
    }

    /// Today's score with the nights, so a pull never pairs a new night with
    /// an old score.
    private func refreshAll() async {
        async let today = store.refresh(.today, force: true)
        let sleep = await store.refresh(key, force: true)
        if await today, sleep { refreshCount += 1 }
    }

    // MARK: Sections

    private var topRow: some View {
        HStack {
            PosterLabel(dateLabel)
            Spacer(minLength: 8)
            PosterLabel("Sleep").accessibilityAddTraits(.isHeader)
        }
        .frame(minHeight: Space.target)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private var content: some View {
        let today = store.today.value
        let days = resource.value?.data ?? []
        let poster = SleepPoster(days: days, currentDay: store.currentDay.date)

        if let poster {
            // The sticker's score is for the night on screen, or it isn't shown.
            let scored = today.flatMap { $0.date == poster.night.date ? $0 : nil }
            SleepPosterHead(
                poster: poster,
                score: scored.map { Pillar.sleep.score(in: $0.pillars).score },
                openCoach: scored.map { today in { openCoach(today: today, fromNumber: true) } }
            )
            .modifier(CoachZoomSource(id: .pillar(.sleep), namespace: coachZoom, enabled: !reduceMotion))

            Text(poster.lede)
                .font(PosterFont.text(16, .medium))
                .foregroundStyle(Poster.ink)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
        } else if resource.value == nil && resource.error == nil {
            SleepHeadSkeleton()
        }

        if hasNotices { notices.padding(.top, 16) }

        if let poster {
            loaded(poster, days: days, today: today, scored: today.flatMap { $0.date == poster.night.date ? $0 : nil })
        } else if resource.value != nil {
            emptyState.padding(.top, 18)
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
            ResourceNotice(resource: resource, noun: "sleep data", currentDay: store.currentDay.date) {
                Task { await refresh() }
            }
        }
    }

    @ViewBuilder
    /// `scored` is today's score only when it's for the night on screen; the
    /// stage rows ask about that night. Tonight's card asks about tonight, so
    /// it takes today's score whichever night is shown.
    private func loaded(_ poster: SleepPoster, days: [SleepDay], today: TodayDTO?, scored: TodayDTO?) -> some View {
        SleepNightBlock(poster: poster).padding(.top, 18)

        if !poster.stages.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PosterLabel("Stages")
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 6)
                ForEach(poster.stages, id: \.stage) { stage in
                    TodayDriverRow(
                        name: stage.stage.title,
                        value: SleepPosterModel.duration(stage.minutes),
                        tag: stage.tag, alarm: stage.isWorse,
                        caption: poster.caption(for: stage)
                    ) {
                        if let scored { openCoach(today: scored, fromNumber: false) }
                    }
                    // The coach needs the score for this night.
                    .disabled(scored == nil)
                }
                PosterRule()
            }
            .padding(.top, 26)
        }

        let fortnight = SleepFortnight(
            days: days, endingOn: store.currentDay.date,
            usualOnset: poster.usualOnset, usualWake: poster.usualWake
        )
        Text("Two weeks.".uppercased())
            .font(PosterFont.display(40, relativeTo: .largeTitle))
            .foregroundStyle(Poster.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 28)
        SleepFortnightBlock(fortnight: fortnight).padding(.top, 14)
        if !fortnight.recorded.isEmpty {
            SleepFortnightTable(fortnight: fortnight).padding(.top, 22)
        }

        if let today {
            SleepTonightCard(tonight: poster.tonight) { openCoach(today: today, fromNumber: false) }
                .padding(.top, 24)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No nights recorded yet.")
                .font(PosterFont.display(22, relativeTo: .title2))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Your nights appear after your Watch records sleep and Today syncs Health.")
                .font(PosterFont.text(15, .medium))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button("Go to Today →") { tabs.go(to: .today) }
                .buttonStyle(PosterLinkStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .posterCard()
    }

    // MARK: Data

    private func openCoach(today: TodayDTO, fromNumber: Bool) {
        coachRequest = CoachRequest(
            today: today, focus: .pillar(.sleep),
            autoAsk: fromNumber ? SleepPosterModel.coachQuestion(today, currentDay: store.currentDay.date) : nil,
            fromNumber: fromNumber
        )
    }

    private var dateLabel: String {
        Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
