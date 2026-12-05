import Foundation
import GRDB
import GSDModel

public protocol CloudLibraryRepository: Sendable {
    func capture(owner: String, now: Date) async throws -> [CloudLibraryChange]
    func apply(_ item: CloudLibraryItem, owner: String, stampedAt: Date) async throws
    func acknowledge(_ item: CloudLibraryItem, owner: String) async throws
    /// Repair an unread field and its pending payload atomically, preserving placement/version.
    /// Nil means the row or sync metadata changed since capture; the caller must read again.
    func backfillRichContent(_ content: String, expected: CloudLibraryChange, owner: String) async throws -> CloudLibraryChange?
    /// Invocation conveys known planning, including nil clear. Repair only the exact
    /// unread captured/current row and pending payload; return its storage-normalized snapshot.
    func backfillPlannedDate(_ value: Date?, expected: CloudLibraryChange, owner: String) async throws -> CloudLibraryChange?
}

public extension CloudLibraryRepository {
    /// Custom repositories must supply the complete repair transaction to acknowledge it.
    func backfillPlannedDate(_ value: Date?, expected: CloudLibraryChange, owner: String) async throws -> CloudLibraryChange? {
        nil
    }
}

private struct LibraryState: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cloudLibrarySync"
    var owner: String
    var kind: String
    var entityId: String
    var payload: String
    var version: String
    var deleted: Bool
    var pending: Bool
    var item: CloudLibraryItem {
        CloudLibraryItem(kind: kind, entityId: entityId, payload: payload,
                         clientUpdatedAt: version, deleted: deleted)
    }
}

/// Sync metadata only. User data continues to live in the original GRDB repositories.
public final class GRDBCloudLibraryRepository: CloudLibraryRepository {
    private let writer: any DatabaseWriter
    public init(_ database: AppDatabase) { writer = database.writer }

    private static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
    private static func decode<T: Decodable>(_ type: T.Type, _ value: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(type, from: Data(value.utf8))
    }
    private static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    public func capture(owner: String, now: Date) async throws -> [CloudLibraryChange] {
        try await writer.write { db in
            let previous = try LibraryState.filter(Column("owner") == owner).fetchAll(db)
            var current: [String: (String, String, String, Date)] = [:]
            for row in try ArchivedTaskRecord.fetchAll(db) {
                current["archive:" + row.id] = ("archive", row.id, try Self.encode(row.toDomain()), row.archivedAt)
            }
            for row in try DeletedTaskRecord.fetchAll(db) {
                current["trash:" + row.id] = ("trash", row.id, try Self.encode(row.toDomain()), row.deletedAt)
            }
            for row in try SmartViewRecord.fetchAll(db) {
                let view = try row.toDomain()
                let wire = SmartViewWire(id: view.id, name: view.name, icon: view.icon,
                                         criteria: view.criteria, createdAt: row.createdAt, updatedAt: row.updatedAt)
                current["view:" + row.id] = ("view", row.id, try Self.encode(wire), row.updatedAt)
            }
            let existing = Dictionary(uniqueKeysWithValues: previous.map { ($0.item.key, $0) })
            for (key, value) in current {
                let (kind, id, payload, modified) = value
                if let old = existing[key], !old.deleted, old.payload == payload { continue }
                let stamp = existing[key] == nil ? modified : max(now, modified)
                try LibraryState(owner: owner, kind: kind, entityId: id, payload: payload,
                                 version: Self.stamp(stamp), deleted: false, pending: true).save(db)
            }
            for var old in previous where !old.deleted && current[old.item.key] == nil {
                old.deleted = true; old.payload = ""; old.version = Self.stamp(now); old.pending = true
                try old.save(db)
            }
            return try LibraryState.filter(Column("owner") == owner).fetchAll(db).map {
                CloudLibraryChange(item: $0.item, pending: $0.pending)
            }
        }
    }

    /// Used after an explicit fresh-account local wipe. It prevents old local deletion
    /// metadata from being mistaken for edits to the account being opened.
    public func resetMetadata() async throws {
        _ = try await writer.write { db in try LibraryState.deleteAll(db) }
    }

