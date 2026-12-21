import Foundation
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
enum LiveArchiveAtomicSupport {
    static func task() -> GSDModel.Task {
        var task = CompletionAtomicFixture.task()
        task.id = "archive-parent"
        task.title = "Current café"
        task.description = "Current notes e\u{301}"
        task.richContent = "{\"document\":{\"answer\":\"e\u{301} תשובה\",\"checked\":true}}"
        task.completed = true
        task.completedAt = task.createdAt.addingTimeInterval(60)
        task.savedAt = nil
        task.recurrence = .none
        return task
    }

    /// Raw row descriptions are encoded as UTF8 bytes, avoiding Swift String's
    /// canonical-equivalence equality in preservation assertions.
    static func snapshot(_ fixture: CompletionAtomicFixture) async throws -> [String: [String]] {
        try await fixture.databases[0].writer.read { db in
            var result: [String: [String]] = [:]
            for table in ["tasks", "archivedTasks", "deletedTasks", "syncQueue"] {
                result[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY id")
                    .map { Data($0.description.utf8).base64EncodedString() }
            }
            return result
        }
    }

    static func perform(_ store: TaskStore, task: GSDModel.Task,
                        gate: SavedMutationGate? = nil) async -> String {
        let outcome: String
        do { try await store.archive(task); outcome = "success" }
        catch { outcome = String(describing: error) }
        await gate?.finished()
        return outcome
    }

    static func payloadMatches(_ payload: GSDModel.Task?, _ task: GSDModel.Task) throws -> Bool {
        guard let payload else { return false }
        // The queue deliberately uses the original millisecond GSDJSON codec.
        let expected = try GSDJSON.value(GSDModel.Task.self, GSDJSON.string(task))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard payload == expected else { return false }
        return try encoder.encode(payload) == encoder.encode(expected)
    }
}
