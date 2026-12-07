import SwiftUI

/// Train in Poster style (docs/design/poster/train.html): today's planned
/// session against today's readiness, four weeks of minutes by effort, and
/// the next six days. A hard session on a day that isn't Push can move to a
/// later day; the chart moves the bar. Plans are the user's own; the screen
/// reads today's score and never forecasts one.
struct TrainView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var book = PlanBook()
    @State private var selectedWorkout: WorkoutDTO?
    @State private var refreshCount = 0
    @State private var derived = Derived<TrainStamp, TrainSeries>()
    @State private var coachRequest: CoachRequest?
    @State private var showHistoryAfterCoach = false
    @State private var refreshAfterCoach = false
    @State private var showHistory = false
    @State private var showPlanForm = false
    /// 0 with the session on today, 1 on the day it moved to.
    @State private var move: Double = 0
    /// The session the user last moved or kept; the card stays on it.
    @State private var focusID: String?
    @Namespace private var coachZoom

    /// Readiness on the chart reaches back as far as its bars.
    private static let historyDays = 30
    private var resource: Resource<TrainResponse> { store.train }
    private var today: String { store.currentDay.date }

    /// True once real content (or an empty/error state) replaces the skeleton.
    private var perfContentReady: Bool { resource.value != nil || resource.error != nil }

    private var plansReady: Bool { book.loadedRange != nil || store.planAccount == nil }
    /// Plans never loaded and the last try failed: nothing to show for them.
    private var plansFailed: Bool { !plansReady && book.loadFailed }

    private var state: TrainPlanState {
        TrainPlanState.of(plans: book.plans, today: today, decision: todayScore?.decision, prefer: focusID)
    }

    /// The session that moved off today, while the card shows it.
    private static func movedID(_ state: TrainPlanState) -> String? {
        state.kind == .moved ? state.plan?.id : nil
    }

    /// Today's score, only when it is for today.
    private var todayScore: TodayDTO? {
        store.today.value.flatMap { $0.date == today ? $0 : nil }
    }

    private static func stateKey(_ state: TrainPlanState) -> String {
        "\(state.kind)-\(state.plan?.id ?? "")-\(state.plan?.date ?? "")"
    }

    /// Week totals and day groups, rebuilt only when the resource, the zone
    /// or the day changes.
    private func series(_ response: TrainResponse) -> TrainSeries {
        let zone = TimeZone.current
        return derived.get(TrainStamp(fetchedAt: resource.fetchedAt, timeZone: zone, day: today)) {
            var calendar = Calendar.current
            calendar.timeZone = zone
            return TrainSeries(response.data, now: ChartDate.day(today, timeZone: zone), calendar: calendar)
        }
    }

    var body: some View {
        let state = state
        let key = Self.stateKey(state)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topRow
                    content(state: state, key: key).padding(.top, 14)
                }
                .padding(.horizontal, Space.margin)
                .padding(.bottom, 24)
                // Heights settle with the swap; each part brings its own fade.
                .animation(reduceMotion ? PosterMotion.fade : PosterMotion.snap(0.26), value: key)
            }
            .refreshable { await refreshAll() }
            .scrollContentBackground(.hidden)
            .background(Poster.paper.ignoresSafeArea())
            .environment(\.inkTones, .poster)
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.success, trigger: refreshCount)
            .sensoryFeedback(.impact(weight: .medium), trigger: state.kind)
            .navigationDestination(isPresented: $showHistory) { TrendsView() }
            .sheet(item: $selectedWorkout) { WorkoutDetailSheet(workout: $0) }
            .sheet(isPresented: $showPlanForm) {
                TrainPlanForm(today: today) { plan in await book.create(plan) }
                    .presentationDetents([.medium, .large])
            }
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
            .task(id: store.taskID(.train)) { await store.refresh(.train) }
            .task(id: store.taskID(.today)) { await store.refresh(.today) }
            .task(id: store.taskID(.history(days: Self.historyDays))) { await store.refresh(.history(days: Self.historyDays)) }
            .task(id: PlanTaskID(account: store.planAccount?.id, day: today)) { await loadPlans() }
            .onAppear {
                move = Self.movedID(state) == nil ? 0 : 1
                if perfContentReady { PerfSignpost.endTabSwitchIfNeeded(tab: "train") }
            }
            .onChange(of: Self.movedID(state)) { old, new in
                let target: Double = new == nil ? 0 : 1
                if reduceMotion {
                    move = target
                } else if old != nil, new != nil {
                    // Another session moved: start its move from today.
                    move = 0
                    Task { @MainActor in
                        withAnimation(.linear(duration: TrainMotion.moveDuration)) { move = 1 }
                    }
                } else {
                    withAnimation(.linear(duration: TrainMotion.moveDuration)) { move = target }
                }
            }
            .onChange(of: perfContentReady) { _, ready in
                if ready { PerfSignpost.endTabSwitchIfNeeded(tab: "train") }
            }
        }
    }

    private struct PlanTaskID: Equatable {
        let account: PlanAccount.ID?
        let day: String
    }

    // MARK: Data

    private func loadPlans() async {
        let account = store.planAccount
        book.use(account?.api, identity: account?.id)
        await book.load(from: TrainDays.add(-TrainChart.pastDays, to: today), to: TrainDays.add(TrainPlanState.horizon, to: today))
    }

    /// Plans, workouts, today's score and history together, so a pull never
    /// pairs a new score with old plans.
    private func refreshAll() async {
        async let score = store.refresh(.today, force: true)
        async let history = store.refresh(.history(days: Self.historyDays), force: true)
        async let plans: Void = loadPlans()
        let train = await store.refresh(.train, force: true)
        let (scored, historied, _) = await (score, history, plans)
        if train, scored, historied, book.error == nil { refreshCount += 1 }
    }

    private func openCoach(_ question: String?, fromNumber: Bool) {
        guard let score = todayScore else { return }
        coachRequest = CoachRequest(today: score, focus: .pillar(.load), autoAsk: question, fromNumber: fromNumber)
    }

    // MARK: Sections

    private var topRow: some View {
        HStack {
            PosterLabel(Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
            Spacer(minLength: 8)
            PosterLabel("Train").accessibilityAddTraits(.isHeader)
        }
        .frame(minHeight: Space.target)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private func content(state: TrainPlanState, key: String) -> some View {
        let score = todayScore
        let series = resource.value.map(series)
        if plansReady {
            TrainPosterHead(
                headline: TrainPosterModel.headline(state),
                stateKey: key,
                score: score?.readiness,
                openCoach: score.map { _ in { openCoach(nil, fromNumber: true) } }
            )
            .modifier(CoachZoomSource(id: .pillar(.load), namespace: coachZoom, enabled: !reduceMotion))

            swapping(key, stagger: 0.06) {
                Text(TrainPosterModel.lede(state, today: score))
                    .font(PosterFont.text(16, .medium))
                    .foregroundStyle(Poster.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 18)
        } else if !plansFailed {
            TrainHeadSkeleton()
        }

        if hasNotices { notices.padding(.top, plansFailed ? 0 : 16) }

        if plansReady {
            TrainChartBlock(
                chart: TrainChart(
                    today: today, workouts: resource.value?.data ?? [],
                    history: store.history[Self.historyDays]?.value?.data ?? [],
                    todayReadiness: score?.readiness, plans: book.plans, state: state
                ),
                chip: state.plan.flatMap { state.kind == .moved ? TrainPosterModel.moveChip($0) : nil },
                move: move,
                isLoading: resource.value == nil && resource.error == nil,
                stateKey: key
            )
            .padding(.top, 18)

            swapping(key, stagger: 0.18) {
                planCard(state, score: score)
            }
            .padding(.top, 18)

            let others = TrainPosterModel.otherToday(book.plans, today: today, state: state)
            if !others.isEmpty {
                TrainOtherToday(
                    plans: others,
                    decision: score?.decision,
                    busy: book.pending,
                    moveTarget: { TrainPlanState.moveTarget(for: $0, plans: book.plans, today: today) },
                    onMove: { plan, to in
                        focusID = plan.id
                        Task { await book.move(plan, from: today, to: to) }
                    },
                    onKeep: { plan in
                        focusID = plan.id
                        Task { await book.keep(plan) }
                    },
                    onRemove: { plan in Task { await book.remove(plan) } }
                )
                .padding(.top, 22)
            }

            swapping(key, stagger: 0.22) {
                TrainComingUp(
                    plans: TrainPosterModel.comingUp(book.plans, today: today),
                    today: today,
                    busy: book.pending,
                    onMoveBack: { plan in
                        focusID = plan.id
                        Task { await book.undoMove(plan) }
                    },
                    onRemove: { plan in Task { await book.remove(plan) } },
                    onPlan: { showPlanForm = true }
                )
            }
            .padding(.top, 26)
        }

        // Workouts don't depend on plans, so they show whatever plans are doing.
        if let series {
            TrainWeekStats(series: series).padding(.top, 26)
            if series.groups.isEmpty {
                Text("No workouts in the last four weeks. They appear after your Watch or iPhone records them and Today syncs Health.")
                    .font(PosterFont.text(15, .medium))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
            } else {
                Text("Workouts.".uppercased())
                    .font(PosterFont.display(40, relativeTo: .largeTitle))
                    .foregroundStyle(Poster.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                TrainWorkoutList(groups: series.groups) { selectedWorkout = $0 }
                    .padding(.top, 14)
            }
        }
    }

    /// Swaps its content when the plan state changes: the old fades out
    /// quickly, the new fades in `stagger` after, so the parts arrive in turn.
    private func swapping<Content: View>(_ key: String, stagger: Double, @ViewBuilder content: () -> Content) -> some View {
        ZStack(alignment: .topLeading) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(key)
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.2).delay(reduceMotion ? 0 : 0.11 + stagger)),
                    removal: .opacity.animation(.easeOut(duration: 0.11))
                ))
        }
    }

    private func planCard(_ state: TrainPlanState, score: TodayDTO?) -> some View {
        let plan = state.plan
        return TrainPlanCard(
            state: state,
            today: score,
            busy: plan.map { book.pending.contains($0.id) } ?? false,
            onMove: {
                guard let plan else { return }
                switch state {
                case let .suggest(_, to), let .kept(_, to):
                    focusID = plan.id
                    Task { await book.move(plan, from: today, to: to) }
                default: break
                }
            },
            onKeep: {
                guard let plan else { return }
                focusID = plan.id
                Task { await book.keep(plan) }
            },
            onUndo: {
                guard let plan else { return }
                focusID = plan.id
                Task { await book.undoMove(plan) }
            },
            onRemove: { if let plan { Task { await book.remove(plan) } } },
            onPlan: { showPlanForm = true },
            onCoach: score.flatMap { score in
                TrainPosterModel.coachQuestion(state, today: score).map { question in
                    { openCoach(question, fromNumber: false) }
                }
            }
        )
    }

    /// Empty notices still take the stack's spacing, so they are left out.
    private var hasNotices: Bool {
        ResourceNoticeState.of(store.today, currentDay: today, errorsOnly: true) != nil
            || ResourceNoticeState.of(resource, currentDay: today, errorsOnly: false) != nil
            || book.error != nil || plansFailed
    }

    @ViewBuilder
    private var notices: some View {
        VStack(alignment: .leading, spacing: 12) {
            if book.error != nil || plansFailed {
                TrainPlanNotice(
                    retry: { Task { await loadPlans() } },
                    dismiss: plansReady ? { book.clearError() } : nil
                )
            }
            ResourceNotice(resource: store.today, noun: "your score", currentDay: today, errorsOnly: true) {
                Task { await store.refresh(.today, force: true) }
            }
            ResourceNotice(resource: resource, noun: "training data", currentDay: today) {
                Task { await store.refresh(.train, force: true) }
            }
        }
    }

    // MARK: Rows

    static func rowSubtitle(_ workout: WorkoutDTO) -> String {
        var parts: [String] = []
        if let start = PillarTime.parse(workout.startAt) {
            parts.append(start.formatted(date: .omitted, time: .shortened))
        }
        parts.append(DurationFormat.short(workout.durationMin / 60))
        if let hr = workout.avgHrBpm { parts.append("\(Int(hr.rounded())) bpm avg") }
        return parts.joined(separator: " · ")
    }

    static func rowAccessibility(_ workout: WorkoutDTO) -> String {
        var parts = [WorkoutSport.title(forKey: workout.sport)]
        if let start = PillarTime.parse(workout.startAt) {
            parts.append(start.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute()))
        }
        parts.append(DurationFormat.long(workout.durationMin / 60))
        if let hr = workout.avgHrBpm { parts.append("average heart rate \(Int(hr.rounded())) beats per minute") }
        parts.append("strain \(pillarNumber(workout.strain)) of 21")
        return parts.joined(separator: ", ")
    }
}

