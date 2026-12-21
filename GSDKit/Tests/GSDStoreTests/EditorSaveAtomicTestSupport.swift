import Foundation
import GRDB
import GSDModel
@testable import GSDStore

/// Reuses the reviewed actual-GRDB writer fixtures; no persistence is emulated.
@MainActor
enum EditorSaveAtomicSupport {
    static func task() -> GSDModel.Task {
        var task = CompletionAtomicFixture.task()
        task.id = "editor-parent"
        return task
    }

    static func perform(
        _ store: TaskStore, edited: GSDModel.Task, original: GSDModel.Task,
        gate: SavedMutationGate? = nil, barrier: DependencyReadBarrier? = nil
    ) async -> String {
        let outcome: String
        do { outcome = try await store.saveEdits(edited, openedAs: original) ? "saved" : "missing" }
        catch { outcome = String(describing: error) }
        await gate?.finished()
        await barrier?.operationFinished()
        return outcome
    }

    static func snapshot(_ fixture: CompletionAtomicFixture) async throws -> [String: [String]] {
        try await fixture.databases[0].writer.read { db in
            [
                "tasks": try Row.fetchAll(db, sql: "SELECT * FROM tasks ORDER BY id").map(\.description),
                "queue": try Row.fetchAll(db, sql: "SELECT * FROM syncQueue ORDER BY id").map(\.description),
                "trash": try Row.fetchAll(db, sql: "SELECT * FROM deletedTasks ORDER BY id").map(\.description),
                "archive": try Row.fetchAll(db, sql: "SELECT * FROM archivedTasks ORDER BY id").map(\.description)
            ]
        }
    }
}
