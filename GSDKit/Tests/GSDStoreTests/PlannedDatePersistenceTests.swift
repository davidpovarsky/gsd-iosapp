import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

struct PlannedDatePersistenceTests {
    enum Lifecycle: String, CaseIterable, Sendable { case live, archive, trash }
    enum Presence: String, CaseIterable, Sendable { case missing, clear, value }

    private let stamp = Date(timeIntervalSince1970: 1_700_000_000.125)
    private let planned = Date(timeIntervalSince1970: 1_797_004_800.125)
    private let rich = #"{"version":1,"parts":[{"text":"שלום é 👩🏽‍💻"}]}"#

    private func originalInput(_ presence: Presence) throws -> [String: Any] {
        let task = GSDModel.Task(
            id: "persisted-planned", title: "שמירה é", description: "keep\nnotes",
            urgent: false, important: true, createdAt: stamp, updatedAt: stamp,
            dueDate: planned.addingTimeInterval(90), tags: ["עברית"],
            subtasks: [Subtask(id: "child", title: "keep", completed: true)],
            dependencies: ["dependency"], notifyBefore: 60, estimatedMinutes: 20,
            richContent: rich
        )
        var object = try #require(JSONSerialization.jsonObject(with: GSDJSON.encoder.encode(task)) as? [String: Any])
        switch presence {
        case .missing: object.removeValue(forKey: "plannedDate")
        case .clear: object["plannedDate"] = NSNull()
        case .value:
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            object["plannedDate"] = formatter.string(from: planned)
        }
        return object
    }

    // Original Task decoding plus real GRDB save/fetch and a second connection. No mock repository.
    @Test(arguments: Lifecycle.allCases, Presence.allCases)
    func originalLifecycleRoundTripRetainsPlannedField(lifecycle: Lifecycle, presence: Presence) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsd-planned-original-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("store.sqlite").path
        let writer = try DatabaseQueue(path: path, configuration: AppDatabase.makeConfiguration())
        _ = try AppDatabase(writer)
        let input = try originalInput(presence)
        let task = try GSDJSON.decoder.decode(GSDModel.Task.self, from: JSONSerialization.data(withJSONObject: input))
        try writer.write { db in
            switch lifecycle {
            case .live: try TaskRecord(task).save(db)
            case .archive: try ArchivedTaskRecord(task, archivedAt: stamp).save(db)
            case .trash: try DeletedTaskRecord(task, deletedAt: stamp).save(db)
            }
        }
        let reopened = try DatabaseQueue(path: path, configuration: AppDatabase.makeConfiguration())
        _ = try AppDatabase(reopened)
        let restored = try #require(reopened.read { db -> GSDModel.Task? in
            switch lifecycle {
            case .live: return try TaskRecord.fetchOne(db, key: task.id)?.toDomain()
            case .archive: return try ArchivedTaskRecord.fetchOne(db, key: task.id)?.toDomain()
            case .trash: return try DeletedTaskRecord.fetchOne(db, key: task.id)?.toDomain()
            }
        })
        let output = try #require(JSONSerialization.jsonObject(with: GSDJSON.encoder.encode(restored)) as? [String: Any])
        switch presence {
        case .missing: #expect(!output.keys.contains("plannedDate"))
        case .clear: #expect(output["plannedDate"] is NSNull)
        case .value: #expect(output["plannedDate"] as? String == input["plannedDate"] as? String)
        }
        var oldInput = input
        var oldOutput = output
        oldInput.removeValue(forKey: "plannedDate")
        oldOutput.removeValue(forKey: "plannedDate")
        #expect(NSDictionary(dictionary: oldOutput) == NSDictionary(dictionary: oldInput))
        #expect(Array(try #require(restored.richContent).utf8) == Array(rich.utf8))
        let rows = try reopened.read { db in
            try ["tasks", "archivedTasks", "deletedTasks"].map {
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") ?? 0
            }
        }
        #expect(rows.reduce(0, +) == 1)
    }
}


// Candidate-only presence and migration controls; original-interface cases above stay frozen.
extension PlannedDatePersistenceTests {
    private func tableName(_ lifecycle: Lifecycle) -> String {
        switch lifecycle {
        case .live: "tasks"
        case .archive: "archivedTasks"
        case .trash: "deletedTasks"
        }
    }

