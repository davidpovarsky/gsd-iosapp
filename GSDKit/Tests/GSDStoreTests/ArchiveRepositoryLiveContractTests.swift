import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct ArchiveRepositoryLiveContractTests {
    enum ChangedField: String, CaseIterable, Sendable {
        case title, description, tag, subtaskID, subtaskTitle, dependency
        case parentID, richContent, payloadID, itemTaskID, submillisecondDate
    }

    @Test(arguments: ChangedField.allCases)
    func factoryCannotReplaceEquivalentButDifferentPayloadBytes(_ field: ChangedField) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        var original = LiveArchiveAtomicSupport.task()
        original.id = "archive-caf\u{e9}"
        original.title = "caf\u{e9}"
        original.description = "caf\u{e9}"
        original.tags = ["caf\u{e9}"]
        original.subtasks = [Subtask(id: "child-caf\u{e9}", title: "caf\u{e9}")]
        original.dependencies = ["dependency-caf\u{e9}"]
        original.parentTaskId = "parent-caf\u{e9}"
        original.richContent = "{\"answer\":\"caf\u{e9}\"}"
        let task = original
        try await f.repository.upsert(task)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let calls = SavedClockCounter()
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            _ = try await GRDBArchiveRepository(f.databases[0]).archiveLiveTaskAndEnqueue(
                id: task.id, queue: f.queue,
                makeArchive: { current, _ in
                    _ = calls.next()
                    var payload = current
                    var itemTaskID = current.id
                    switch field {
                    case .title: payload.title = "cafe\u{301}"
                    case .description: payload.description = "cafe\u{301}"
                    case .tag: payload.tags = ["cafe\u{301}"]
                    case .subtaskID: payload.subtasks[0].id = "child-cafe\u{301}"
                    case .subtaskTitle: payload.subtasks[0].title = "cafe\u{301}"
                    case .dependency: payload.dependencies = ["dependency-cafe\u{301}"]
                    case .parentID: payload.parentTaskId = "parent-cafe\u{301}"
                    case .richContent: payload.richContent = "{\"answer\":\"cafe\u{301}\"}"
                    case .payloadID: payload.id = "archive-cafe\u{301}"
                    case .itemTaskID: itemTaskID = "archive-cafe\u{301}"
                    case .submillisecondDate: payload.updatedAt = current.updatedAt.addingTimeInterval(0.0001)
                    }
                    if field != .submillisecondDate { #expect(payload == current) }
                    return (Date(timeIntervalSince1970: 123), SyncQueueItem(
                        id: "factory-item", taskId: itemTaskID, operation: .delete,
                        timestamp: 123_000, payload: payload))
                })
        }
        #expect(calls.count == 1)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func aFactoryQueueIDCollisionCannotOverwriteAnyExistingRow(sameTask: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(task)
        try await f.queue.enqueue(SyncQueueItem(
            id: "existing-queue-id", taskId: sameTask ? task.id : "another-task",
            operation: .update, timestamp: 2, payload: task, status: .failed,
            serverDatasetGeneration: "retained-generation"))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            _ = try await GRDBArchiveRepository(f.databases[0]).archiveLiveTaskAndEnqueue(
                id: task.id, queue: f.queue,
                makeArchive: { current, _ in
                    (Date(timeIntervalSince1970: 123), SyncQueueItem(
                        id: "existing-queue-id", taskId: current.id, operation: .delete,
                        timestamp: 123_000, payload: current))
                })
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func unsupportedQueueFailsClearlyEvenForAnAbsentLiveRow(missing: Bool) async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .wrapped)
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        if !missing { try await f.repository.upsert(task) }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        await #expect(throws: AtomicArchiveMutationError.unsupportedQueue) {
            try await f.stores[0].archive(task)
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func separatePoolsOnOneFileAreNotAnAtomicArchiveQueuePair() async throws {
        let f = try CompletionAtomicFixture.make(.twoStoresSeparatePools)
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(task)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let calls = SavedClockCounter()
        await #expect(throws: AtomicArchiveMutationError.mismatchedQueue) {
            _ = try await GRDBArchiveRepository(f.databases[0]).archiveLiveTaskAndEnqueue(
                id: task.id, queue: GRDBSyncQueueRepository(f.databases[1]),
                makeArchive: { current, _ in
                    _ = calls.next()
                    return (Date(timeIntervalSince1970: 123), SyncQueueItem(
                        id: "never-written", taskId: current.id, operation: .delete,
                        timestamp: 123_000, payload: current))
                })
        }
        #expect(calls.count == 0)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    @Test func aCustomArchiveRepositoryMustImplementTheTransactionContract() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(task)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let log = TaskStoreWriteOrderTests.EventLog()
        let archive = TaskStoreWriteOrderTests.LoggingArchive(log: log)
        let calls = SavedClockCounter()
        await #expect(throws: AtomicArchiveMutationError.unsupportedRepository) {
            _ = try await archive.archiveLiveTaskAndEnqueue(
                id: task.id, queue: f.queue,
                makeArchive: { current, _ in
                    _ = calls.next()
                    return (Date(timeIntervalSince1970: 123), SyncQueueItem(
                        id: "never-written", taskId: current.id, operation: .delete,
                        timestamp: 123_000, payload: current))
                })
        }
        #expect(calls.count == 0 && log.events.isEmpty)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    @Test func noopDoesNotConsultAnUnrelatedRetainedQueueID() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(task)
        let retained = SyncQueueItem(
            id: "existing-queue-id", taskId: "another-task", operation: .delete,
            timestamp: 2, status: .failed, serverDatasetGeneration: "retained-generation")
        try await f.queue.enqueue(retained)
        let archived = try await GRDBArchiveRepository(f.databases[0]).archiveLiveTaskAndEnqueue(
            id: task.id, queue: NoopSyncQueueRepository(),
            makeArchive: { current, queued in
                #expect(queued.isEmpty)
                return (Date(timeIntervalSince1970: 123), SyncQueueItem(
                    id: "existing-queue-id", taskId: current.id, operation: .delete,
                    timestamp: 123_000, payload: current))
            })
        #expect(archived == task)
        #expect(try await f.queue.all() == [retained])
        #expect(try await f.repository.fetch(id: task.id) == nil)
    }

    @Test(arguments: [false, true])
    func failedNormalizedArchiveReadbackRollsBackTheRowAndDelete(malformed: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(task)
        try await f.queue.enqueue(SavedAtomicFixture.binding(task))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let body = malformed
            ? "UPDATE archivedTasks SET tags = '[' WHERE id = NEW.id;"
            : "DELETE FROM archivedTasks WHERE id = NEW.id;"
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "CREATE TRIGGER corrupt_archive AFTER INSERT ON archivedTasks BEGIN \(body) END")
        }
        var caught: Error?
        do { try await f.stores[0].archive(task) } catch { caught = error }
        #expect(caught != nil)
        if !malformed { #expect(caught as? AtomicArchiveMutationError == .invalidMutation) }
        #expect(caught as? TaskStoreError != .archiveNotRecorded)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }
}
