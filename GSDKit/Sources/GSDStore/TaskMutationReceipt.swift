import Foundation
import Synchronization
import GSDModel

/// User intent applied by the original TaskStore against a transaction-current task.
public enum UndoableTaskAction: Sendable {
    case quadrant(Quadrant)
    /// Change urgency alone; importance comes from the transaction-current row.
    case urgent(Bool)
    case dueDate(Date?)
    case plannedDate(Date?)
    case addDependency(String)
    case removeDependency(String)
    case completed(Bool)

    var requiresTaskGraph: Bool {
        if case .addDependency = self { return true }
        return false
    }
}

/// Only fields actually changed by the committed action participate in its inverse.
/// Completion and its timestamp form one field; unrelated edits remain untouched.
public enum TaskMutationField: String, Hashable, Sendable {
    case urgent, important, dueDate, plannedDate, dependencies, notificationEnabled, completion

    static func changes(from before: Task, to after: Task) -> Set<Self> {
        Set([Self.urgent, .important, .dueDate, .plannedDate, .dependencies, .notificationEnabled, .completion]
            .filter { !$0.matches(before, after) })
    }

    func matches(_ a: Task, _ b: Task) -> Bool {
        switch self {
        case .urgent: a.urgent == b.urgent
        case .important: a.important == b.important
        case .dueDate: a.dueDate == b.dueDate
        case .notificationEnabled: a.notificationEnabled == b.notificationEnabled
        case .plannedDate:
            a.plannedDate == b.plannedDate && a.hasReadPlannedDate == b.hasReadPlannedDate
        case .dependencies:
            a.dependencies.map { Data($0.utf8) } == b.dependencies.map { Data($0.utf8) }
        case .completion:
            a.completed == b.completed && a.completedAt == b.completedAt
        }
    }

    func restore(from before: Task, into current: inout Task) {
        switch self {
        case .urgent: current.urgent = before.urgent
        case .important: current.important = before.important
        case .dueDate: current.dueDate = before.dueDate
        case .notificationEnabled: current.notificationEnabled = before.notificationEnabled
        case .plannedDate:
            // Undoing a first plan must send an explicit clear. Reintroducing legacy
            // "unread" presence would omit the inverse from the original wire contract.
            current.plannedDate = before.plannedDate
        case .dependencies: current.dependencies = before.dependencies
        case .completion:
            current.completed = before.completed
            current.completedAt = before.completedAt
        }
    }
}

/// A capability issued only after the original transaction commits. The UI can display
/// its actual snapshots and changed fields, but cannot construct or retarget a receipt.
public struct TaskMutationReceipt: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let before: Task
    public let after: Task
    public let changedFields: Set<TaskMutationField>
    public let successor: Task?
    public var taskID: String { after.id }

    let scopeID: UUID
    let consumption: TaskUndoReceiptUse

    init(commit: TaskMutationCommit, scopeID: UUID) {
        id = UUID()
        before = commit.before
        after = commit.after
        changedFields = TaskMutationField.changes(from: commit.before, to: commit.after)
        successor = commit.successor
        self.scopeID = scopeID
        consumption = TaskUndoReceiptUse()
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

final class TaskUndoReceiptUse: Sendable {
    private let consumed = Mutex(false)
    var isUnused: Bool { consumed.withLock { !$0 } }
    func markConsumed() { consumed.withLock { $0 = true } }
}

/// Each Store instance owns a distinct scope. Reset/import/account admission can
/// invalidate all of that Store's outstanding offers without storing a second task set.
final class TaskUndoScope: Sendable {
    private let epoch = Mutex(UUID())
    var current: UUID { epoch.withLock { $0 } }
    func matches(_ value: UUID) -> Bool { epoch.withLock { $0 == value } }
    func invalidate() { epoch.withLock { $0 = UUID() } }
}

/// Domain policy supplies this plan; the existing repository supplies the transaction.
public struct TaskMutationPlan: Sendable {
    public var task: Task
    public var successor: Task?
    public var removingSuccessor: Task?

    public init(task: Task, successor: Task? = nil, removingSuccessor: Task? = nil) {
        self.task = task
        self.successor = successor
        self.removingSuccessor = removingSuccessor
    }
}

/// Both snapshots and any generated/removed successor are read inside the same write.
/// A successful result implies the complete outbox write, or an explicit Noop queue.
public struct TaskMutationCommit: Sendable {
    public let before: Task
    public let after: Task
    public let successor: Task?
    public let removedSuccessor: Task?

    public init(before: Task, after: Task, successor: Task? = nil, removedSuccessor: Task? = nil) {
        self.before = before
        self.after = after
        self.successor = successor
        self.removedSuccessor = removedSuccessor
    }
}

/// Swift String equality alone treats canonically equivalent text as identical.
/// Compare the original Task encoding with sorted keys to preserve authored UTF-8 too.
/// This comparison never changes a persistence or wire encoding strategy.
enum TaskMutationIdentity {
    static func sameID(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }

    static func sameTask(_ a: Task, _ b: Task) throws -> Bool {
        guard a == b else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(a) == encoder.encode(b)
    }
}