    private func save(_ task: GSDModel.Task, lifecycle: Lifecycle, db: Database) throws {
        switch lifecycle {
        case .live: try TaskRecord(task).save(db)
        case .archive: try ArchivedTaskRecord(task, archivedAt: stamp).save(db)
        case .trash: try DeletedTaskRecord(task, deletedAt: stamp).save(db)
        }
    }

    private func fetch(_ id: String, lifecycle: Lifecycle, db: Database) throws -> GSDModel.Task? {
        switch lifecycle {
        case .live: try TaskRecord.fetchOne(db, key: id)?.toDomain()
        case .archive: try ArchivedTaskRecord.fetchOne(db, key: id)?.toDomain()
        case .trash: try DeletedTaskRecord.fetchOne(db, key: id)?.toDomain()
        }
    }

    @Test(arguments: Lifecycle.allCases)
    func explicitClearPersistsKnownNullAfterAStoredValue(lifecycle: Lifecycle) throws {
        let app = try AppDatabase.inMemory()
        var current = try GSDJSON.decoder.decode(
            GSDModel.Task.self, from: JSONSerialization.data(withJSONObject: originalInput(.missing))
        )
        #expect(!current.hasReadPlannedDate)
        current.plannedDate = planned
        let valued = current
        try app.writer.write { db in try save(valued, lifecycle: lifecycle, db: db) }
        let valueRow = try app.writer.read { db in
            try #require(try Row.fetchOne(db, sql: "SELECT plannedDate, plannedDateKnown FROM \(tableName(lifecycle)) WHERE id = ?", arguments: [valued.id]))
        }
        let storedDate: Date? = valueRow["plannedDate"]
        let storedKnown: Bool = valueRow["plannedDateKnown"]
        #expect(storedDate == planned)
        #expect(storedKnown)
        current.plannedDate = nil
        let cleared = current
        try app.writer.write { db in try save(cleared, lifecycle: lifecycle, db: db) }
        let restored = try app.writer.read { db in try #require(try fetch(cleared.id, lifecycle: lifecycle, db: db)) }
        #expect(restored.hasReadPlannedDate)
        #expect(restored.plannedDate == nil)
        #expect(restored == cleared)
        #expect(Array(try #require(restored.richContent).utf8) == Array(rich.utf8))
        try app.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT plannedDate, plannedDateKnown FROM \(tableName(lifecycle)) WHERE id = ?", arguments: [cleared.id]))
            let date: Date? = row["plannedDate"]
            let known: Bool = row["plannedDateKnown"]
            #expect(date == nil)
            #expect(known)
        }
    }