/// Identifies one build of the Train series: the fetch, the zone and the day
/// that "last 7 days" counts back from.
struct TrainStamp: Equatable {
    let fetchedAt: Date?
    let timeZone: TimeZone
    let day: String
}

/// Values the Train tab derives from one `TrainResponse`.
struct TrainSeries {
    /// Newest first.
    let sorted: [WorkoutDTO]
    /// Workouts in the seven calendar days ending on `now`'s day.
    let week: [WorkoutDTO]
    let weekMinutes: Double
    let weekHardest: WorkoutDTO?
    let groups: [WorkoutDayGroup]

    init(_ workouts: [WorkoutDTO], now: Date = Date(), calendar: Calendar = .current) {
        let dated = workouts.map { (workout: $0, start: PillarTime.parse($0.startAt)) }
        sorted = dated
            .sorted { ($0.start ?? .distantPast, $0.workout.startAt) > ($1.start ?? .distantPast, $1.workout.startAt) }
            .map(\.workout)

        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now

        func within(_ start: Date?, _ from: Date, _ to: Date) -> Bool {
            guard let start else { return false }
            return start >= from && start < to
        }

        week = sorted.filter { within(PillarTime.parse($0.startAt), weekStart, tomorrow) }
        weekMinutes = week.reduce(0) { $0 + $1.durationMin }
        weekHardest = week.max { $0.strain < $1.strain }
        groups = WorkoutDayGroup.groups(sorted, now: now, calendar: calendar)
    }
}

