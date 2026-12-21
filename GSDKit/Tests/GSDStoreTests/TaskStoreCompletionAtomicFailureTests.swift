import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreCompletionAtomicFailureTests {
    enum Failure: String, CaseIterable, Sendable {
        case parentQueue, parentRow, childQueue, childRow, missingChild, malformedChild, rolledBackUnboundChildQueue
    }

    @Test(arguments: Failure.allCases)
    func aFatalParentOrSuccessorFailureRollsBackTheEntireCompletion(_ failure: Failure) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original))
        if failure == .childQueue {
            var child = original; child.id = "completion-child-1"
            try await f.queue.enqueue(SavedAtomicFixture.binding(child, id: "child-binding", generation: "child-generation"))
        }
        let before = try await f.snapshot()
        let trigger: String
        switch failure {
        case .parentQueue:
            trigger = "CREATE TRIGGER completion_fail BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'completion-parent' BEGIN SELECT RAISE(ABORT, 'synthetic parent queue'); END"
        case .parentRow:
            trigger = "CREATE TRIGGER completion_fail BEFORE UPDATE ON tasks WHEN NEW.id = 'completion-parent' BEGIN SELECT RAISE(ABORT, 'synthetic parent row'); END"
        case .childQueue:
            trigger = "CREATE TRIGGER completion_fail BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'completion-child-1' BEGIN SELECT RAISE(ABORT, 'synthetic child queue'); END"
        case .childRow:
            trigger = "CREATE TRIGGER completion_fail BEFORE INSERT ON tasks WHEN NEW.id = 'completion-child-1' BEGIN SELECT RAISE(ABORT, 'synthetic child row'); END"
        case .missingChild:
            trigger = "CREATE TRIGGER completion_fail AFTER INSERT ON tasks WHEN NEW.id = 'completion-child-1' BEGIN DELETE FROM tasks WHERE id = NEW.id; END"
        case .malformedChild:
            trigger = "CREATE TRIGGER completion_fail AFTER INSERT ON tasks WHEN NEW.id = 'completion-child-1' BEGIN UPDATE tasks SET tags = '[' WHERE id = NEW.id; END"
        case .rolledBackUnboundChildQueue:
            // Unlike ABORT, ROLLBACK ends SQLite's whole transaction. Original GRDB's
            // aborted-transaction guard must forbid subsequent autocommit writes.
            trigger = "CREATE TRIGGER completion_fail BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'completion-child-1' BEGIN SELECT RAISE(ROLLBACK, 'synthetic unbound transaction rollback'); END"
        }
        try await f.databases[0].writer.write { db in try db.execute(sql: trigger) }
        var caught: Error?
        do { try await f.stores[0].toggleComplete(original) } catch { caught = error }
        print("COMPLETION failure \(failure): error=\(String(describing: caught)), effects=\(f.effects.events)")
        #expect(caught != nil)
        if failure == .missingChild { #expect(caught as? AtomicTaskMutationError == .invalidMutation) }
        if failure == .rolledBackUnboundChildQueue {
            #expect((caught as? DatabaseError)?.resultCode == .SQLITE_ABORT)
        }
        #expect(try await f.snapshot() == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func unboundStatementEnqueueFailuresKeepTheOriginalBestEffortPolicy(childFailure: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let failingID = childFailure ? "completion-child-1" : original.id
        try await f.databases[0].writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER completion_unbound_fail BEFORE INSERT ON syncQueue
                WHEN NEW.taskId = '\(failingID)'
                BEGIN SELECT RAISE(ABORT, 'synthetic unbound statement failure'); END
                """)
        }
        try await f.stores[0].toggleComplete(original)
        #expect(try await f.repository.fetch(id: original.id)?.completed == true)
        #expect(try await f.repository.fetch(id: "completion-child-1") != nil)
        let rows = try await f.queue.all()
        #expect(rows.count == 1 && rows.first?.taskId != failingID)
        #expect(rows.first?.serverDatasetGeneration == nil)
        #expect(f.effects.events.filter { $0 == "mutation" }.count == 1)
        #expect(f.effects.events.filter { $0.hasPrefix("cancel:") || $0.hasPrefix("schedule:") } == [
            "cancel:\(original.id)", "schedule:completion-child-1"
        ])
    }

    @Test(arguments: [false, true])
    func successorCollisionCannotReplaceAnyActiveRowOrPartiallyCompleteTheParent(sameParent: Bool) async throws {
        let childID = sameParent ? "completion-parent" : "existing-child"
        let f = try CompletionAtomicFixture.make(newID: { childID })
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original))
        if !sameParent {
            var protected = original
            protected.id = childID
            protected.title = "Existing unrelated content"
            protected.richContent = "{\"protected\":true}"
            try await f.repository.upsert(protected)
        }
        let before = try await f.snapshot()
        var caught: Error?
        do { try await f.stores[0].toggleComplete(original) } catch { caught = error }
        #expect(caught != nil)
        if sameParent { #expect(caught as? AtomicTaskMutationError == .invalidMutation) }
        else { #expect(caught is DatabaseError) }
        #expect(try await f.snapshot() == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func conflictingParentOrSuccessorGenerationsRollBackEverything(childConflict: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        var target = original
        if childConflict { target.id = "completion-child-1" }
        try await f.queue.enqueue(SavedAtomicFixture.binding(target, id: "generation-a", generation: "A"))
        try await f.queue.enqueue(SavedAtomicFixture.binding(target, id: "generation-b", generation: "B"))
        let before = try await f.snapshot()
        await #expect(throws: SyncQueueGenerationError.conflictingGenerations) {
            try await f.stores[0].toggleComplete(original)
        }
        #expect(try await f.snapshot() == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func parentAndSuccessorRetainIndependentGenerationsIncludingFailedDeletes() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let parentBinding = SavedAtomicFixture.binding(original, generation: "parent-generation")
        let childBinding = SyncQueueItem(
            id: "retained-child-delete", taskId: "completion-child-1", operation: .delete,
            timestamp: 1, status: .failed, serverDatasetGeneration: "child-generation")
        try await f.queue.enqueue(parentBinding)
        try await f.queue.enqueue(childBinding)
        try await f.stores[0].toggleComplete(original)
        let rows = try await f.queue.all()
        #expect(rows.contains(parentBinding) && rows.contains(childBinding) && rows.count == 4)
        let added = rows.filter { $0.id != parentBinding.id && $0.id != childBinding.id }
        #expect(added.first { $0.operation == .update }?.serverDatasetGeneration == "parent-generation")
        #expect(added.first { $0.operation == .create }?.serverDatasetGeneration == "child-generation")
    }

    @Test func normallyNewSuccessorDoesNotInheritItsParentsBinding() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original, generation: "parent-generation"))
        try await f.stores[0].toggleComplete(original)
        let rows = try await f.queue.all()
        #expect(rows.filter { $0.taskId == original.id }.allSatisfy { $0.serverDatasetGeneration == "parent-generation" })
        #expect(rows.first { $0.operation == .create }?.serverDatasetGeneration == nil)
        #expect(rows.filter { $0.operation == .create }.count == 1)
    }

    @Test func explicitNoopQueueStillEmitsOneCallbackPerRow() async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .noop)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        try await f.stores[0].toggleComplete(original)
        #expect(try await f.queue.all().isEmpty)
        #expect(try await f.repository.fetchAll().count == 2)
        #expect(f.effects.events.filter { $0 == "mutation" }.count == 2)
    }

    @Test func unsupportedQueueFailsClearlyWithoutWrites() async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .wrapped)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let before = try await f.snapshot()
        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            try await f.stores[0].toggleComplete(original)
        }
        #expect(try await f.snapshot() == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func mismatchedWriterCannotCommitACompletionAcrossTwoDatabases() async throws {
        let f = try CompletionAtomicFixture.make()
        let foreign = try AppDatabase.inMemory()
        defer { f.close(); try? foreign.writer.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let foreignQueue = GRDBSyncQueueRepository(foreign)
        let store = TaskStore(
            repository: f.repository, smartViewRepository: GRDBSmartViewRepository(f.databases[0]),
            archiveRepository: GRDBArchiveRepository(f.databases[0]),
            trashRepository: GRDBTrashRepository(f.databases[0]),
            defaults: UserDefaults(suiteName: "completion-mismatch-\(UUID().uuidString)")!,
            syncQueue: foreignQueue)
        store.onMutation = { f.effects.mutation() }
        let before = try await f.snapshot()
        await #expect(throws: AtomicTaskMutationError.mismatchedQueue) {
            try await store.toggleComplete(original)
        }
        #expect(try await f.snapshot() == before)
        #expect(try await foreignQueue.all().isEmpty && f.effects.events.isEmpty)
    }

    @Test func injectedSQLiteBusyRetriesBothRowsWithStableIDsAndOnceOnlyEffects() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let probe = CompletionTransientProbe()
        try await f.databases[0].writer.write { db in
            db.add(function: DatabaseFunction("completion_busy_once", argumentCount: 2, pure: false) { values in
                try probe.observe(values.map { String.fromDatabaseValue($0) ?? "" })
                return nil
            })
            try db.execute(sql: """
                CREATE TRIGGER completion_transient BEFORE INSERT ON tasks
                WHEN NEW.id = 'completion-child-1'
                BEGIN SELECT completion_busy_once(NEW.id, NEW.subtasks); END
                """)
        }
        let outcome = await CompletionAtomicFixture.perform(f.stores[0], task: original)
        let observations = probe.rows
        print("COMPLETION injected SQLite BUSY: outcome=\(outcome), attempts=\(observations.count), factory=\(f.ids.count)")
        #expect(outcome == "success")
        #expect(observations.count == 2)
        #expect(observations.map { $0[0] } == ["completion-child-1", "completion-child-1"])
        let observedSubtasks = try observations.map {
            try GSDJSON.value([Subtask].self, $0[1])
        }
        #expect(observedSubtasks.first == observedSubtasks.last)
        #expect(f.ids.count == 1)
        #expect(try await f.repository.fetchAll().count == 2)
        #expect(try await f.queue.all().count == 2)
        #expect(f.effects.events == [
            "mutation", "cancel:\(original.id)", "mutation", "schedule:completion-child-1"
        ])
    }

    @Test func cancellationBeforeAdmissionLeavesRowsAndOutboxUntouched() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let before = try await f.snapshot()
        let operation = _Concurrency.Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await CompletionAtomicFixture.perform(f.stores[0], task: original)
        }
        let outcome = await operation.value
        #expect(outcome.contains("CancellationError"))
        #expect(try await f.snapshot() == before)
        #expect(f.ids.count == 0 && f.effects.events.isEmpty)
    }
}
