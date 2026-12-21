import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

/// Scheduling adapter only. It holds the actual original fetchAll result after
/// the database read has finished. Every persistence operation forwards to GRDB.
final class AutoArchiveSnapshotRepository: TaskRepository {
    let base: GRDBTaskRepository
    let gate: SavedMutationGate?
    init(_ base: GRDBTaskRepository, gate: SavedMutationGate?) {
        self.base = base; self.gate = gate
    }
    func fetchAll() async throws -> [GSDModel.Task] {
        let snapshot = try await base.fetchAll()
        await gate?.pause(at: .snapshot)
        return snapshot
    }
    func fetch(id: String) async throws -> GSDModel.Task? { try await base.fetch(id: id) }
    func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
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

private final class AutoArchiveWrappedQueue: SyncQueueRepository {
    let base: GRDBSyncQueueRepository
    init(_ base: GRDBSyncQueueRepository) { self.base = base }
    func enqueue(_ item: SyncQueueItem) async throws { try await base.enqueue(item) }
    func enqueueClearingWrites(_ item: SyncQueueItem) async throws { try await base.enqueueClearingWrites(item) }
    func enqueueIfLive(_ item: SyncQueueItem) async throws -> Bool { try await base.enqueueIfLive(item) }
    func pending() async throws -> [SyncQueueItem] { try await base.pending() }
    func update(_ item: SyncQueueItem) async throws { try await base.update(item) }
    func remove(id: String) async throws { try await base.remove(id: id) }
    func allTaskIds() async throws -> Set<String> { try await base.allTaskIds() }
    func all() async throws -> [SyncQueueItem] { try await base.all() }
}

@MainActor
private final class AutoArchiveReminders: ReminderScheduling {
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
enum AutoArchiveEligibilitySupport {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    static var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 9))!
    }
    static var cutoff: Date {
        calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: now))!
    }
    static func task(_ id: String = "auto-parent", order: TimeInterval = 0) -> GSDModel.Task {
        var task = LiveArchiveAtomicSupport.task()
        task.id = id
        task.completed = true
        task.completedAt = cutoff.addingTimeInterval(-60)
        task.savedAt = nil
        task.updatedAt = now.addingTimeInterval(order)
        return task
    }
    static func seed(_ f: CompletionAtomicFixture, task: GSDModel.Task,
                     generation: String? = "sweep-generation") async throws {
        try await f.repository.upsert(task)
        try await f.queue.enqueue(SyncQueueItem(
            id: "retained-write-\(task.id)", taskId: task.id, operation: .update,
            timestamp: 1, payload: task, status: .failed,
            serverDatasetGeneration: generation))
        try await f.queue.enqueue(SyncQueueItem(
            id: "retained-delete-\(task.id)", taskId: task.id, operation: .delete,
            timestamp: 2, payload: task, status: .failed,
            serverDatasetGeneration: generation))
    }
    static func store(_ f: CompletionAtomicFixture, gate: SavedMutationGate? = nil,
                      clock: @escaping @Sendable () -> Date,
                      wrappedQueue: Bool = false) -> TaskStore {
        let database = f.databases[0]
        let queue: any SyncQueueRepository
        if wrappedQueue { queue = AutoArchiveWrappedQueue(GRDBSyncQueueRepository(database)) }
        else { queue = GRDBSyncQueueRepository(database) }
        let ids = f.ids
        let store = TaskStore(
            repository: AutoArchiveSnapshotRepository(f.repository, gate: gate),
            smartViewRepository: GRDBSmartViewRepository(database),
            archiveRepository: GRDBArchiveRepository(database),
            trashRepository: GRDBTrashRepository(database),
            defaults: UserDefaults(suiteName: "auto-archive-current-\(UUID().uuidString)")!,
            clock: clock, newID: { ids.next() }, calendar: calendar,
            reminders: AutoArchiveReminders(f.effects), syncQueue: queue)
        store.archiveSettings = ArchiveSettings(autoEnabled: true, afterDays: 30)
        store.onMutation = { f.effects.mutation() }
        return store
    }
    static func perform(_ store: TaskStore, gate: SavedMutationGate? = nil) async -> String {
        let outcome: String
        do { try await store.runAutoArchiveSweep(); outcome = "success" }
        catch { outcome = String(describing: error) }
        await gate?.finished()
        return outcome
    }
    static func interleave(_ store: TaskStore, gate: SavedMutationGate,
                           edit: @MainActor () async throws -> Void) async throws -> String {
        let work = _Concurrency.Task { @MainActor in await perform(store, gate: gate) }
        do {
            let first = await gate.firstEvent()
            try #require(first == "snapshot")
            try await edit()
        } catch {
            await gate.release()
            _ = await work.value
            throw error
        }
        await gate.release()
        return await work.value
    }
}
