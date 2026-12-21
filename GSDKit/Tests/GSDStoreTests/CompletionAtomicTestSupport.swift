import Foundation
import GRDB
import Synchronization
import GSDModel
@testable import GSDStore

final class CompletionIDSequence: Sendable {
    private let value = Mutex(0)
    func next() -> String {
        value.withLock { value in
            value += 1
            return "completion-child-\(value)"
        }
    }
    var count: Int { value.withLock { $0 } }
}

@MainActor
final class CompletionEffects {
    var events: [String] = []
    var scheduled: [GSDModel.Task] = []
    var snapshot: (() throws -> [String])?
    var observedRows: [[String]] = []
    var snapshotErrors: [String] = []
    var onMutation: (() -> Void)?

    func record(_ event: String) {
        events.append(event)
        if let snapshot {
            do { observedRows.append(try snapshot()) }
            catch { snapshotErrors.append(String(describing: error)) }
        }
    }
    func mutation() {
        record("mutation")
        onMutation?()
    }
}

@MainActor
private final class CompletionReminders: ReminderScheduling {
    let effects: CompletionEffects
    init(_ effects: CompletionEffects) { self.effects = effects }
    func schedule(_ task: GSDModel.Task) async {
        effects.scheduled.append(task)
        effects.record("schedule:\(task.id)")
    }
    func cancel(taskID: String) async { effects.record("cancel:\(taskID)") }
    func cancelAll() async { effects.record("cancelAll") }
    func requestAuthorizationIfNeeded() async -> Bool { true }
    func setBadge(_ count: Int) async {}
}

private final class CompletionWrappedQueue: SyncQueueRepository {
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
struct CompletionAtomicFixture {
    let databases: [AppDatabase]
    let stores: [TaskStore]
    let repository: GRDBTaskRepository
    let queue: GRDBSyncQueueRepository
    let effects: CompletionEffects
    let ids: CompletionIDSequence
    let directory: URL?

    static func make(
        _ mode: SavedWriterMode = .oneStore, gate: SavedMutationGate? = nil,
        barrier: DependencyReadBarrier? = nil, queueKind: SavedQueueKind = .original,
        clock: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_700_000_120) },
        newID: (@Sendable () -> String)? = nil
    ) throws -> Self {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-completion-atomic-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: owned, withIntermediateDirectories: true)
            let path = owned.appendingPathComponent("tasks.sqlite").path
            databases = [
                try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration())),
                try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration()))
            ]
            directory = owned
        } else {
            databases = [try AppDatabase.inMemory()]
            directory = nil
        }
        let effects = CompletionEffects()
        let ids = CompletionIDSequence()
        let makeID: @Sendable () -> String
        if let newID { makeID = newID } else { makeID = { ids.next() } }
        func store(_ database: AppDatabase, gate: SavedMutationGate?) -> TaskStore {
            let repository = SavedMutationRepository(GRDBTaskRepository(database), gate: gate, barrier: barrier)
            let queue: any SyncQueueRepository
            switch queueKind {
            case .original: queue = GRDBSyncQueueRepository(database)
            case .noop: queue = NoopSyncQueueRepository()
            case .wrapped: queue = CompletionWrappedQueue(GRDBSyncQueueRepository(database))
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let store = TaskStore(
                repository: repository, smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database), trashRepository: GRDBTrashRepository(database),
                defaults: UserDefaults(suiteName: "completion-atomic-\(UUID().uuidString)")!,
                clock: clock, newID: makeID, calendar: calendar,
                reminders: CompletionReminders(effects), syncQueue: queue)
            store.onMutation = { effects.mutation() }
            return store
        }
        let first = store(databases[0], gate: gate)
        let second = mode == .oneStore ? first : store(databases.last!, gate: nil)
        return Self(databases: databases, stores: [first, second],
                    repository: GRDBTaskRepository(databases[0]), queue: GRDBSyncQueueRepository(databases[0]),
                    effects: effects, ids: ids, directory: directory)
    }

    func close() {
        for database in databases { try? database.writer.close() }
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    func snapshot() async throws -> [String: [String]] {
        try await databases[0].writer.read { db in
            [
                "tasks": try Row.fetchAll(db, sql: "SELECT * FROM tasks ORDER BY id").map(\.description),
                "queue": try Row.fetchAll(db, sql: "SELECT * FROM syncQueue ORDER BY id").map(\.description),
                "trash": try Row.fetchAll(db, sql: "SELECT * FROM deletedTasks ORDER BY id").map(\.description)
            ]
        }
    }

    static func task() -> GSDModel.Task {
        var task = SavedAtomicFixture.task()
        task.id = "completion-parent"
        task.parentTaskId = "original-root"
        task.subtasks = [
            Subtask(id: "first-child", title: "ראשון", completed: true),
            Subtask(id: "second-child", title: "Second", completed: false)
        ]
        task.estimatedMinutes = 25
        task.focusDate = "2023-11-14"
        task.focusRank = 2
        return task
    }

    static func perform(_ store: TaskStore, task: GSDModel.Task,
                        gate: SavedMutationGate? = nil,
                        barrier: DependencyReadBarrier? = nil) async -> String {
        let result: String
        do { try await store.toggleComplete(task); result = "success" }
        catch { result = String(describing: error) }
        await gate?.finished()
        await barrier?.operationFinished()
        return result
    }
}

/// This is an injected SQLite error, not a real lock/load experiment.
/// GRDB forwards DatabaseError's result code from SQL functions to SQLite.
final class CompletionTransientProbe: Sendable {
    private let observations = Mutex<[[String]]>([])
    func observe(_ values: [String]) throws {
        let count = observations.withLock { rows in rows.append(values); return rows.count }
        if count == 1 {
            throw DatabaseError(resultCode: .SQLITE_BUSY, message: "synthetic completion retry")
        }
    }
    var rows: [[String]] { observations.withLock { $0 } }
}
