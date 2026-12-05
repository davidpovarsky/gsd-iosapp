import Foundation
import GSDModel
import GSDStore
import HanlinHostContracts

/// Resolves action IDs again and returns only receipts issued by the original Store's
/// complete transaction. Visual projections never manufacture task snapshots for Undo.
@MainActor
public struct GSDTaskWorkspaceMutations {
    private let store: TaskStore
    private let isActive: @MainActor () -> Bool

    public init(store: TaskStore, isActive: @escaping @MainActor () -> Bool = { true }) {
        self.store = store
        self.isActive = isActive
    }

    @discardableResult
    public func setCompleted(id: String, completed: Bool) async throws -> TaskMutationReceipt? {
        try await apply(.completed(completed), id: id)
    }

    @discardableResult
    public func moveTask(id: String, quadrant: Quadrant) async throws -> TaskMutationReceipt? {
        try await apply(.quadrant(quadrant), id: id)
    }

    @discardableResult
    public func setDueDate(id: String, date: Date?) async throws -> TaskMutationReceipt? {
        try await apply(.dueDate(date), id: id)
    }

    @discardableResult
    public func setPlannedDate(id: String, date: Date?) async throws -> TaskMutationReceipt? {
        try await apply(.plannedDate(date), id: id)
    }

    @discardableResult
    public func addDependency(prerequisiteID: String, dependentID: String) async throws -> TaskMutationReceipt? {
        try await apply(.addDependency(prerequisiteID), id: dependentID)
    }

    @discardableResult
    public func removeDependency(prerequisiteID: String, dependentID: String) async throws -> TaskMutationReceipt? {
        try await apply(.removeDependency(prerequisiteID), id: dependentID)
    }

    private func apply(_ action: UndoableTaskAction, id: String) async throws -> TaskMutationReceipt? {
        _ = try await editableTask(id)
        try requireAdmission()
        // The original Store repeats Saved/admission checks against the transaction-current
        // row and commits all changed fields and their original outbox writes together.
        return try await store.performUndoable(action, taskID: id)
    }

    private func editableTask(_ id: String) async throws -> GSDModel.Task {
        try requireAdmission()
        let task = try await store.fetchTask(id: id)
        try requireAdmission()
        guard let task else { throw GSDTaskWorkspaceError.missingTask }
        guard !task.isSaved else { throw GSDTaskWorkspaceError.savedRequiresReturn }
        return task
    }

    /// The lookup may suspend across account/root changes. Check again immediately
    /// before entering the original Store's shared mutation admission.
    private func requireAdmission() throws {
        guard isActive() else { throw HanlinHostError.staleContext }
    }
}
