import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreLiveRestoreAtomicFailureTests {
    enum RowFailure: String, CaseIterable, Sendable { case freshenedTask, archiveDelete }

    @Test(arguments: RowFailure.allCases, [false, true])
    func failedRestorationKeepsTheCurrentArchiveAndOutbox(_ failure: RowFailure, bound: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.queue.enqueue(SyncQueueItem(
            id: "retained-delete", taskId: archived.id, operation: .delete, timestamp: 1,
            payload: archived, status: .failed,
            serverDatasetGeneration: bound ? "original-generation" : nil))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        try await f.databases[0].writer.write { db in
            switch failure {
            case .freshenedTask:
                // The original archive move inserts its old timestamp successfully, then
                // its final UPDATE is rejected. The atomic candidate's fresh INSERT is
                // rejected by the companion trigger, preserving the same domain failure.
                try db.execute(sql: """
                    CREATE TRIGGER restore_fresh_insert BEFORE INSERT ON tasks
                    WHEN EXISTS(SELECT 1 FROM archivedTasks WHERE id = NEW.id AND updatedAt != NEW.updatedAt)
                    BEGIN SELECT RAISE(ABORT, 'synthetic freshened task insert'); END;
                    CREATE TRIGGER restore_fresh_update BEFORE UPDATE ON tasks
                    WHEN NEW.updatedAt != OLD.updatedAt
                    BEGIN SELECT RAISE(ABORT, 'synthetic freshened task update'); END;
                    """)
            case .archiveDelete:
                try db.execute(sql: """
                    CREATE TRIGGER restore_archive_delete BEFORE DELETE ON archivedTasks
                    BEGIN SELECT RAISE(ABORT, 'synthetic archive removal'); END
                    """)
            }
        }
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        print("RESTORE_LIVE failure \(failure)/bound=\(bound): \(String(describing: caught))")
        #expect(caught is DatabaseError)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func ordinaryQueueFailurePreservesTheOriginalBoundOrBestEffortPolicy(bound: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let retained = SyncQueueItem(
            id: "retained-delete", taskId: archived.id, operation: .delete, timestamp: 1,
            payload: archived, status: .failed,
            serverDatasetGeneration: bound ? "original-generation" : nil)
        try await f.queue.enqueue(retained)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let outboxBefore = try await LiveRestoreAtomicSupport.queuedBytes(f)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER restore_queue_abort BEFORE INSERT ON syncQueue
                WHEN NEW.operation = 'update'
                BEGIN SELECT RAISE(ABORT, 'synthetic restore enqueue statement failure'); END
                """)
        }
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        if bound {
            #expect(caught is DatabaseError)
            #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        } else {
            #expect(caught == nil)
            let restored = try #require(try await f.repository.fetch(id: archived.id))
            var expected = archived
            expected.updatedAt = LiveRestoreAtomicSupport.stamp
            #expect(try LiveRestoreAtomicSupport.exactTask(restored, expected))
            #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().isEmpty)
        }
        #expect(try await LiveRestoreAtomicSupport.queuedBytes(f) == outboxBefore)
        #expect(f.effects.events.isEmpty)
    }

    enum MalformedTarget: String, CaseIterable, Sendable { case matching, equivalent, unrelated }

    @Test(arguments: MalformedTarget.allCases)
    func originalGlobalQueueDecodingStillRejectsMalformedPayloads(_ target: MalformedTarget) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        var proposed = LiveRestoreAtomicSupport.task()
        proposed.id = "restore-caf\u{e9}"
        let archived = try await LiveRestoreAtomicSupport.stage(f, task: proposed)
        let taskID: String
        switch target {
        case .matching: taskID = archived.id
        case .equivalent: taskID = "restore-cafe\u{301}"
        case .unrelated: taskID = "unrelated-task"
        }
        try await f.queue.enqueue(SyncQueueItem(
            id: "malformed-payload", taskId: taskID, operation: .update, timestamp: 1))
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "UPDATE syncQueue SET payload = '[' WHERE id = 'malformed-payload'")
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        #expect(caught != nil)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 1 && f.effects.events.isEmpty)
    }

    @Test(arguments: ["", "bad\ngeneration"])
    func invalidGenerationIsRefusedBeforeTheQueueClock(_ generation: String) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.queue.enqueue(SavedAtomicFixture.binding(archived, generation: generation))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        #expect(caught as? SyncQueueGenerationError == .invalidGeneration)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 1 && f.effects.events.isEmpty)
    }
}
