import Foundation
import GRDB
import Synchronization
import GSDModel
@testable import GSDStore

enum SavedWriterMode: String, CaseIterable, Sendable {
    case oneStore, twoStoresOneWriter, twoStoresSeparatePools
}

enum SavedAtomicAction: String, CaseIterable, Sendable {
    case save, returnToMatrix, undo
}

enum SavedQueueKind: Sendable { case original, noop, wrapped }

final class SavedClockCounter: Sendable {
    private let value = Mutex(0)
    func next() -> Int { value.withLock { $0 += 1; return $0 } }
    var count: Int { value.withLock { $0 } }
}

/// Holds either a real pre-write read or the completion of a real committed write.
/// The latter permits a different store to commit before the first caller resumes.
actor SavedMutationGate {
    enum Point: Sendable { case snapshot, committed }
    let point: Point
    private var first: String?
    private var firstWaiter: CheckedContinuation<String, Never>?
    private var held: CheckedContinuation<Void, Never>?
    private var captured = false
    private var released = false

    init(_ point: Point) { self.point = point }
    func pause(at point: Point) async {
        guard point == self.point, !captured else { return }
        captured = true
        publish(point == .snapshot ? "snapshot" : "committed")
        guard !released else { return }
        await withCheckedContinuation { held = $0 }
    }
    func finished() { publish("finished") }
    func firstEvent() async -> String {
        if let first { return first }
        return await withCheckedContinuation { firstWaiter = $0 }
    }
    func release() {
        released = true
        let pending = held
        held = nil
        pending?.resume()
    }
    private func publish(_ event: String) {
        guard first == nil else { return }
        first = event
        let pending = firstWaiter
        firstWaiter = nil
        pending?.resume(returning: event)
    }
}

/// Scheduling adapter only. Every data operation delegates to the original repository.
final class SavedMutationRepository: TaskRepository {
    let base: GRDBTaskRepository
    let gate: SavedMutationGate?
    let barrier: DependencyReadBarrier?
    init(_ base: GRDBTaskRepository, gate: SavedMutationGate? = nil,
         barrier: DependencyReadBarrier? = nil) {
        self.base = base; self.gate = gate; self.barrier = barrier
    }
    func upsert(_ task: GSDModel.Task) async throws {
        try await base.upsert(task)
        await gate?.pause(at: .committed)
    }
    func fetchAll() async throws -> [GSDModel.Task] { try await base.fetchAll() }
    func fetch(id: String) async throws -> GSDModel.Task? {
        let snapshot = try await base.fetch(id: id)
        await gate?.pause(at: .snapshot)
        await barrier?.afterSnapshotRead()
        return snapshot
    }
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
    func replaceAll(_ tasks: [GSDModel.Task], queueing items: [SyncQueueItem],
                    deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem) async throws {
        try await base.replaceAll(tasks, queueing: items, deletingLeftOut: makeDelete)
    }
    func mutateTaskAndEnqueue(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (GSDModel.Task, [GSDModel.Task]) throws -> GSDModel.Task?,
        makeQueueItem: @Sendable (GSDModel.Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: GSDModel.Task, enqueued: Bool)? {
        let result = try await base.mutateTaskAndEnqueue(
            id: id, includingTaskGraph: includingTaskGraph, queue: queue,
            transform: transform, makeQueueItem: makeQueueItem)
        if result != nil { await gate?.pause(at: .committed) }
        return result
    }
    func mutateTaskAndInsertSuccessor(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (GSDModel.Task) throws -> (task: GSDModel.Task, successor: GSDModel.Task?),
        makeQueueItem: @Sendable (GSDModel.Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: GSDModel.Task, enqueued: Bool, successor: GSDModel.Task?, successorEnqueued: Bool)? {
        let result = try await base.mutateTaskAndInsertSuccessor(
            id: id, queue: queue, transform: transform, makeQueueItem: makeQueueItem)
        if result != nil { await gate?.pause(at: .committed) }
        return result
    }
    func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
}

private final class SavedWrappedQueue: SyncQueueRepository {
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
struct SavedAtomicFixture {
    let databases: [AppDatabase]
    let stores: [TaskStore]
    let repository: GRDBTaskRepository
    let queue: GRDBSyncQueueRepository
    let reminders: [RecordingReminderScheduler]
    let directory: URL?

    static func make(
        _ mode: SavedWriterMode = .oneStore, gate: SavedMutationGate? = nil,
        barrier: DependencyReadBarrier? = nil, queueKind: SavedQueueKind = .original,
        clock: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_700_000_120) }
    ) throws -> Self {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-saved-atomic-\(UUID().uuidString)")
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
        func store(_ database: AppDatabase, gate: SavedMutationGate?,
                   reminders: RecordingReminderScheduler) -> TaskStore {
            let repository = SavedMutationRepository(GRDBTaskRepository(database), gate: gate, barrier: barrier)
            let queue: any SyncQueueRepository
            switch queueKind {
            case .original: queue = GRDBSyncQueueRepository(database)
            case .noop: queue = NoopSyncQueueRepository()
            case .wrapped: queue = SavedWrappedQueue(GRDBSyncQueueRepository(database))
            }
            return TaskStore(
                repository: repository, smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database), trashRepository: GRDBTrashRepository(database),
                defaults: UserDefaults(suiteName: "saved-atomic-\(UUID().uuidString)")!,
                clock: clock, newID: { "concurrent-child" }, reminders: reminders, syncQueue: queue)
        }
        let firstReminders = RecordingReminderScheduler()
        let first = store(databases[0], gate: gate, reminders: firstReminders)
        let secondReminders = RecordingReminderScheduler()
        let second = mode == .oneStore ? first : store(databases.last!, gate: nil, reminders: secondReminders)
        return Self(databases: databases, stores: [first, second],
                    repository: GRDBTaskRepository(databases[0]), queue: GRDBSyncQueueRepository(databases[0]),
                    reminders: mode == .oneStore ? [firstReminders] : [firstReminders, secondReminders],
                    directory: directory)
    }

