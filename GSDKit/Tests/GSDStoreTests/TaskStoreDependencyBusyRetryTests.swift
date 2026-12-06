import Testing
import Foundation
import GRDB
import GSDModel
import Synchronization
@testable import GSDStore

@MainActor
struct TaskStoreDependencyBusyRetryTests {
    private enum Event: Equatable, Sendable {
        case held
        case attempt(Int)
        case finished
    }

    private final class AttemptCounter: Sendable {
        private let value = Mutex(0)
        func next() -> Int { value.withLock { $0 += 1; return $0 } }
        var count: Int { value.withLock { $0 } }
    }

    private struct Fixture: Sendable {
        let database: AppDatabase
        let lockDatabase: AppDatabase
        let repository: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let store: TaskStore
        let events: AsyncStream<Event>
        let continuation: AsyncStream<Event>.Continuation
        let attempts: AttemptCounter
        let release: DispatchSemaphore
        let holder: _Concurrency.Task<Void, Error>
        let directory: URL

        func close() {
            release.signal()
            continuation.finish()
            try? database.writer.close()
            try? lockDatabase.writer.close()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static func task(_ id: String) -> GSDModel.Task {
        GSDModel.Task(id: id, title: id, urgent: false, important: true,
                      createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func fixture(
        queueItems: [SyncQueueItem] = [],
        releaseOnAttempt: Int? = nil,
        lockedUpdate: @escaping @Sendable (Database) throws -> Void = { _ in },
        onAttempt: @escaping @Sendable (Int) -> Void = { _ in }
    ) async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsd-dependency-busy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("tasks.sqlite").path
        let database = try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration()))
        let lockDatabase = try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration()))
        let repository = GRDBTaskRepository(database)
        let queue = GRDBSyncQueueRepository(database)
        for row in [Self.task("A"), Self.task("B")] { try await repository.upsert(row) }
        for item in queueItems { try await queue.enqueue(item) }
        let events = AsyncStream<Event>.makeStream()
        let counter = AttemptCounter()
        let release = DispatchSemaphore(value: 0)
        try await database.writer.writeWithoutTransaction { db in
            db.trace { event in
                if case .statement(let statement) = event,
                   statement.sql == "BEGIN IMMEDIATE TRANSACTION" {
                    let attempt = counter.next()
                    onAttempt(attempt)
                    if releaseOnAttempt == attempt { release.signal() }
                    events.continuation.yield(.attempt(attempt))
                }
            }
        }
        let holder = _Concurrency.Task.detached {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                DispatchQueue(label: "test.busy.dep.holder.\(UUID().uuidString)").async {
                    do {
                        try lockDatabase.writer.write { db in
                            try lockedUpdate(db)
                            events.continuation.yield(.held)
                            // Dedicated OS thread avoids starving Swift's cooperative pool during parallel tests.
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
        let store = TaskStore(
            repository: repository,
            smartViewRepository: GRDBSmartViewRepository(database),
            archiveRepository: GRDBArchiveRepository(database),
            trashRepository: GRDBTrashRepository(database),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            clock: { Date(timeIntervalSince1970: 1_700_000_120) },
            syncQueue: queue)
        return Fixture(database: database, lockDatabase: lockDatabase, repository: repository,
                       queue: queue, store: store, events: events.stream,
                       continuation: events.continuation, attempts: counter, release: release,
                       holder: holder, directory: directory)
    }

    private enum HeldWriterError: Error { case releaseNotObserved }

    /// Calls the product exactly once. There is no test-client retry.
    private func start(_ fixture: Fixture) -> _Concurrency.Task<Void, Error> {
        _Concurrency.Task {
            do {
                try await fixture.store.addDependency("B", to: Self.task("A"))
                fixture.continuation.yield(.finished)
            } catch {
                fixture.continuation.yield(.finished)
                throw error
            }
        }
    }

    @Test func heldWriterIsRetriedWithoutClientRetry() async throws {
        var current = Self.task("A")
        current.title = "Edited while the other writer held its transaction"
        current.description = "Latest notes"
        current.richContent = "{\"document\":\"latest\"}"
        let expected = current
        let fixture = try await fixture(releaseOnAttempt: 2) { db in try TaskRecord(expected).update(db) }
        defer { fixture.close() }
        var events = fixture.events.makeAsyncIterator()
        #expect(await events.next() == .held)
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }
        let operation = start(fixture)
        while let event = await events.next() {
            if event == .attempt(2) { fixture.release.signal() }
            if event == .finished { break }
        }
        fixture.release.signal()
        try await fixture.holder.value
        try await operation.value

        let saved = try #require(try await fixture.repository.fetch(id: "A"))
        let queued = try await fixture.queue.pending()
        print("DEPENDENCY_RETRY success attempts=\(fixture.attempts.count)")
        #expect(fixture.attempts.count >= 2 && fixture.attempts.count <= 4)
        #expect(saved.dependencies == ["B"])
        #expect(saved.title == expected.title && saved.description == expected.description)
        #expect(saved.richContent == expected.richContent)
        #expect(queued.count == 1 && queued.first?.payload == saved)
        #expect(callbacks == 1)
    }

    @Test func exhaustedRetryReturnsBusyWithoutPartialWrites() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        var events = fixture.events.makeAsyncIterator()
        #expect(await events.next() == .held)
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }
        let operation = start(fixture)
        while let event = await events.next() {
            if event == .finished { break }
        }
        fixture.release.signal()
        try await fixture.holder.value
        do {
            try await operation.value
            Issue.record("A writer held for the entire retry budget must be reported to the caller")
        } catch let error as DatabaseError {
            print("DEPENDENCY_RETRY exhausted attempts=\(fixture.attempts.count) code=\(error.extendedResultCode.rawValue)")
            #expect(error.resultCode == .SQLITE_BUSY || error.resultCode == .SQLITE_LOCKED)
        }

        #expect(fixture.attempts.count == 4)
        #expect(try await fixture.repository.fetch(id: "A") == Self.task("A"))
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0)
    }

    @Test func cancellationStopsRetriesAndDelayedWrites() async throws {
        let cancelTarget = Mutex<_Concurrency.Task<Void, Error>?>(nil)
        let fixture = try await fixture(
            releaseOnAttempt: 2,
            onAttempt: { attempt in
                if attempt == 2 { cancelTarget.withLock { $0?.cancel() } }
            }
        )
        defer { fixture.close() }
        var events = fixture.events.makeAsyncIterator()
        #expect(await events.next() == .held)
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }
        let operation = start(fixture)
        cancelTarget.withLock { $0 = operation }
        while let event = await events.next() {
            if event == .finished { break }
        }
        fixture.release.signal()
        try await fixture.holder.value
        await #expect(throws: CancellationError.self) { try await operation.value }
        // Observe beyond the complete 70ms production backoff budget after cancellation.
        try await _Concurrency.Task.sleep(for: .milliseconds(100))

        print("DEPENDENCY_RETRY cancelled attempts=\(fixture.attempts.count)")
        #expect(fixture.attempts.count == 2)
        #expect(try await fixture.repository.fetch(id: "A") == Self.task("A"))
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0)
    }

    @Test func retryRevalidatesTheGraphAfterTheWriterCommits() async throws {
        var blocker = Self.task("B")
        blocker.dependencies = ["A"]
        let updated = blocker
        let fixture = try await fixture(releaseOnAttempt: 2) { db in try TaskRecord(updated).update(db) }
        defer { fixture.close() }
        var events = fixture.events.makeAsyncIterator()
        #expect(await events.next() == .held)
        let operation = start(fixture)
        while let event = await events.next() {
            if event == .attempt(2) { fixture.release.signal() }
            if event == .finished { break }
        }
        fixture.release.signal()
        try await fixture.holder.value
        await #expect(throws: DependencyError.cycle) { try await operation.value }

        print("DEPENDENCY_RETRY graph-revalidated attempts=\(fixture.attempts.count)")
        #expect(fixture.attempts.count >= 2 && fixture.attempts.count <= 4)
        #expect(try await fixture.repository.fetch(id: "A")?.dependencies == [])
        #expect(try await fixture.repository.fetch(id: "B")?.dependencies == ["A"])
        #expect(try await fixture.queue.all().isEmpty)
    }

    @Test func retryRevalidatesGenerationAfterTheWriterCommits() async throws {
        let first = SyncQueueItem(id: "first", taskId: "A", operation: .update, timestamp: 1,
                                  payload: Self.task("A"), status: .failed,
                                  serverDatasetGeneration: "first-generation")
        let second = SyncQueueItem(id: "second", taskId: "A", operation: .update, timestamp: 2,
                                   payload: Self.task("A"), status: .failed,
                                   serverDatasetGeneration: "second-generation")
        let fixture = try await fixture(queueItems: [first], releaseOnAttempt: 2) { db in
            try SyncQueueRecord(second).save(db)
        }
        defer { fixture.close() }
        var events = fixture.events.makeAsyncIterator()
        #expect(await events.next() == .held)
        let operation = start(fixture)
        while let event = await events.next() {
            if event == .attempt(2) { fixture.release.signal() }
            if event == .finished { break }
        }
        fixture.release.signal()
        try await fixture.holder.value
        await #expect(throws: SyncQueueGenerationError.conflictingGenerations) {
            try await operation.value
        }

        print("DEPENDENCY_RETRY generation-revalidated attempts=\(fixture.attempts.count)")
        #expect(fixture.attempts.count >= 2 && fixture.attempts.count <= 4)
        #expect(try await fixture.repository.fetch(id: "A") == Self.task("A"))
        #expect(try await fixture.queue.all().count == 2)
    }
}