    @Test(arguments: Lifecycle.allCases)
    func storedNonNullPlanningIsKnownEvenWithLegacyDefaultFlag(lifecycle: Lifecycle) throws {
        let app = try AppDatabase.inMemory()
        let original = try GSDJSON.decoder.decode(
            GSDModel.Task.self, from: JSONSerialization.data(withJSONObject: originalInput(.missing))
        )
        try app.writer.write { db in
            try save(original, lifecycle: lifecycle, db: db)
            try db.execute(
                sql: "UPDATE \(tableName(lifecycle)) SET plannedDate = ?, plannedDateKnown = 0 WHERE id = ?",
                arguments: [planned, original.id]
            )
        }
        let restored = try app.writer.read { db in try #require(try fetch(original.id, lifecycle: lifecycle, db: db)) }
        #expect(restored.hasReadPlannedDate)
        #expect(restored.plannedDate == planned)
        var expected = original
        expected.plannedDate = planned
        #expect(restored == expected)
    }

    @Test
    func v12AddsOnlyPlanningColumnsAndPreservesAllV11RowsAcrossReopen() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsd-planned-migration-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("store.sqlite").path
        let writer = try DatabaseQueue(path: path, configuration: AppDatabase.makeConfiguration())
        try AppDatabase.migrator.migrate(writer, upTo: "v11-rich-task-content")
        let legacy = try GSDJSON.decoder.decode(
            GSDModel.Task.self, from: JSONSerialization.data(withJSONObject: originalInput(.missing))
        )
        let oldPayload = try #require(String(data: try GSDJSON.encoder.encode(legacy), encoding: .utf8))
        #expect(!oldPayload.contains("\"plannedDate\""))
        try writer.write { db in
            for table in ["tasks", "archivedTasks", "deletedTasks"] {
                let stampColumn = table == "tasks" ? "" : table == "archivedTasks" ? ", archivedAt" : ", deletedAt"
                let stampValue = table == "tasks" ? "" : ", '2023-11-14 22:13:20.125'"
                try db.execute(sql: """
                    INSERT INTO \(table) (id, title, description, urgent, important, quadrant,
                        createdAt, updatedAt, dueDate, tags, subtasks, dependencies, timeEntries, richContent\(stampColumn))
                    VALUES (?, 'legacy é שלום', 'keep notes', 0, 1, 'not-urgent-important',
                        '2023-11-14 22:13:20.125', '2023-11-14 22:13:20.125',
                        '2026-12-11 16:01:30.125', '["עברית"]',
                        '[{"id":"child","title":"keep","completed":true}]', '["dependency"]', '[]', ?\(stampValue))
                    """, arguments: [table + "-legacy", rich])
            }
            try db.execute(sql: """
                INSERT INTO syncQueue (id, taskId, operation, timestamp, payload, status, retryCount, lastError, serverDatasetGeneration)
                VALUES ('old-write', 'tasks-legacy', 'update', 123, ?, 'failed', 2, 'retained failure', 'generation')
                """, arguments: [oldPayload])
            try db.execute(sql: """
                INSERT INTO syncQueue (id, taskId, operation, timestamp, payload, status, serverDatasetGeneration)
                VALUES ('old-delete', 'deletedTasks-legacy', 'delete', 124, NULL, 'pending', 'generation')
                """)
            try db.execute(sql: """
                INSERT INTO cloudLibrarySync (owner, kind, entityId, payload, version, deleted, pending)
                VALUES ('synthetic-owner', 'archive', 'archivedTasks-legacy', ?, 'original-version', 0, 1)
                """, arguments: [oldPayload])
            try db.execute(sql: """
                INSERT INTO datasetResetRequests (baseURL, owner, payload)
                VALUES ('https://synthetic.invalid', 'synthetic-owner', 'unchanged opaque reset')
                """)
        }
        let tables = try writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table'
                AND name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations' ORDER BY name
                """)
        }
        let columns = try writer.read { db in
            try Dictionary(uniqueKeysWithValues: tables.map { table in
                (table, try db.columns(in: table).map(\.name))
            })
        }
        func snapshots(_ queue: DatabaseQueue) throws -> [String: [String]] {
            try queue.read { db in
                try Dictionary(uniqueKeysWithValues: tables.map { table in
                    let selection = try #require(columns[table]).map { "\"\($0)\"" }.joined(separator: ", ")
                    let rows = try Row.fetchAll(db, sql: "SELECT \(selection) FROM \"\(table)\" ORDER BY 1, 2")
                    return (table, rows.map(\.description))
                })
            }
        }
        let before = try snapshots(writer)
        let indexBefore = try writer.read { db in
            try String.fetchAll(db, sql: "SELECT coalesce(sql, name) FROM sqlite_master WHERE type = 'index' ORDER BY name")
        }
        _ = try AppDatabase(writer)
        try AppDatabase.migrator.migrate(writer)
        #expect(try snapshots(writer) == before)
        let reopened = try DatabaseQueue(path: path, configuration: AppDatabase.makeConfiguration())
        _ = try AppDatabase(reopened)
        #expect(try snapshots(reopened) == before)
        let indexAfter = try reopened.read { db in
            try String.fetchAll(db, sql: "SELECT coalesce(sql, name) FROM sqlite_master WHERE type = 'index' ORDER BY name")
        }
        #expect(indexAfter == indexBefore)
        try reopened.read { db in
            for table in tables {
                let actual = Set(try db.columns(in: table).map(\.name))
                let expected = Set(try #require(columns[table]))
                if ["tasks", "archivedTasks", "deletedTasks"].contains(table) {
                    #expect(actual == expected.union(["plannedDate", "plannedDateKnown"]))
                    let row = try #require(try Row.fetchOne(db, sql: "SELECT plannedDate, plannedDateKnown FROM \"\(table)\""))
                    let date: Date? = row["plannedDate"]
                    let known: Bool = row["plannedDateKnown"]
                    #expect(date == nil)
                    #expect(!known)
                } else {
                    #expect(actual == expected)
                }
            }
            for lifecycle in Lifecycle.allCases {
                let task = try #require(try fetch(tableName(lifecycle) + "-legacy", lifecycle: lifecycle, db: db))
                #expect(!task.hasReadPlannedDate)
                #expect(task.plannedDate == nil)
                #expect(Array(try #require(task.richContent).utf8) == Array(rich.utf8))
            }
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM grdb_migrations WHERE identifier = 'v12-planned-task-date'") == 1)
        }
    }
}
