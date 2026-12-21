import Testing
import Foundation
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreAtomicDependencyTransactionTests {
    private func task(_ id: String, dependencies: [String] = []) -> GSDModel.Task {
        GSDModel.Task(id: id, title: id, urgent: false, important: true,
                      createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
                      dependencies: dependencies)
    }

    private func store(_ db: AppDatabase, queue: any SyncQueueRepository,
                       repository: (any TaskRepository)? = nil) -> TaskStore {
        TaskStore(
            repository: repository ?? GRDBTaskRepository(db),
            smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db),
            trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            clock: { Date(timeIntervalSince1970: 1_700_000_120) },
            syncQueue: queue)
    }

    private func seed(_ repository: GRDBTaskRepository, a: GSDModel.Task? = nil) async throws {
        try await repository.upsert(a ?? task("A"))
        try await repository.upsert(task("B"))
    }

    private func bound(_ id: String, generation: String) -> SyncQueueItem {
        SyncQueueItem(id: id, taskId: "A", operation: .create, timestamp: 1,
                      payload: task("A"), status: .failed,
                      serverDatasetGeneration: generation)
    }

    private func failQueueInserts(_ db: AppDatabase) async throws {
        try await db.writer.write { database in
            try database.execute(sql: """
                CREATE TRIGGER atomic_dependency_fail_queue
                BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'A'
                BEGIN SELECT RAISE(ABORT, 'synthetic queue failure'); END
                """)
        }
    }

    @Test func pendingAndFailedGenerationIsInheritedInsideTheTransaction() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)
        try await queue.enqueue(bound("bound", generation: "original-generation"))

        try await store(db, queue: queue).addDependency("B", to: task("A"))

        let all = try await queue.all()
        let update = try #require(all.first { $0.id != "bound" })
        #expect(all.count == 2)
        #expect(update.serverDatasetGeneration == "original-generation")
        #expect(update.payload == (try await repository.fetch(id: "A")))
    }

    @Test func conflictingGenerationsLeaveTaskAndOutboxUnchanged() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)
        let first = bound("bound-one", generation: "first-generation")
        let second = bound("bound-two", generation: "second-generation")
        try await queue.enqueue(first)
        try await queue.enqueue(second)

        await #expect(throws: SyncQueueGenerationError.conflictingGenerations) {
            try await store(db, queue: queue).addDependency("B", to: task("A"))
        }

        #expect(try await repository.fetch(id: "A") == task("A"))
        #expect(try await queue.all().count == 2)
    }

    @Test func rowWriteFailureRollsBackItsNewQueueItem() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)
        try await db.writer.write { database in
            try database.execute(sql: """
                CREATE TRIGGER atomic_dependency_fail_row
                BEFORE UPDATE ON tasks WHEN NEW.id = 'A'
                BEGIN SELECT RAISE(ABORT, 'synthetic row failure'); END
                """)
        }
        let store = store(db, queue: queue)
        var callbacks = 0
        store.onMutation = { callbacks += 1 }

        await #expect(throws: DatabaseError.self) {
            try await store.addDependency("B", to: task("A"))
        }

        #expect(try await repository.fetch(id: "A") == task("A"))
        #expect(try await queue.all().isEmpty)
        #expect(callbacks == 0)
    }

    @Test func boundQueueFailureDoesNotWriteTheTask() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)
        try await queue.enqueue(bound("bound", generation: "original-generation"))
        try await failQueueInserts(db)
        let store = store(db, queue: queue)
        var callbacks = 0
        store.onMutation = { callbacks += 1 }

        await #expect(throws: DatabaseError.self) {
            try await store.addDependency("B", to: task("A"))
        }

        #expect(try await repository.fetch(id: "A") == task("A"))
        #expect(try await queue.all().count == 1)
        #expect(callbacks == 0)
    }

    @Test func unboundQueueFailureKeepsOriginalBestEffortBehavior() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)
        try await failQueueInserts(db)
        let store = store(db, queue: queue)
        var callbacks = 0
        store.onMutation = { callbacks += 1 }

        try await store.addDependency("B", to: task("A"))

        #expect(try await repository.fetch(id: "A")?.dependencies == ["B"])
        #expect(try await queue.all().isEmpty)
        #expect(callbacks == 0)
    }

    @Test func noopQueueMutatesAndNotifiesWithoutPersistentOutbox() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        try await seed(repository)
        let store = store(db, queue: NoopSyncQueueRepository())
        var callbacks = 0
        store.onMutation = { callbacks += 1 }

        try await store.addDependency("B", to: task("A"))

        #expect(try await repository.fetch(id: "A")?.dependencies == ["B"])
        #expect(try await GRDBSyncQueueRepository(db).all().isEmpty)
        #expect(callbacks == 1)
    }

    @Test func mismatchedQueueWriterFailsClearly() async throws {
        let db = try AppDatabase.inMemory()
        let other = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(other)
        try await seed(repository)

        await #expect(throws: AtomicTaskMutationError.mismatchedQueue) {
            try await store(db, queue: queue).addDependency("B", to: task("A"))
        }

        #expect(try await repository.fetch(id: "A") == task("A"))
        #expect(try await queue.all().isEmpty)
        #expect(try await GRDBSyncQueueRepository(db).all().isEmpty)
    }

    @Test func unknownQueueFailsClearlyInsteadOfBypassingItsWrites() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)

        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            try await store(db, queue: ForwardingDependencyQueue(base: queue))
                .addDependency("B", to: task("A"))
        }

        #expect(try await repository.fetch(id: "A") == task("A"))
        #expect(try await queue.all().isEmpty)
    }

    @Test func unknownRepositoryRequiresAnAtomicImplementation() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        try await seed(repository)

        await #expect(throws: AtomicTaskMutationError.unsupportedRepository) {
            try await store(db, queue: queue,
                            repository: LegacyDependencyRepository(base: repository))
                .addDependency("B", to: task("A"))
        }

        #expect(try await repository.fetch(id: "A") == task("A"))
        #expect(try await queue.all().isEmpty)
    }

    @Test func duplicateEdgeDoesNotInspectConflictingQueueGenerations() async throws {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        let current = task("A", dependencies: ["B"])
        try await seed(repository, a: current)
        try await queue.enqueue(bound("bound-one", generation: "first-generation"))
        try await queue.enqueue(bound("bound-two", generation: "second-generation"))

        try await store(db, queue: queue).addDependency("B", to: task("A"))

        #expect(try await repository.fetch(id: "A") == current)
        #expect(try await queue.all().count == 2)
    }
}

private struct ForwardingDependencyQueue: SyncQueueRepository {
    let base: GRDBSyncQueueRepository
    func enqueue(_ item: SyncQueueItem) async throws { try await base.enqueue(item) }
    func pending() async throws -> [SyncQueueItem] { try await base.pending() }
    func update(_ item: SyncQueueItem) async throws { try await base.update(item) }
    func remove(id: String) async throws { try await base.remove(id: id) }
    func enqueueClearingWrites(_ item: SyncQueueItem) async throws { try await base.enqueueClearingWrites(item) }
    func enqueueIfLive(_ item: SyncQueueItem) async throws -> Bool { try await base.enqueueIfLive(item) }
    func allTaskIds() async throws -> Set<String> { try await base.allTaskIds() }
    func all() async throws -> [SyncQueueItem] { try await base.all() }
}

/// A supported legacy read/write repository without the new atomic capability.
private final class LegacyDependencyRepository: TaskRepository {
    let base: GRDBTaskRepository
    init(base: GRDBTaskRepository) { self.base = base }
    func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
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
    func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
}
