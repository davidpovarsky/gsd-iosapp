import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

/// Scheduling adapter only: the original restore's final upsert can be held
/// before delegation. All persistence still uses the original GRDB repository.
final class LiveRestoreGapRepository: TaskRepository {
    let base: GRDBTaskRepository
    let gate: SavedMutationGate
    init(_ base: GRDBTaskRepository, gate: SavedMutationGate) {
        self.base = base; self.gate = gate
    }
    func upsert(_ task: GSDModel.Task) async throws {
        await gate.pause(at: .snapshot)
        try await base.upsert(task)
    }
    func fetchAll() async throws -> [GSDModel.Task] { try await base.fetchAll() }
    func fetch(id: String) async throws -> GSDModel.Task? { try await base.fetch(id: id) }
    func replaceIfUnchanged(_ replacement: GSDModel.Task, expected: GSDModel.Task) async throws -> Bool {
        try await base.replaceIfUnchanged(replacement, expected: expected)
    }
    func setNotifyBeforeIfNull(id: String, value: Int) async throws {
        try await base.setNotifyBeforeIfNull(id: id, value: value)
    }
    func restampIfUnchanged(id: String, from: Date, to: Date) async throws -> Bool {
        try await base.restampIfUnchanged(id: id, from: from, to: to)
    }
    func delete(id: String) async throws { try await base.delete(id: id) }
    func replaceAll(_ tasks: [GSDModel.Task]) async throws { try await base.replaceAll(tasks) }
    func replaceAll(_ tasks: [GSDModel.Task], queueing items: [SyncQueueItem], sparing spared: Set<String>,
                    deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem) async throws {
        try await base.replaceAll(tasks, queueing: items, sparing: spared, deletingLeftOut: makeDelete)
    }
    func mutateTaskAndEnqueue(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (GSDModel.Task, [GSDModel.Task]) throws -> GSDModel.Task?,
        makeQueueItem: @Sendable (GSDModel.Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: GSDModel.Task, enqueued: Bool)? {
        try await base.mutateTaskAndEnqueue(
            id: id, includingTaskGraph: includingTaskGraph, queue: queue,
            transform: transform, makeQueueItem: makeQueueItem)
    }
    func mutateTaskAndInsertSuccessor(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (GSDModel.Task) throws -> (task: GSDModel.Task, successor: GSDModel.Task?),
        makeQueueItem: @Sendable (GSDModel.Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: GSDModel.Task, enqueued: Bool, successor: GSDModel.Task?, successorEnqueued: Bool)? {
        try await base.mutateTaskAndInsertSuccessor(
            id: id, queue: queue, transform: transform, makeQueueItem: makeQueueItem)
    }
    func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
}

@MainActor
private final class LiveRestoreReminders: ReminderScheduling {
    let effects: CompletionEffects
    init(_ effects: CompletionEffects) { self.effects = effects }
    func schedule(_ task: GSDModel.Task) async {
        effects.scheduled.append(task); effects.record("schedule:\(task.id)")
    }
    func cancel(taskID: String) async { effects.record("cancel:\(taskID)") }
    func cancelAll() async { effects.record("cancelAll") }
    func requestAuthorizationIfNeeded() async -> Bool { true }
    func setBadge(_ count: Int) async {}
}

@MainActor
enum LiveRestoreAtomicSupport {
    static let stamp = Date(timeIntervalSince1970: 1_700_000_120)
    static let buried = Date(timeIntervalSince1970: 1_699_999_000)

    static func task() -> GSDModel.Task {
        var task = LiveArchiveAtomicSupport.task()
        task.id = "restore-parent"
        task.title = "Latest stored café"
        task.richContent = "{\"document\":{\"answer\":\"e\u{301} נשמר\",\"checked\":true}}"
        return task
    }

    static func stale(_ current: GSDModel.Task) -> GSDModel.Task {
        var old = current
        old.title = "Outdated card"
        old.description = "Old"
        old.richContent = "{\"document\":{\"answer\":\"old\"}}"
        old.subtasks = []
        old.dependencies = []
        old.completed = false
        old.completedAt = nil
        old.savedAt = current.createdAt
        old.timeEntries = []
        old.timeSpent = 0
        old.notifyBefore = nil
        return old
    }

    static func stage(_ f: CompletionAtomicFixture, task: GSDModel.Task? = nil) async throws -> GSDModel.Task {
        let archive = GRDBArchiveRepository(f.databases[0])
        try await archive.archive(task ?? Self.task(), at: buried)
        return try #require(try await archive.fetchAll().first)
    }

    static func exactTask(_ lhs: GSDModel.Task, _ rhs: GSDModel.Task) throws -> Bool {
        guard lhs == rhs else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(lhs) == encoder.encode(rhs)
    }

    static func queuedBytes(_ f: CompletionAtomicFixture) async throws -> [String] {
        try await f.databases[0].writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM syncQueue ORDER BY id")
                .map { Data($0.description.utf8).base64EncodedString() }
        }
    }

    static func gapStore(_ f: CompletionAtomicFixture, gate: SavedMutationGate) -> TaskStore {
        let database = f.databases[0]
        let store = TaskStore(
            repository: LiveRestoreGapRepository(f.repository, gate: gate),
            smartViewRepository: GRDBSmartViewRepository(database),
            archiveRepository: GRDBArchiveRepository(database),
            trashRepository: GRDBTrashRepository(database),
            defaults: UserDefaults(suiteName: "restore-gap-\(UUID().uuidString)")!,
            clock: { Date(timeIntervalSince1970: 1_700_000_120) },
            reminders: LiveRestoreReminders(f.effects), syncQueue: GRDBSyncQueueRepository(database))
        store.onMutation = { f.effects.mutation() }
        return store
    }

    static func perform(_ store: TaskStore, task: GSDModel.Task,
                        gate: SavedMutationGate? = nil) async -> String {
        let outcome: String
        do { try await store.restore(task); outcome = "success" }
        catch { outcome = String(describing: error) }
        await gate?.finished()
        return outcome
    }
}
