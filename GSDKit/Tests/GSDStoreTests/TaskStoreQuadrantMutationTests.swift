import Testing
import Foundation
import GRDB
import GSDModel
@testable import GSDStore

/// Schedules an actual old row read before another committed action. The atomic
/// implementation needs no split read; its completed move is also a valid first event.
private actor QuadrantReadGate {
    private var event: String?
    private var eventWaiter: CheckedContinuation<String, Never>?
    private var snapshotWaiter: CheckedContinuation<Void, Never>?
    private var captured = false
    private var released = false

    func afterSnapshotRead() async {
        guard !captured else { return }
        captured = true
        publish("snapshot-read")
        guard !released else { return }
        await withCheckedContinuation { snapshotWaiter = $0 }
    }
    func moveFinished() { publish("move-finished") }
    func firstEvent() async -> String {
        if let event { return event }
        return await withCheckedContinuation { eventWaiter = $0 }
    }
    func release() {
        released = true
        let pending = snapshotWaiter
        snapshotWaiter = nil
        pending?.resume()
    }
    private func publish(_ value: String) {
        guard event == nil else { return }
        event = value
        let pending = eventWaiter
        eventWaiter = nil
        pending?.resume(returning: value)
    }
}

/// Scheduling only: all row and queue work remains in the original GRDB implementation.
private final class QuadrantReadRepository: TaskRepository {
    let base: GRDBTaskRepository
    let gate: QuadrantReadGate
    init(_ base: GRDBTaskRepository, gate: QuadrantReadGate) { self.base = base; self.gate = gate }

    func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
    func fetchAll() async throws -> [GSDModel.Task] { try await base.fetchAll() }
    func fetch(id: String) async throws -> GSDModel.Task? {
        let snapshot = try await base.fetch(id: id)
        await gate.afterSnapshotRead()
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
    func replaceAll(_ tasks: [GSDModel.Task], queueing items: [SyncQueueItem], sparing spared: Set<String>,
                    deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem) async throws {
        try await base.replaceAll(tasks, queueing: items, sparing: spared, deletingLeftOut: makeDelete)
    }
    func mutateTaskAndEnqueue(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (GSDModel.Task, [GSDModel.Task]) throws -> GSDModel.Task?,
        makeQueueItem: @Sendable (GSDModel.Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: GSDModel.Task, enqueued: Bool)? {
        try await base.mutateTaskAndEnqueue(id: id, includingTaskGraph: includingTaskGraph,
                                            queue: queue, transform: transform, makeQueueItem: makeQueueItem)
    }
    func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
}

@MainActor
struct TaskStoreQuadrantMutationTests {
    enum Mode: String, CaseIterable, Sendable { case oneStore, twoStoresOneWriter, twoStoresSeparatePools }
    enum OtherAction: String, CaseIterable, Sendable { case addChild, deleteParent }
    private enum QueueKind { case original, noop, wrapped }

    /// A custom async queue cannot be silently bypassed by an atomic database write.
    private final class WrappedQueue: SyncQueueRepository {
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

    private struct Fixture {
        let databases: [AppDatabase]
        let stores: [TaskStore]
        let repository: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let directory: URL?
        func close() {
            for database in databases { try? database.writer.close() }
            if let directory { try? FileManager.default.removeItem(at: directory) }
        }
    }

    private let opened = Date(timeIntervalSince1970: 1_700_000_000)
    private let written = Date(timeIntervalSince1970: 1_700_000_120)

    private func fixture(_ mode: Mode = .oneStore, gate: QuadrantReadGate? = nil,
                         queueKind: QueueKind = .original) throws -> Fixture {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-quadrant-mutation-\(UUID().uuidString)")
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
        func store(_ database: AppDatabase, gate: QuadrantReadGate?) -> TaskStore {
            let base = GRDBTaskRepository(database)
            let repository: any TaskRepository
            if let gate { repository = QuadrantReadRepository(base, gate: gate) }
            else { repository = base }
            let queue: any SyncQueueRepository
            switch queueKind {
            case .original: queue = GRDBSyncQueueRepository(database)
            case .noop: queue = NoopSyncQueueRepository()
            case .wrapped: queue = WrappedQueue(GRDBSyncQueueRepository(database))
            }
            return TaskStore(
                repository: repository,
                smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database),
                trashRepository: GRDBTrashRepository(database),
                defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
                clock: { Date(timeIntervalSince1970: 1_700_000_120) },
                newID: { "other-child" }, syncQueue: queue)
        }
        let first = store(databases[0], gate: gate)
        let second = mode == .oneStore ? first : store(databases.last!, gate: nil)
        return Fixture(databases: databases, stores: [first, second],
                       repository: GRDBTaskRepository(databases[0]),
                       queue: GRDBSyncQueueRepository(databases[0]), directory: directory)
    }

    private func task() -> GSDModel.Task {
        GSDModel.Task(id: "parent", title: "Original", urgent: false, important: true,
                      createdAt: opened, updatedAt: opened)
    }

    @Test func movingAnOldCallerPreservesCurrentFieldsAndSavedState() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task()
        var current = stale
        current.title = "כותרת עדכנית"
        current.description = "Current notes"
        current.richContent = "{\"state\":{\"checked\":true}}"
        current.savedAt = opened
        current.completed = true
        current.completedAt = opened
        current.subtasks = [Subtask(id: "latest-child", title: "Latest child")]
        current.dependencies = ["latest-dependency"]
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await fixture.stores[0].move(stale, to: .urgentNotImportant)

        var expected = current
        expected.urgent = true; expected.important = false; expected.updatedAt = written
        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        let pending = try await fixture.queue.pending()
        #expect(stored == expected)
        #expect(stored.richContent == current.richContent)
        #expect(pending.count == 1 && pending.first?.payload == stored)
        #expect(callbacks == 1)
    }

    @Test func movingDeletedParentDoesNotRecreateIt() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task()
        try await fixture.repository.upsert(stale)
        try await fixture.repository.delete(id: stale.id)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await fixture.stores[0].move(stale, to: .urgentImportant)

        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    @Test func sameQuadrantRetainsTheOriginalTimestampAndQueueContract() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = task()
        try await fixture.repository.upsert(current)

        try await fixture.stores[0].move(current, to: current.quadrant)

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(stored.quadrant == current.quadrant)
        #expect(stored.updatedAt == written)
        #expect(try await fixture.queue.pending().count == 1)
    }