    public func acknowledge(_ item: CloudLibraryItem, owner: String) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                UPDATE cloudLibrarySync SET pending = 0
                WHERE owner = ? AND kind = ? AND entityId = ? AND version = ? AND payload = ? AND deleted = ?
                """, arguments: [owner, item.kind, item.entityId, item.clientUpdatedAt, item.payload, item.deleted])
        }
    }

    public func backfillRichContent(_ content: String, expected: CloudLibraryChange, owner: String) async throws -> CloudLibraryChange? {
        let item = expected.item
        guard !item.deleted, ["archive", "trash"].contains(item.kind) else { return nil }
        return try await writer.write { db in
            guard var state = try LibraryState.filter(Column("owner") == owner && Column("kind") == item.kind
                                                       && Column("entityId") == item.entityId).fetchOne(db),
                  state.item == item, state.pending == expected.pending,
                  state.payload.utf8.elementsEqual(item.payload.utf8) else { return nil }
            var task = try Self.decode(GSDModel.Task.self, item.payload)
            guard task.id == item.entityId, task.richContent == nil else { return nil }
            let stored: GSDModel.Task?
            if item.kind == "archive" {
                stored = try ArchivedTaskRecord.fetchOne(db, key: item.entityId)?.toDomain()
            } else {
                stored = try DeletedTaskRecord.fetchOne(db, key: item.entityId)?.toDomain()
            }
            guard let stored, stored == task, stored.richContent == nil else { return nil }
            task.richContent = content
            let table = item.kind == "archive" ? "archivedTasks" : "deletedTasks"
            try db.execute(sql: "UPDATE \(table) SET richContent = ? WHERE id = ? AND richContent IS NULL",
                           arguments: [content, item.entityId])
            state.payload = try Self.encode(task)
            try state.update(db, columns: ["payload"])
            return CloudLibraryChange(item: state.item, pending: state.pending)
        }
    }

    public func backfillPlannedDate(_ value: Date?, expected: CloudLibraryChange, owner: String) async throws -> CloudLibraryChange? {
        let item = expected.item
        guard !item.deleted, ["archive", "trash"].contains(item.kind) else { return nil }
        return try await writer.write { db in
            guard var state = try LibraryState.filter(Column("owner") == owner && Column("kind") == item.kind
                                                       && Column("entityId") == item.entityId).fetchOne(db),
                  state.item == item, state.pending == expected.pending,
                  state.version.utf8.elementsEqual(item.clientUpdatedAt.utf8),
                  state.payload.utf8.elementsEqual(item.payload.utf8) else { return nil }
            var task = try Self.decode(GSDModel.Task.self, item.payload)
            guard task.id.utf8.elementsEqual(item.entityId.utf8), !task.hasReadPlannedDate else { return nil }
            let stored: GSDModel.Task?
            let source: PlannedDatePreservation.Source
            if item.kind == "archive" {
                stored = try ArchivedTaskRecord.fetchOne(db, key: item.entityId)?.toDomain()
                source = .archive
            } else {
                stored = try DeletedTaskRecord.fetchOne(db, key: item.entityId)?.toDomain()
                source = .trash
            }
            guard let stored, stored == task, !stored.hasReadPlannedDate else { return nil }
            let comparisonEncoder = JSONEncoder()
            comparisonEncoder.outputFormatting = [.sortedKeys]
            guard try comparisonEncoder.encode(stored) == comparisonEncoder.encode(task) else { return nil }
            if let value, !TaskExport.isRepresentablePlannedDate(value) {
                throw LibraryError.invalidPlannedDate
            }

            try db.execute(sql: """
                UPDATE \(source.rawValue) SET plannedDate = ?, plannedDateKnown = 1
                WHERE id = ? AND plannedDate IS NULL AND plannedDateKnown = 0
                """, arguments: [value, item.entityId])
            guard db.changesCount == 1 else { throw LibraryError.identityMismatch }
            // Re-read only the two columns so the pending payload uses SQLite's
            // normalized Date, with every other captured value/byte unchanged.
            task = try PlannedDatePreservation.resolve(task, from: [source], in: db)
            guard task.hasReadPlannedDate else { throw LibraryError.identityMismatch }
            state.payload = try Self.encode(task)
            try state.update(db, columns: ["payload"])
            return CloudLibraryChange(item: state.item, pending: state.pending)
        }
    }

    public func apply(_ item: CloudLibraryItem, owner: String, stampedAt: Date) async throws {
        try await writer.write { db in
            var normalized = item.payload
            if item.deleted {
                switch item.kind {
                case "archive": _ = try ArchivedTaskRecord.deleteOne(db, key: item.entityId)
                case "trash": _ = try DeletedTaskRecord.deleteOne(db, key: item.entityId)
                case "view": _ = try SmartViewRecord.deleteOne(db, key: item.entityId)
                default: return
                }
                normalized = ""
            } else if item.kind == "view" {
                let wire = try Self.decode(SmartViewWire.self, item.payload)
                guard wire.id == item.entityId else { throw LibraryError.identityMismatch }
                let view = SmartView(id: wire.id, name: wire.name, icon: wire.icon ?? "line.3.horizontal.decrease",
                                     criteria: wire.criteria, isBuiltIn: false)
                try SmartViewRecord(view, createdAt: wire.createdAt, updatedAt: wire.updatedAt).save(db)
                normalized = try Self.encode(wire)
            } else {
                var task = try Self.decode(GSDModel.Task.self, item.payload)
                guard task.id == item.entityId else { throw LibraryError.identityMismatch }
                if let live = try TaskRecord.fetchOne(db, key: item.entityId), live.updatedAt > stampedAt {
                    // A newer local edit will clear the older cloud tombstone on the next pass.
                    try LibraryState(owner: owner, kind: item.kind, entityId: item.entityId, payload: "",
                                     version: Self.stamp(live.updatedAt), deleted: true, pending: true).save(db)
                    return
                }
                let sources: [PlannedDatePreservation.Source]
                switch item.kind {
                case "archive": sources = [.live, .archive, .trash]
                case "trash": sources = [.live, .trash, .archive]
                default: return
                }
                task = try PlannedDatePreservation.resolve(task, from: sources, in: db)
                if item.kind == "archive" {
                    try ArchivedTaskRecord(task, archivedAt: stampedAt).save(db)
                    _ = try DeletedTaskRecord.deleteOne(db, key: item.entityId)
                } else if item.kind == "trash" {
                    try DeletedTaskRecord(task, deletedAt: stampedAt).save(db)
                    _ = try ArchivedTaskRecord.deleteOne(db, key: item.entityId)
                } else { return }
                _ = try TaskRecord.deleteOne(db, key: item.entityId)
                _ = try SyncQueueRecord.writes(of: [item.entityId]).deleteAll(db)
                normalized = try Self.encode(task)
            }
            try LibraryState(owner: owner, kind: item.kind, entityId: item.entityId, payload: normalized,
                             version: item.clientUpdatedAt, deleted: item.deleted, pending: false).save(db)
        }
    }
    private enum LibraryError: Error { case identityMismatch, invalidPlannedDate }
}