/// Circular sport icon in an ink ring; recovery sessions fill cobalt.
struct SportBadge: View {
    let sport: String
    var size: CGFloat = 36

    private var isRecovery: Bool { WorkoutSport.filterCategory(forKey: sport) == "Recovery" }

    var body: some View {
        Image(systemName: WorkoutSport.symbolName(forKey: sport))
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(isRecovery ? Poster.onCobalt : Poster.ink)
            .frame(width: size, height: size)
            .background(isRecovery ? Poster.cobalt : Poster.paper, in: Circle())
            .overlay(Circle().strokeBorder(Poster.ink, lineWidth: Poster.rule))
            .accessibilityHidden(true)
    }
}

struct WorkoutDetailSheet: View {
    let workout: WorkoutDTO
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var strainSize: CGFloat = 56

    var body: some View {
        SheetScaffold(
            title: WorkoutSport.title(forKey: workout.sport),
            context: "Workout",
            systemImage: WorkoutSport.symbolName(forKey: workout.sport),
            tone: .load
        ) {
            header
            effort
            session
            heartRate
            zones
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(whenText)
                .font(PosterFont.ui(.subheadline))
                .foregroundStyle(Palette.textPrimary)
            Text(WorkoutSport.detailBlurb(forKey: workout.sport))
                .font(PosterFont.ui(.subheadline))
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var effort: some View {
        OpenSection("Effort") {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
            layout {
                Text(String(format: "%.1f", workout.strain))
                    .font(Typeface.numeral(strainSize))
                    .foregroundStyle(Palette.textPrimary)
                Text("/ 21 strain")
                    .font(PosterFont.ui(.subheadline))
                    .foregroundStyle(Palette.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Strain \(String(format: "%.1f", workout.strain)) out of 21")
            AboutDisclosure(explain: .strain)
        }
    }

    private var session: some View {
        OpenSection("Session") {
            VStack(spacing: 0) {
                detailRow("When", whenText, first: true)
                detailRow("Duration", "\(Int(workout.durationMin.rounded())) min")
                if let calories = workout.calories {
                    detailRow("Calories", "\(Int(calories.rounded())) kcal")
                }
            }
        }
    }

    private var heartRate: some View {
        OpenSection("Heart rate") {
            if workout.avgHrBpm == nil && workout.maxHrBpm == nil {
                Text("No heart rate recorded for this workout.")
                    .font(PosterFont.ui(.subheadline))
                    .foregroundStyle(Palette.textSecondary)
            } else {
                VStack(spacing: 0) {
                    if let avg = workout.avgHrBpm {
                        detailRow("Avg heart rate", "\(Int(avg.rounded())) bpm", first: true)
                    }
                    if let max = workout.maxHrBpm {
                        detailRow("Max heart rate", "\(Int(max.rounded())) bpm", first: workout.avgHrBpm == nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var zones: some View {
        let segments = HRZoneSegment.segments(workout.hrZonesMin)
        OpenSection("Heart-rate zones") {
            if segments.isEmpty {
                Text("No heart-rate zone data for this workout.")
                    .font(PosterFont.ui(.subheadline))
                    .foregroundStyle(Palette.textSecondary)
            } else {
                GeometryReader { geo in
                    let gaps = CGFloat(segments.count - 1) * 2
                    HStack(spacing: 2) {
                        ForEach(segments) { zone in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(zoneColor(zone.index))
                                .frame(width: max(2, (geo.size.width - gaps) * zone.fraction))
                        }
                    }
                }
                .frame(height: 10)
                .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(segments) { zone in
                        let percent = Int((zone.fraction * 100).rounded())
                        Group {
                            if typeSize.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(zone.label).foregroundStyle(Palette.textPrimary)
                                    Text("\(Int(zone.minutes.rounded())) min · \(percent)%")
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                            } else {
                                HStack(spacing: 10) {
                                    Circle().fill(zoneColor(zone.index)).frame(width: 8, height: 8).accessibilityHidden(true)
                                    Text(zone.label).foregroundStyle(Palette.textPrimary)
                                    Spacer(minLength: 8)
                                    Text("\(Int(zone.minutes.rounded())) min").foregroundStyle(Palette.textPrimary)
                                    Text("\(percent)%")
                                        .foregroundStyle(Palette.textSecondary)
                                        .frame(minWidth: 40, alignment: .trailing)
                                }
                            }
                        }
                        .font(PosterFont.ui(.subheadline).monospacedDigit())
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: Space.target)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Zone \(zone.index + 1), \(zone.name): \(Int(zone.minutes.rounded())) minutes, \(percent) percent")
                    }
                }
                Text(HRZoneSegment.estimateNote)
                    .font(PosterFont.ui(.footnote))
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One hue, rising opacity: zone order reads without relying on colour
    /// because every zone is also named.
    private func zoneColor(_ index: Int) -> Color {
        let ramp = [0.3, 0.45, 0.6, 0.8, 1.0]
        return Palette.load.opacity(ramp[min(max(index, 0), ramp.count - 1)])
    }

    @ViewBuilder
    private func detailRow(_ label: String, _ value: String, first: Bool = false) -> some View {
        if !first { Hairline() }
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).foregroundStyle(Palette.textSecondary)
                    Text(value).foregroundStyle(Palette.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            } else {
                HStack {
                    Text(label).foregroundStyle(Palette.textSecondary)
                    Spacer(minLength: 12)
                    Text(value)
                        .foregroundStyle(Palette.textPrimary)
                        .multilineTextAlignment(.trailing)
                }
                .frame(minHeight: Space.target)
            }
        }
        .font(PosterFont.ui(.subheadline))
        .accessibilityElement(children: .combine)
    }

    private var whenText: String {
        guard let start = PillarTime.parse(workout.startAt) else { return workout.startAt }
        return start.formatted(.dateTime.weekday(.wide).month().day().hour().minute())
    }
}

extension MetricExplain {
    static let strain = MetricExplain(title: "About strain", body: StrainExplain.scaleBlurb)
}
