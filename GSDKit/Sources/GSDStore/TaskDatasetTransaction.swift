import Foundation
import GSDModel

/// The existing stores that must share one writer for a whole-dataset mutation.
/// This carries repository capabilities, never another copy of the task database.
public struct TaskDatasetStores: Sendable {
    public let archive: any ArchiveRepository
    public let trash: any TrashRepository
    public let smartViews: any SmartViewRepository
    public let queue: any SyncQueueRepository

    public init(archive: any ArchiveRepository, trash: any TrashRepository,
                smartViews: any SmartViewRepository, queue: any SyncQueueRepository) {
        self.archive = archive
        self.trash = trash
        self.smartViews = smartViews
        self.queue = queue
    }
}

/// The Store applies the original importer and timestamp/default-reminder rules.
/// The repository receives both the user-facing result and the active rows to write.
public struct TaskDatasetImportPlan: Sendable {
    public let result: ImportResult
    public let tasks: [Task]

    public init(result: ImportResult, tasks: [Task]) {
        self.result = result
        self.tasks = tasks
    }
}

public enum TaskDatasetMutationError: Error, Equatable, Sendable {
    case unsupportedRepository
    case unsupportedStore
    case mismatchedWriter
    case conflictingPlacement
    case invalidPlan
}

extension TaskDatasetMutationError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupportedRepository, .unsupportedStore, .mismatchedWriter:
            String(localized: "These data stores cannot be changed together safely.")
        case .conflictingPlacement:
            String(localized: "The backup assigns a task to conflicting locations.")
        case .invalidPlan:
            String(localized: "The backup could not be saved without changing its data.")
        }
    }
}
