import Foundation
import GSDModel
import GSDStore
import HanlinHostContracts

/// Resolves action IDs again so a visual card cannot write an obsolete task snapshot.
@MainActor
public struct GSDTaskWorkspaceMutations {
    private let store: TaskStore
    private let isActive: @MainActor () -> Bool

    public init(store: TaskStore, isActive: @escaping @MainActor () -> Bool = { true }) {
        self.store = store
        self.isActive = isActive
    }

    public func setCompleted(id: String, completed: Bool) async throws {
        let task = try await editableTask(id)
        try requireAdmission()
        if task.completed != completed { try await store.toggleComplete(task) }
    }

    public func moveTask(id: String, quadrant: Quadrant) async throws {
        let task = try await editableTask(id)
        try requireAdmission()
        try await store.move(task, to: quadrant)
    }

    public func setDueDate(id: String, date: Date?) async throws {
        let original = try await editableTask(id)
        var edited = original
        edited.dueDate = date
        if date == nil { edited.notificationEnabled = false }
        try requireAdmission()
        guard try await store.saveEdits(edited, openedAs: original) else {
            throw GSDTaskWorkspaceError.missingTask
        }
    }

    public func addDependency(prerequisiteID: String, dependentID: String) async throws {
        let dependent = try await editableTask(dependentID)
        try requireAdmission()
        try await store.addDependency(prerequisiteID, to: dependent)
    }

    public func removeDependency(prerequisiteID: String, dependentID: String) async throws {
        let dependent = try await editableTask(dependentID)
        try requireAdmission()
        try await store.removeDependency(prerequisiteID, from: dependent)
    }

    private func editableTask(_ id: String) async throws -> GSDModel.Task {
        try requireAdmission()
        let task = try await store.fetchTask(id: id)
        try requireAdmission()
        guard let task else { throw GSDTaskWorkspaceError.missingTask }
        guard !task.isSaved else { throw GSDTaskWorkspaceError.savedRequiresReturn }
        return task
    }

    /// The lookup may suspend across account/root changes. Each public action also checks
    /// after awaiting this helper, before entering the original Store's mutation contract.
    private func requireAdmission() throws {
        guard isActive() else { throw HanlinHostError.staleContext }
    }
}
