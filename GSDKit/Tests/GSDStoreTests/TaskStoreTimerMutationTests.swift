import Testing
import Foundation
import GRDB
import Synchronization
import GSDModel
@testable import GSDStore

private final class TimerCounter: Sendable {
    private let value = Mutex(0)
    func next() -> Int { value.withLock { $0 += 1; return $0 } }
    var count: Int { value.withLock { $0 } }
}

/// Reuses the existing two-real-snapshot scheduling barrier. Only the old split
/// fetch is held; the original atomic repository operation is forwarded unchanged.
private final class TimerReadRepository: TaskRepository {
    let base: GRDBTaskRepository
    let barrier: DependencyReadBarrier
    init(_ base: GRDBTaskRepository, barrier: DependencyReadBarrier) {
        self.base = base
        self.barrier = barrier
    }
    func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
    func fetchAll() async throws -> [GSDModel.Task] { try await base.fetchAll() }
    func fetch(id: String) async throws -> GSDModel.Task? {
        let snapshot = try await base.fetch(id: id)
        await barrier.afterSnapshotRead()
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
struct TaskStoreTimerMutationTests {
    enum Mode: String, CaseIterable, Sendable { case oneStore, twoStoresOneWriter, twoStoresSeparatePools }
    enum Operation: String, CaseIterable, Sendable { case start, stop }
    private enum WriterEvent: Equatable, Sendable { case held, attempt(Int), finished }
    private enum HeldWriterError: Error { case releaseNotObserved }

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

    private func fixture(
        _ mode: Mode = .oneStore,
        barrier: DependencyReadBarrier? = nil,
        noop: Bool = false,
        clock: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_700_000_120) }
    ) throws -> Fixture {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-timer-mutation-\(UUID().uuidString)")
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
        func store(_ database: AppDatabase) -> TaskStore {
            let base = GRDBTaskRepository(database)
            let repository: any TaskRepository
            if let barrier { repository = TimerReadRepository(base, barrier: barrier) }
            else { repository = base }
            let queue: any SyncQueueRepository = noop ? NoopSyncQueueRepository() : GRDBSyncQueueRepository(database)
            return TaskStore(
                repository: repository,
                smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database),
                trashRepository: GRDBTrashRepository(database),
                defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
                clock: clock, syncQueue: queue)
        }
        let first = store(databases[0])
        let second = mode == .oneStore ? first : store(databases.last!)
        return Fixture(databases: databases, stores: [first, second],
                       repository: GRDBTaskRepository(databases[0]),
                       queue: GRDBSyncQueueRepository(databases[0]), directory: directory)
    }

    private func task() -> GSDModel.Task {
        GSDModel.Task(id: "timer-parent", title: "Original", urgent: false, important: true,
                      createdAt: opened, updatedAt: opened)
    }

    /// Calls the product once; all retries, if any, belong to the original product.
    private func perform(_ operation: Operation, store: TaskStore, task: GSDModel.Task,
                         notes: String? = nil, barrier: DependencyReadBarrier? = nil) async -> String {
        let outcome: String
        do {
            switch operation {
            case .start: try await store.startTimer(task)
            case .stop: try await store.stopTimer(task, notes: notes)
            }
            outcome = "success"
        } catch let error as DatabaseError {
            outcome = "sqlite-\(error.extendedResultCode.rawValue)"
        } catch { outcome = String(describing: error) }
        await barrier?.operationFinished()
        return outcome
    }

    @Test(arguments: Operation.allCases, Mode.allCases)
    func competingTimerActionsAcknowledgeOnlyOneMutation(operation: Operation, mode: Mode) async throws {
        let barrier = DependencyReadBarrier()
        let fixture = try fixture(mode, barrier: barrier)
        defer { fixture.close() }
        var original = task()
        if operation == .stop {
            original.timeEntries = [TimeEntry(id: "current1", startedAt: opened, notes: "Before stop")]
        }
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }
        let input = original

        async let first = perform(operation, store: fixture.stores[0], task: input, notes: "First", barrier: barrier)
        async let second = perform(operation, store: fixture.stores[1], task: input, notes: "Second", barrier: barrier)
        let results = await (first, second)
        let outcomes = [results.0, results.1]
        let stored = try #require(try await fixture.repository.fetch(id: original.id))
        let pending = try await fixture.queue.pending()
        let expectedRefusal = operation == .start ? "alreadyRunning" : "notRunning"
        print("TIMER \(operation.rawValue) \(mode.rawValue): outcomes=\(outcomes), queue=\(pending.count), callbacks=\(callbacks); clientRetry=false")
        #expect(outcomes.filter { $0 == "success" }.count == 1)
        #expect(outcomes.filter { $0 == expectedRefusal }.count == 1)
        #expect(stored.timeEntries.count == 1)
        #expect(pending.count == 1 && pending.first?.payload == stored)
        #expect(callbacks == 1)
        switch operation {
        case .start:
            #expect(stored.timeEntries.first?.endedAt == nil)
            #expect(stored.timeEntries.first?.id.count == IDGenerator.Size.timeEntry)
        case .stop:
            #expect(stored.timeEntries.first?.id == "current1")
            #expect(stored.timeEntries.first?.endedAt == written)
            #expect(stored.timeEntries.first?.notes == (results.0 == "success" ? "First" : "Second"))
            #expect(stored.timeSpent == 2)
        }
    }

    @Test(arguments: Operation.allCases)
    func timerActionsDoNotRecreateDeletedParents(operation: Operation) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        var stale = task()
        if operation == .stop { stale.timeEntries = [TimeEntry(id: "removed1", startedAt: opened)] }
        try await fixture.repository.upsert(stale)
        try await fixture.repository.delete(id: stale.id)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        #expect(await perform(operation, store: fixture.stores[0], task: stale) == "success")

        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: Operation.allCases)
    func currentFieldsAndCurrentSessionUseOneClockReading(operation: Operation) async throws {
        let clockReads = TimerCounter()
        let fixture = try fixture(clock: {
            Date(timeIntervalSince1970: 1_700_000_119 + Double(clockReads.next()))
        })
        defer { fixture.close() }
        var stale = task()
        stale.timeEntries = [TimeEntry(id: "oldentry", startedAt: opened)]
        var current = stale
        current.title = "כותרת נוכחית"
        current.description = "Current multiline\nnotes"
        current.richContent = "{\"state\":{\"text\":\"שָׁלוֹם 👩‍💻\",\"checked\":true}}"
        current.subtasks = [Subtask(id: "child", title: "Current child")]
        current.dependencies = ["current-dependency"]
        current.completed = true
        current.completedAt = opened
        current.timeEntries[0].endedAt = opened.addingTimeInterval(59)
        current.timeEntries[0].notes = "Closed entry retained"
        current.timeSpent = 0
        if operation == .stop {
            current.timeEntries.append(TimeEntry(id: "newentry", startedAt: written.addingTimeInterval(-61)))
        }
        try await fixture.repository.upsert(current)
        let generation = SyncQueueItem(
            id: "generation-row", taskId: current.id, operation: .update, timestamp: 1,
            payload: current, status: .failed, serverDatasetGeneration: "timer-generation")
        try await fixture.queue.enqueue(generation)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }
        let notes = "סיום 👩‍💻\nשורה"

        #expect(await perform(operation, store: fixture.stores[0], task: stale, notes: notes) == "success")

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        var expected = current
        expected.updatedAt = written
        if operation == .start {
            let running = try #require(TimeTracking.runningEntry(stored.timeEntries))
            expected.timeEntries.append(TimeEntry(id: running.id, startedAt: written))
            #expect(running.id.count == IDGenerator.Size.timeEntry)
        } else {
            expected.timeEntries[1].endedAt = written
            expected.timeEntries[1].notes = notes
            expected.timeSpent = 2 // 59 + 61 seconds, sum first and then floor.
        }
        #expect(stored == expected)
        #expect(stored.richContent.map { Array($0.utf8) } == current.richContent.map { Array($0.utf8) })
        #expect(clockReads.count == 1)
        let rows = try await fixture.queue.all()
        #expect(rows.count == 2)
        #expect(rows.first { $0.id == generation.id } == generation)
        let update = try #require(rows.first { $0.id != generation.id })
        #expect(update.payload == stored)
        #expect(update.serverDatasetGeneration == "timer-generation")
        #expect(callbacks == 1)
    }

    @Test func savedStartRefusesButSavedStopPreservesTheCurrentSessionNotes() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task()
        var current = stale
        current.savedAt = opened
        current.timeEntries = [TimeEntry(id: "savedrun", startedAt: opened, notes: "Keep current notes")]
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            try await fixture.stores[0].startTimer(stale)
        }
        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0)
        try await fixture.stores[0].stopTimer(stale)

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(stored.savedAt == current.savedAt)
        #expect(stored.timeEntries.first?.notes == "Keep current notes")
        #expect(stored.timeEntries.first?.endedAt == written)
        #expect(stored.timeSpent == 2)
        #expect(try await fixture.queue.pending().count == 1)
        #expect(callbacks == 1)
    }

    @Test func noopQueuePreservesTheTimerRoundTripAndCallbacks() async throws {
        let fixture = try fixture(noop: true)
        defer { fixture.close() }
        let original = task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await fixture.stores[0].startTimer(original)
        try await fixture.stores[0].stopTimer(original, notes: "")

        let stored = try #require(try await fixture.repository.fetch(id: original.id))
        #expect(stored.timeEntries.count == 1)
        #expect(stored.timeEntries.first?.notes == "")
        #expect(stored.timeEntries.first?.startedAt == written)
        #expect(stored.timeEntries.first?.endedAt == written)
        #expect(stored.timeSpent == 0)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 2)
    }

    @Test func heldWriterStartReadsTheNewRowOnceAndCommitsOneBoundInterval() async throws {
        let clockReads = TimerCounter()
        let fixture = try fixture(.twoStoresSeparatePools, clock: {
            Date(timeIntervalSince1970: 1_700_000_119 + Double(clockReads.next()))
        })
        let release = DispatchSemaphore(value: 0)
        defer { release.signal(); fixture.close() }
        let original = task()
        try await fixture.repository.upsert(original)
        let binding = SyncQueueItem(
            id: "binding", taskId: original.id, operation: .update, timestamp: 1,
            payload: original, status: .failed, serverDatasetGeneration: "timer-generation")
        try await fixture.queue.enqueue(binding)
        let events = AsyncStream<WriterEvent>.makeStream()
        defer { events.continuation.finish() }
        let attempts = TimerCounter()
        try await fixture.databases[0].writer.writeWithoutTransaction { db in
            db.trace { event in
                if case .statement(let statement) = event, statement.sql == "BEGIN IMMEDIATE TRANSACTION" {
                    let attempt = attempts.next()
                    if attempt == 2 { release.signal() }
                    events.continuation.yield(.attempt(attempt))
                }
            }
        }
        var latest = original
        latest.title = "Current row committed by the lock holder"
        latest.richContent = "{\"state\":{\"checked\":true}}"
        let lockRow = latest
        let lockDatabase = fixture.databases[1]
        let holder = _Concurrency.Task.detached {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                DispatchQueue(label: "test.busy.timer.holder.\(UUID().uuidString)").async {
                    do {
                        try lockDatabase.writer.write { db in
                            try TaskRecord(lockRow).update(db)
                            events.continuation.yield(.held)
                            guard release.wait(timeout: .now() + 10) == .success else {
                                throw HeldWriterError.releaseNotObserved
                            }
                        }
                        cont.resume()
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
        var iterator = events.stream.makeAsyncIterator()
        #expect(await iterator.next() == .held)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }
        let operation = _Concurrency.Task { @MainActor in
            let result = await perform(.start, store: fixture.stores[0], task: original)
            events.continuation.yield(.finished)
            return result
        }
        while let event = await iterator.next() {
            if event == .attempt(2) { release.signal() }
            if event == .finished { break }
        }
        release.signal()
        try await holder.value
        let outcome = await operation.value
        let stored = try #require(try await fixture.repository.fetch(id: original.id))
        let rows = try await fixture.queue.all()
        print("TIMER held-writer: outcome=\(outcome), attempts=\(attempts.count), clockReads=\(clockReads.count), queue=\(rows.count), callbacks=\(callbacks); clientRetry=false")
        #expect(outcome == "success")
        #expect(attempts.count >= 2 && attempts.count <= 4)
        #expect(clockReads.count == 1)
        #expect(stored.title == latest.title && stored.richContent == latest.richContent)
        #expect(stored.timeEntries.count == 1)
        #expect(stored.timeEntries.first?.id.count == IDGenerator.Size.timeEntry)
        #expect(stored.timeEntries.first?.startedAt == written && stored.updatedAt == written)
        #expect(rows.count == 2)
        #expect(rows.first { $0.id == binding.id } == binding)
        #expect(rows.first { $0.id != binding.id }?.payload == stored)
        #expect(rows.allSatisfy { $0.serverDatasetGeneration == "timer-generation" })
        #expect(callbacks == 1)
    }
}
