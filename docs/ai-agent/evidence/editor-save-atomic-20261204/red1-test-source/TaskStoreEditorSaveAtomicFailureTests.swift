import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreEditorSaveAtomicFailureTests {
    enum Failure: String, CaseIterable, Sendable { case row, boundQueue }

    @Test(arguments: Failure.allCases)
    func failedEditorWritesLeaveRowsAndOutboxUntouchedWithoutPublishingSuccess(
        _ failure: Failure
    ) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original))
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        let sql: String
        switch failure {
        case .row:
            sql = "CREATE TRIGGER editor_fail BEFORE UPDATE ON tasks WHEN NEW.id = 'editor-parent' BEGIN SELECT RAISE(ABORT, 'synthetic editor row failure'); END"
        case .boundQueue:
            sql = "CREATE TRIGGER editor_fail BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'editor-parent' BEGIN SELECT RAISE(ABORT, 'synthetic editor queue failure'); END"
        }
        try await f.databases[0].writer.write { db in try db.execute(sql: sql) }
        var edited = original
        edited.title = "Must not persist"
        var caught: Error?
        do { _ = try await f.stores[0].saveEdits(edited, openedAs: original) }
        catch { caught = error }
        print("EDITOR_SAVE failure \(failure): error=\(String(describing: caught)), effects=\(f.effects.events)")
        #expect(caught is DatabaseError)
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func fullValidationStillPrecedesGenerationAndTheQueueClock() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(clock.next()))
        })
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original, id: "binding-A", generation: "A"))
        try await f.queue.enqueue(SavedAtomicFixture.binding(original, id: "binding-B", generation: "B"))
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        var edited = original
        edited.title = ""
        await #expect(throws: ValidationError.titleLength) {
            try await f.stores[0].saveEdits(edited, openedAs: original)
        }
        #expect(clock.count == 1)
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func retainedDeleteBindingIsInheritedAndConflictingBindingsRefuseWithoutWrites() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        let retained = SyncQueueItem(
            id: "retained-failed-delete", taskId: original.id, operation: .delete,
            timestamp: 1, status: .failed, serverDatasetGeneration: "editor-generation")
        try await f.queue.enqueue(retained)
        var edited = original
        edited.title = "Bound editor update"
        #expect(try await f.stores[0].saveEdits(edited, openedAs: original))
        let rows = try await f.queue.all()
        #expect(rows.contains(retained) && rows.count == 2)
        let added = try #require(rows.first { $0.id != retained.id })
        #expect(added.operation == .update && added.serverDatasetGeneration == "editor-generation")
        #expect(added.payload?.title == edited.title)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original, id: "conflicting", generation: "other"))
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        let effectCount = f.effects.events.count
        await #expect(throws: SyncQueueGenerationError.conflictingGenerations) {
            try await f.stores[0].saveEdits(original, openedAs: original)
        }
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.count == effectCount)
    }

    @Test func anUnboundStatementQueueFailureKeepsOriginalBestEffortBehavior() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER editor_unbound_fail BEFORE INSERT ON syncQueue
                WHEN NEW.taskId = 'editor-parent'
                BEGIN SELECT RAISE(ABORT, 'synthetic unbound editor failure'); END
                """)
        }
        var edited = original
        edited.title = "Local editor update"
        #expect(try await f.stores[0].saveEdits(edited, openedAs: original))
        #expect(try await f.repository.fetch(id: original.id)?.title == edited.title)
        #expect(try await f.queue.all().isEmpty)
        #expect(f.effects.events == ["schedule:\(original.id)"])
    }

    @Test func explicitNoopQueueStillPublishesTheCommittedEditorUpdate() async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .noop)
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        var edited = original
        edited.title = "Offline editor update"
        #expect(try await f.stores[0].saveEdits(edited, openedAs: original))
        #expect(try await f.repository.fetch(id: original.id)?.title == edited.title)
        #expect(try await f.queue.all().isEmpty)
        #expect(f.effects.events == ["mutation", "schedule:\(original.id)"])
    }

    @Test func anUnsupportedQueueRefusesTheEditorWithoutAWrite() async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .wrapped)
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        var edited = original
        edited.title = "Unsupported queue edit"
        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            try await f.stores[0].saveEdits(edited, openedAs: original)
        }
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func cancellationBeforeEditorAdmissionDoesNotWrite() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        let operation = _Concurrency.Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await EditorSaveAtomicSupport.perform(
                f.stores[0], edited: original, original: original)
        }
        let outcome = await operation.value
        #expect(outcome.contains("CancellationError"))
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }
}