    func close() {
        for database in databases { try? database.writer.close() }
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    static func task(saved: Bool = false) -> GSDModel.Task {
        let opened = Date(timeIntervalSince1970: 1_700_000_000)
        return GSDModel.Task(
            id: "saved-parent", title: "Current title", description: "Original note",
            urgent: false, important: true, createdAt: opened, updatedAt: opened,
            dueDate: opened.addingTimeInterval(3600), recurrence: .weekly, tags: ["retain"],
            dependencies: ["retain-prerequisite"], notificationSent: true,
            lastNotificationAt: opened, snoozedUntil: opened.addingTimeInterval(7200),
            timeSpent: 2,
            timeEntries: [TimeEntry(id: "closed", startedAt: opened.addingTimeInterval(-120), endedAt: opened)],
            savedAt: saved ? opened : nil, richContent: "{\"state\":{\"answer\":\"תשובה\",\"checked\":true}}")
    }

    static func binding(_ task: GSDModel.Task, id: String = "binding",
                        generation: String = "saved-generation") -> SyncQueueItem {
        SyncQueueItem(id: id, taskId: task.id, operation: .update, timestamp: 1,
                      payload: task, status: .failed, serverDatasetGeneration: generation)
    }

    static func perform(
        _ action: SavedAtomicAction, store: TaskStore, task: GSDModel.Task,
        gate: SavedMutationGate? = nil, barrier: DependencyReadBarrier? = nil
    ) async -> (outcome: String, token: GSDModel.Task?) {
        let outcome: String
        var token: GSDModel.Task?
        do {
            switch action {
            case .save: token = try await store.moveToSaved(task)
            case .returnToMatrix:
                try await store.returnToMatrix(id: task.id, quadrant: .urgentNotImportant, dueDate: nil)
            case .undo: try await store.undoMoveToSaved(task)
            }
            outcome = "success"
        } catch let error as TaskStoreError {
            outcome = String(describing: error)
        } catch {
            outcome = "unexpected: \(error)"
        }
        await gate?.finished()
        await barrier?.operationFinished()
        return (outcome, token)
    }
}

/// Observes transaction boundaries only; it never delays or retries a product operation.
final class SavedWriterTrace: Sendable {
    private struct Entry: Codable, Sendable {
        let writer: Int
        let kind: String
        let sql: String
        let elapsedNanoseconds: UInt64
        let profileSeconds: Double?
    }
    private let origin = DispatchTime.now().uptimeNanoseconds
    private let entries = Mutex<[Entry]>([])

    func record(_ event: Database.TraceEvent, writer: Int) {
        let sql: String
        let kind: String
        let duration: Double?
        switch event {
        case .statement(let statement):
            sql = statement.sql
            kind = "statement"
            duration = nil
        case .profile(let statement, let seconds):
            sql = statement.sql
            kind = "profile"
            duration = seconds
        }
        guard sql.hasPrefix("BEGIN ") || sql.hasPrefix("COMMIT") || sql.hasPrefix("ROLLBACK") else {
            return
        }
        let entry = Entry(writer: writer, kind: kind, sql: sql,
                          elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - origin,
                          profileSeconds: duration)
        entries.withLock { $0.append(entry) }
    }

    func report(mode: SavedWriterMode) throws {
        let observed = entries.withLock { $0.sorted { $0.elapsedNanoseconds < $1.elapsedNanoseconds } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(observed)
        print("SAVED_TRACE \(mode.rawValue) \(String(decoding: data, as: UTF8.self))")
    }
}
