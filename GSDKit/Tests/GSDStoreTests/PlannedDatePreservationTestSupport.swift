import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

enum PlannedDatePreservationFixture {
    enum Presence: String, CaseIterable, Sendable { case unread, clear, value }
    enum Place: String, CaseIterable, Sendable {
        case live = "tasks", archive = "archivedTasks", trash = "deletedTasks"
    }
    enum Move: String, CaseIterable, Sendable { case archive, trash }
    enum Atomic: String, CaseIterable, Sendable { case single, successor }
    static let known: [Presence] = [.clear, .value]
    static let stamp = Date(timeIntervalSince1970: 1_700_000_000.125)
    static let planned = Date(timeIntervalSince1970: 1_797_004_800.125)
    static let moveStamp = stamp.addingTimeInterval(40)
    static let rich = #"{"version":1,"parts":[{"text":"שלום é 👩🏽‍💻"}]}"#

    static func task(_ presence: Presence = .unread, id: String = "planning-row", title: String = "Incoming é") -> GSDModel.Task {
        var task = GSDModel.Task(
            id: id, title: title, description: "Keep\nnotes العربية",
            urgent: false, important: true, createdAt: stamp, updatedAt: stamp,
            dueDate: planned.addingTimeInterval(500), tags: ["עברית", "é"],
            subtasks: [Subtask(id: "child", title: "Keep é", completed: true)],
            dependencies: ["dependency"], notifyBefore: 60,
            estimatedMinutes: 30, timeSpent: 2,
            timeEntries: [TimeEntry(id: "timer", startedAt: stamp,
                                    endedAt: stamp.addingTimeInterval(120), notes: "Keep")],
            richContent: rich
        )
        switch presence {
        case .unread: break
        case .clear: task.plannedDate = nil
        case .value: task.plannedDate = planned
        }
        return task
    }

    static func unread(_ task: GSDModel.Task) throws -> GSDModel.Task {
        var object = try #require(JSONSerialization.jsonObject(with: GSDJSON.encoder.encode(task)) as? [String: Any])
        object.removeValue(forKey: "plannedDate")
        return try GSDJSON.decoder.decode(GSDModel.Task.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func seed(_ task: GSDModel.Task, at place: Place, in app: AppDatabase) async throws {
        try await app.writer.write { db in
            switch place {
            case .live: try TaskRecord(task).save(db)
            case .archive: try ArchivedTaskRecord(task, archivedAt: moveStamp).save(db)
            case .trash: try DeletedTaskRecord(task, deletedAt: moveStamp).save(db)
            }
        }
    }

    static func fetch(_ place: Place, in app: AppDatabase, id: String = "planning-row") async throws -> GSDModel.Task? {
        try await app.writer.read { db in
            switch place {
            case .live: try TaskRecord.fetchOne(db, key: id)?.toDomain()
            case .archive: try ArchivedTaskRecord.fetchOne(db, key: id)?.toDomain()
            case .trash: try DeletedTaskRecord.fetchOne(db, key: id)?.toDomain()
            }
        }
    }

    static func item(_ task: GSDModel.Task, operation: SyncQueueItem.Operation = .update,
                     id: String = "queue-planning") -> SyncQueueItem {
        SyncQueueItem(id: id, taskId: task.id, operation: operation, timestamp: 1_700_000_001_125,
                      payload: task, serverDatasetGeneration: "generation-planning")
    }

    static func expect(_ actual: GSDModel.Task?, incoming: GSDModel.Task, planning: GSDModel.Task) throws {
        let actual = try #require(actual)
        var expected = incoming
        if planning.hasReadPlannedDate { expected.plannedDate = planning.plannedDate }
        #expect(actual.hasReadPlannedDate == planning.hasReadPlannedDate)
        #expect(actual.plannedDate == planning.plannedDate)
        #expect(actual == expected)
        #expect(actual.richContent.map { Data($0.utf8) } == incoming.richContent.map { Data($0.utf8) })
        #expect(Data(actual.description.utf8) == Data(incoming.description.utf8))
        #expect(actual.tags.map { Data($0.utf8) } == incoming.tags.map { Data($0.utf8) })
    }

    static func payload(_ task: GSDModel.Task) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return String(decoding: try encoder.encode(task), as: UTF8.self)
    }

    static func decodePayload(_ payload: String) throws -> GSDModel.Task {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(GSDModel.Task.self, from: Data(payload.utf8))
    }

    static func libraryItem(_ task: GSDModel.Task, kind: Move) throws -> CloudLibraryItem {
        CloudLibraryItem(kind: kind.rawValue, entityId: task.id, payload: try payload(task),
                         clientUpdatedAt: "2023-11-14T22:14:00.125Z", deleted: false)
    }

    static func snapshot(_ app: AppDatabase) async throws -> [String: [Data]] {
        try await app.writer.read { db in
            var output: [String: [Data]] = [:]
            for table in ["tasks", "archivedTasks", "deletedTasks", "syncQueue", "cloudLibrarySync"] {
                output[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
                    .map { Data($0.description.utf8) }
            }
            return output
        }
    }
}

extension PlannedDatePreservationFixture {
    enum GateFailure: Error { case timeout, missingRow }

    static func recoveryBytes(_ place: Place, in app: AppDatabase,
                              ignoringPlanning: Bool = false) async throws -> Data {
        try await app.writer.read { db in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            switch place {
            case .live:
                guard var row = try TaskRecord.fetchOne(db, key: "planning-row") else { throw GateFailure.missingRow }
                if ignoringPlanning { row.plannedDate = nil; row.plannedDateKnown = false }
                return try encoder.encode(row)
            case .archive:
                guard var row = try ArchivedTaskRecord.fetchOne(db, key: "planning-row") else { throw GateFailure.missingRow }
                if ignoringPlanning { row.plannedDate = nil; row.plannedDateKnown = false }
                return try encoder.encode(row)
            case .trash:
                guard var row = try DeletedTaskRecord.fetchOne(db, key: "planning-row") else { throw GateFailure.missingRow }
                if ignoringPlanning { row.plannedDate = nil; row.plannedDateKnown = false }
                return try encoder.encode(row)
            }
        }
    }
}
