import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreSavedAtomicFailureTests {
    enum Failure: String, CaseIterable, Sendable { case queue, row, missingReadback, invalidReadback }

    @Test(arguments: Failure.allCases)
    func failedTransitionsRollBackTheRowOutboxAndPostcommitEffects(_ failure: Failure) async throws {
        let fixture = try SavedAtomicFixture.make()
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        let binding = SavedAtomicFixture.binding(original)
        try await fixture.queue.enqueue(binding)
        let beforeRow = try await fixture.databases[0].writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM tasks WHERE id = 'saved-parent'")?.description
        }
        let trigger: String
        switch failure {
        case .queue:
            trigger = """
                CREATE TRIGGER saved_fail_queue BEFORE INSERT ON syncQueue
                WHEN NEW.taskId = 'saved-parent'
                BEGIN SELECT RAISE(ABORT, 'synthetic saved queue failure'); END
                """
        case .row:
            trigger = """
                CREATE TRIGGER saved_fail_row BEFORE UPDATE ON tasks
                WHEN NEW.id = 'saved-parent'
                BEGIN SELECT RAISE(ABORT, 'synthetic saved row failure'); END
                """
        case .missingReadback:
            trigger = """
                CREATE TRIGGER saved_missing_readback AFTER UPDATE ON tasks
                WHEN NEW.id = 'saved-parent'
                BEGIN DELETE FROM tasks WHERE id = NEW.id; END
                """
        case .invalidReadback:
            trigger = """
                CREATE TRIGGER saved_invalid_readback AFTER UPDATE ON tasks
                WHEN NEW.id = 'saved-parent' AND NEW.tags != '['
                BEGIN UPDATE tasks SET tags = '[' WHERE id = NEW.id; END
                """
        }
        try await fixture.databases[0].writer.write { db in try db.execute(sql: trigger) }
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        var failureError: Error?
        do { _ = try await fixture.stores[0].moveToSaved(original) }
        catch { failureError = error }

        #expect(failureError != nil)
        if failure == .missingReadback { #expect(failureError as? AtomicTaskMutationError == .invalidMutation) }
        if failure == .queue || failure == .row { #expect(failureError is DatabaseError) }
        let afterRow = try await fixture.databases[0].writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM tasks WHERE id = 'saved-parent'")?.description
        }
        #expect(beforeRow == afterRow)
        #expect(try await fixture.queue.all() == [binding])
        #expect(callbacks == 0)
        #expect(fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }
}
