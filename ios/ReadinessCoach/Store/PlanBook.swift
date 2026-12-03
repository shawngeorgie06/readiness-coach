import Foundation
import Observation

/// The sessions the user planned, for the Train tab. Changes show at once and
/// are rolled back if the server refuses them, so a move animates on the tap.
@MainActor @Observable
final class PlanBook {
    private(set) var plans: [PlannedSessionDTO] = []
    /// Nil until the first load finishes.
    private(set) var loadedRange: ClosedRange<String>?
    private(set) var isLoading = false
    /// The last failed load or change, for a notice; cleared by the next success.
    private(set) var error: String?
    /// Ids with a change on its way to the server; their buttons wait.
    private(set) var pending: Set<String> = []
    private(set) var isCreating = false
    /// True when the last load failed and none has succeeded since, so there
    /// is nothing to show. Not cleared by dismissing the notice.
    private(set) var loadFailed = false

    @ObservationIgnored private var api: PlanAPI?
    @ObservationIgnored private var identity: AnyHashable?
    /// Bumped when the account changes, so a reply for the old one is dropped.
    @ObservationIgnored private var generation = 0
    /// Bumped by every local change; `touched` keeps when each id last changed.
    /// A load only takes the server's rows for ids nobody touched after it
    /// started, so an older snapshot can't undo a newer change.
    @ObservationIgnored private var clock = 0
    @ObservationIgnored private var touched: [String: Int] = [:]
    /// The newest load; an older one that answers later is dropped.
    @ObservationIgnored private var loadSerial = 0

    init(api: PlanAPI? = nil) {
        self.api = api
    }

    /// Points the book at an account's API. A different account starts empty.
    func use(_ api: PlanAPI?, identity: AnyHashable?) {
        if identity != self.identity {
            generation += 1
            plans = []
            loadedRange = nil
            error = nil
            pending = []
            isLoading = false
            isCreating = false
            loadFailed = false
            touched = [:]
        }
        self.identity = identity
        self.api = api
    }

    func clearError() {
        error = nil
    }

    func plans(on day: String) -> [PlannedSessionDTO] {
        plans.filter { $0.date == day }
    }

    /// Loads the plans between two days, inclusive.
    func load(from: String, to: String) async {
        guard let api else { return }
        let token = generation
        loadSerial += 1
        let serial = loadSerial
        let startedAt = clock
        isLoading = true
        defer { if token == generation, serial == loadSerial { isLoading = false } }
        do {
            let loaded = try await api.plans(from: from, to: to)
            guard token == generation, serial == loadSerial else { return }
            // Rows changed here since the load began keep their local version,
            // or stay out if they were removed; the rest come from the server.
            let changed = { (id: String) in self.pending.contains(id) || (self.touched[id] ?? 0) > startedAt }
            var rows: [String: PlannedSessionDTO] = [:]
            for plan in loaded where !changed(plan.id) { rows[plan.id] = plan }
            for plan in plans where changed(plan.id) { rows[plan.id] = plan }
            plans = Self.sorted(Array(rows.values))
            loadedRange = from...to
            loadFailed = false
            error = nil
        } catch {
            guard token == generation, serial == loadSerial, !Task.isCancelled else { return }
            self.error = error.localizedDescription
            if loadedRange == nil { loadFailed = true }
        }
    }

    @discardableResult
    func create(_ plan: NewPlan) async -> Bool {
        guard let api, !isCreating else { return false }
        let token = generation
        let startedAt = clock
        isCreating = true
        defer { if token == generation { isCreating = false } }
        do {
            let created = try await api.createPlan(plan)
            guard token == generation else { return false }
            // A refresh may have shown it already and the user changed or
            // removed it since; their newer edit wins.
            if (touched[created.id] ?? 0) <= startedAt { upsert(created) }
            error = nil
            return true
        } catch {
            guard token == generation else { return false }
            self.error = error.localizedDescription
            return false
        }
    }

    /// Moves a plan from `from` to `to`, remembering where it was.
    func move(_ plan: PlannedSessionDTO, from: String, to: String) async {
        await change(plan, PlanPatch(date: to, movedFrom: from, kept: false))
    }

    /// Puts a moved plan back on the day it came from.
    func undoMove(_ plan: PlannedSessionDTO) async {
        guard let origin = plan.movedFrom else { return }
        await change(plan, PlanPatch(date: origin, clearMovedFrom: true))
    }

    /// Keeps a hard plan on a low-readiness day.
    func keep(_ plan: PlannedSessionDTO) async {
        await change(plan, PlanPatch(kept: true))
    }

    func remove(_ plan: PlannedSessionDTO) async {
        guard let api, !pending.contains(plan.id),
              let removed = plans.first(where: { $0.id == plan.id })
        else { return }
        let token = generation
        pending.insert(plan.id)
        touch(plan.id)
        plans.removeAll { $0.id == plan.id }
        do {
            try await api.deletePlan(id: plan.id)
            guard token == generation else { return }
            pending.remove(plan.id)
            touch(plan.id)
            error = nil
        } catch APIError.http(status: 404, _) {
            // Already gone on the server.
            guard token == generation else { return }
            pending.remove(plan.id)
            touch(plan.id)
        } catch {
            guard token == generation else { return }
            pending.remove(plan.id)
            // Only this row comes back; anything else that changed meanwhile stays.
            upsert(removed)
            self.error = error.localizedDescription
        }
    }

    private func change(_ plan: PlannedSessionDTO, _ patch: PlanPatch) async {
        guard let api, !pending.contains(plan.id),
              let original = plans.first(where: { $0.id == plan.id })
        else { return }
        let token = generation
        pending.insert(plan.id)
        upsert(patch.applied(to: original))
        do {
            let saved = try await api.updatePlan(id: plan.id, patch)
            guard token == generation else { return }
            pending.remove(plan.id)
            upsert(saved)
            error = nil
        } catch {
            guard token == generation else { return }
            pending.remove(plan.id)
            upsert(original)
            self.error = error.localizedDescription
        }
    }

    /// Puts a row in by id, so the list never holds one twice.
    private func upsert(_ plan: PlannedSessionDTO) {
        touch(plan.id)
        plans = Self.sorted(plans.filter { $0.id != plan.id } + [plan])
    }

    private func touch(_ id: String) {
        clock += 1
        touched[id] = clock
    }

    private static func sorted(_ plans: [PlannedSessionDTO]) -> [PlannedSessionDTO] {
        plans.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}