    @Test func noopQueueStillMovesAndNotifies() async throws {
        let fixture = try fixture(queueKind: .noop)
        defer { fixture.close() }
        let current = task()
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await fixture.stores[0].move(current, to: .urgentImportant)

        #expect(try await fixture.repository.fetch(id: current.id)?.quadrant == .urgentImportant)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 1)
    }

    @Test func unsupportedCustomQueueFailsWithoutWrites() async throws {
        let fixture = try fixture(queueKind: .wrapped)
        defer { fixture.close() }
        let current = task()
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            try await fixture.stores[0].move(current, to: .urgentImportant)
        }

        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    private func moveOnce(_ store: TaskStore, task: GSDModel.Task,
                          gate: QuadrantReadGate) async -> String {
        let outcome: String
        do { try await store.move(task, to: .urgentImportant); outcome = "success" }
        catch { outcome = String(describing: error) }
        await gate.moveFinished()
        return outcome
    }

    @Test(arguments: OtherAction.allCases, Mode.allCases)
    func moveDoesNotOverwriteACommittedChildOrRestoreADeletedParent(action: OtherAction, mode: Mode) async throws {
        let gate = QuadrantReadGate()
        let fixture = try fixture(mode, gate: gate)
        defer { fixture.close() }
        let original = task()
        try await fixture.repository.upsert(original)
        let moving = _Concurrency.Task { @MainActor in
            await moveOnce(fixture.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        let otherOutcome: String
        do {
            switch action {
            case .addChild:
                try await fixture.stores[1].addSubtask(to: original, title: "Other committed action")
            case .deleteParent:
                try await fixture.stores[1].delete(original)
            }
            otherOutcome = "success"
        } catch { otherOutcome = String(describing: error) }
        await gate.release()
        let moveOutcome = await moving.value
        let stored = try await fixture.repository.fetch(id: original.id)
        let pending = try await fixture.queue.pending()
        print("QUADRANT \(action.rawValue) \(mode.rawValue): gate=\(event); move=\(moveOutcome), other=\(otherOutcome); clientRetry=false")
        #expect(moveOutcome == "success" && otherOutcome == "success")
        switch action {
        case .addChild:
            let task = try #require(stored)
            #expect(task.quadrant == .urgentImportant)
            #expect(task.subtasks.map(\.id) == ["other-child"])
            #expect(pending.count == 2)
            #expect(pending.contains { $0.payload == task })
        case .deleteParent:
            #expect(stored == nil)
            #expect(pending.count == 1 && pending.first?.operation == .delete)
        }
    }
}
