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

    @ObservationIgnored private var api: PlanAPI?
    @ObservationIgnored private var identity: AnyHashable?
    /// Bumped when the account changes, so a reply for the old one is dropped.
    @ObservationIgnored private var generation = 0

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
        isLoading = true
        defer { if token == generation { isLoading = false } }
        do {
            let loaded = try await api.plans(from: from, to: to)
            guard token == generation else { return }
            // Changes still in flight win over what the server said before them.
            // A pending id missing locally is being removed, so it stays out.
            let local = Dictionary(uniqueKeysWithValues: plans.filter { pending.contains($0.id) }.map { ($0.id, $0) })
            plans = Self.sorted(loaded.compactMap { pending.contains($0.id) ? local[$0.id] : $0 })
            loadedRange = from...to
            error = nil
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    func create(_ plan: NewPlan) async -> Bool {
        guard let api, !isCreating else { return false }
        let token = generation
        isCreating = true
        defer { if token == generation { isCreating = false } }
        do {
            let created = try await api.createPlan(plan)
            guard token == generation else { return false }
            plans = Self.sorted(plans + [created])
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
        guard let api, !pending.contains(plan.id) else { return }
        let token = generation
        let before = plans
        pending.insert(plan.id)
        plans.removeAll { $0.id == plan.id }
        do {
            try await api.deletePlan(id: plan.id)
            guard token == generation else { return }
            pending.remove(plan.id)
            error = nil
        } catch APIError.http(status: 404, _) {
            // Already gone on the server.
            guard token == generation else { return }
            pending.remove(plan.id)
        } catch {
            guard token == generation else { return }
            pending.remove(plan.id)
            plans = before
            self.error = error.localizedDescription
        }
    }

    private func change(_ plan: PlannedSessionDTO, _ patch: PlanPatch) async {
        guard let api, !pending.contains(plan.id),
              let index = plans.firstIndex(where: { $0.id == plan.id })
        else { return }
        let token = generation
        let original = plans[index]
        pending.insert(plan.id)
        plans[index] = patch.applied(to: original)
        plans = Self.sorted(plans)
        do {
            let saved = try await api.updatePlan(id: plan.id, patch)
            guard token == generation else { return }
            pending.remove(plan.id)
            if let at = plans.firstIndex(where: { $0.id == plan.id }) { plans[at] = saved }
            plans = Self.sorted(plans)
            error = nil
        } catch {
            guard token == generation else { return }
            pending.remove(plan.id)
            if let at = plans.firstIndex(where: { $0.id == plan.id }) { plans[at] = original }
            plans = Self.sorted(plans)
            self.error = error.localizedDescription
        }
    }

    private static func sorted(_ plans: [PlannedSessionDTO]) -> [PlannedSessionDTO] {
        plans.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}
