import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreLiveArchiveAtomicFailureTests {
    enum Failure: String, CaseIterable, Sendable {
        case archiveInsert, archiveUpdate, liveDelete, queueInsert, queueClear, queueRollback
    }

    @Test(arguments: Failure.allCases, [false, true])
    func everyFailedMovePreservesLiveRecoveryAndOutboxBytes(
        _ failure: Failure, bound: Bool
    ) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        let archive = GRDBArchiveRepository(f.databases[0])
        if failure != .archiveInsert {
            var recovery = current
            recovery.title = "Earlier recoverable version"
            recovery.richContent = "{\"recovery\":\"e\u{301}\"}"
            try await archive.archive(recovery, at: Date(timeIntervalSince1970: 10))
        }
        try await f.repository.upsert(current)
        try await f.queue.enqueue(SyncQueueItem(
            id: "original-write", taskId: current.id, operation: .update, timestamp: 1,
            payload: current, status: .failed, serverDatasetGeneration: bound ? "original-generation" : nil))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let trigger: String
        switch failure {
        case .archiveInsert:
            trigger = "CREATE TRIGGER archive_failure BEFORE INSERT ON archivedTasks BEGIN SELECT RAISE(ABORT, 'synthetic archive insert'); END"
        case .archiveUpdate:
            trigger = "CREATE TRIGGER archive_failure BEFORE UPDATE ON archivedTasks BEGIN SELECT RAISE(ABORT, 'synthetic archive update'); END"
        case .liveDelete:
            trigger = "CREATE TRIGGER archive_failure BEFORE DELETE ON tasks BEGIN SELECT RAISE(ABORT, 'synthetic live delete'); END"
        case .queueInsert:
            trigger = "CREATE TRIGGER archive_failure BEFORE INSERT ON syncQueue WHEN NEW.operation = 'delete' BEGIN SELECT RAISE(ABORT, 'synthetic archive queue insert'); END"
        case .queueClear:
            trigger = "CREATE TRIGGER archive_failure BEFORE DELETE ON syncQueue WHEN OLD.operation != 'delete' BEGIN SELECT RAISE(ABORT, 'synthetic archive queue clear'); END"
        case .queueRollback:
            trigger = "CREATE TRIGGER archive_failure BEFORE INSERT ON syncQueue WHEN NEW.operation = 'delete' BEGIN SELECT RAISE(ROLLBACK, 'synthetic archive transaction rollback'); END"
        }
        try await f.databases[0].writer.write { db in try db.execute(sql: trigger) }
        var caught: Error?
        do { try await f.stores[0].archive(current) } catch { caught = error }
        print("ARCHIVE_LIVE failure \(failure)/bound=\(bound): \(String(describing: caught))")
        #expect(caught != nil)
        switch failure {
        case .queueInsert, .queueClear, .queueRollback:
            #expect(caught as? TaskStoreError == .archiveNotRecorded)
        case .archiveInsert, .archiveUpdate, .liveDelete:
            #expect(caught is DatabaseError)
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func malformedMatchingQueuePayloadRefusesBeforeClock(equivalentID: Bool) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_200)
        })
        defer { f.close() }
        var current = LiveArchiveAtomicSupport.task()
        current.id = "archive-caf\u{e9}"
        let task = current
        try await f.repository.upsert(task)
        let item = SyncQueueItem(
            id: "malformed-matching", taskId: equivalentID ? "archive-cafe\u{301}" : task.id,
            operation: .update, timestamp: 1, payload: task, serverDatasetGeneration: "generation")
        try await f.queue.enqueue(item)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "UPDATE syncQueue SET payload = '[' WHERE id = 'malformed-matching'")
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        var caught: Error?
        do { try await f.stores[0].archive(task) } catch { caught = error }
        #expect(caught != nil)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 0 && f.effects.events.isEmpty)
    }

    /// Deliberate new error-isolation policy, not a claim of identical old error precedence.
    @Test func unrelatedMalformedPayloadDoesNotBlockTheLiveArchiveCommand() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let task = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(task)
        try await f.queue.enqueue(SyncQueueItem(
            id: "malformed-unrelated", taskId: "another-task", operation: .update,
            timestamp: 1, serverDatasetGeneration: "another-generation"))
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "UPDATE syncQueue SET payload = '[' WHERE id = 'malformed-unrelated'")
        }
        let foreignBefore = try await f.databases[0].writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM syncQueue WHERE id = 'malformed-unrelated'")
                .map { Data($0.description.utf8).base64EncodedString() }
        }
        let outcome = await LiveArchiveAtomicSupport.perform(f.stores[0], task: task)
        print("ARCHIVE_LIVE malformed unrelated policy: \(outcome)")
        #expect(outcome == "success")
        #expect(try await f.repository.fetch(id: task.id) == nil)
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll() == [task])
        let foreignAfter = try await f.databases[0].writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM syncQueue WHERE id = 'malformed-unrelated'")
                .map { Data($0.description.utf8).base64EncodedString() }
        }
        #expect(foreignAfter == foreignBefore)
        #expect(f.effects.events == ["mutation", "cancel:\(task.id)"])
    }
}
