import Foundation
import GRDB
import GSDModel

/// Async persistence boundary for archived tasks. `archive`/`restore` move a row between
/// the `tasks` and `archivedTasks` tables in a single transaction so the two never both
/// hold (or both drop) the same id. `archivedAt` is stamped from the injected clock.
public protocol ArchiveRepository: Sendable {
    func archive(_ task: Task) async throws
    /// Archive with an EXPLICIT stamp, for restoring a backup: re-stamping those rows with
    /// `now()` would reset every archived task's age and defeat the retention window.
    func archive(_ task: Task, at archivedAt: Date) async throws
    /// Atomically archive the current live row and record its delete. A missing live
    /// row is a no-op; explicit backup/import archives use archive(_:at:) instead.
    /// The factory must return this exact current task and a fresh persisted queue ID.
    func archiveLiveTaskAndEnqueue(
        id: String, queue: any SyncQueueRepository,
        makeArchive: @Sendable (Task, [SyncQueueItem]) throws
            -> (archivedAt: Date, item: SyncQueueItem)
    ) async throws -> Task?
    /// Restore only the current archived row, changing updatedAt and queueing its update
    /// in one write. Missing archive is a no-op; a simultaneous live row is a conflict.
    /// The transform must preserve every other value/byte; the queue factory must return
    /// that transformed task and a fresh persisted queue ID. Legacy restore(id:) is separate.
    func restoreArchivedTaskAndEnqueue(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (Task) throws -> Task,
        makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool)?
    func restore(id: String) async throws
    func deletePermanently(id: String) async throws
    func fetchAll() async throws -> [Task]
    /// Archived rows WITH their `archivedAt` stamp. `fetchAll` drops it (the UI has no use
    /// for it); a backup does — dropping it there would restore the archive as live tasks.
    func fetchAllStamped() async throws -> [ArchivedTask]
    func observeAll() -> AsyncThrowingStream<[Task], Error>
}

/// Configuration or contract failures at the atomic live-archive boundary.
public enum AtomicArchiveMutationError: Error, Equatable, Sendable {
    case unsupportedRepository
    case unsupportedQueue
    case mismatchedQueue
    case invalidMutation
    case queueNotRecorded
}

public extension ArchiveRepository {
    /// Custom repositories must opt into the complete transaction contract.
    /// Separate move/enqueue calls are not a safe fallback.
    func archiveLiveTaskAndEnqueue(
        id: String, queue: any SyncQueueRepository,
        makeArchive: @Sendable (Task, [SyncQueueItem]) throws
            -> (archivedAt: Date, item: SyncQueueItem)
    ) async throws -> Task? {
        throw AtomicArchiveMutationError.unsupportedRepository
    }

    /// A custom repository must provide the entire restoration transaction.
    func restoreArchivedTaskAndEnqueue(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (Task) throws -> Task,
        makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool)? {
        throw AtomicArchiveMutationError.unsupportedRepository
    }
}

public final class GRDBArchiveRepository: ArchiveRepository {
    private let dbWriter: any DatabaseWriter
    private let now: @Sendable () -> Date
    private let observerQueue = DispatchQueue(label: "com.itorah.gsd.archive-observer")

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { Date() }) {
        self.dbWriter = database.writer
        self.now = now
    }

    func usesSameWriter(as writer: any DatabaseWriter) -> Bool {
        ObjectIdentifier(dbWriter) == ObjectIdentifier(writer)
    }

    public func archive(_ task: Task) async throws {
        try await archive(task, at: now())
    }

    public func archive(_ task: Task, at archivedAt: Date) async throws {
        let record = try ArchivedTaskRecord(task, archivedAt: archivedAt)
        try await dbWriter.write { db in
            var record = record
            let resolved = try PlannedDatePreservation.resolve(task, from: [.live, .archive], in: db)
            record.plannedDate = resolved.plannedDate
            record.plannedDateKnown = resolved.hasReadPlannedDate
            try record.save(db)
            _ = try TaskRecord.deleteOne(db, key: task.id)
        }
    }

    public func archiveLiveTaskAndEnqueue(
        id: String, queue: any SyncQueueRepository,
        makeArchive: @Sendable (Task, [SyncQueueItem]) throws
            -> (archivedAt: Date, item: SyncQueueItem)
    ) async throws -> Task? {
        let usesNoopQueue = queue is NoopSyncQueueRepository
        if !usesNoopQueue {
            guard let persistedQueue = queue as? GRDBSyncQueueRepository else {
                throw AtomicArchiveMutationError.unsupportedQueue
            }
            guard persistedQueue.usesSameWriter(as: dbWriter) else {
                throw AtomicArchiveMutationError.mismatchedQueue
            }
        }

        // The original write transaction and busy policy are unchanged; no retry
        // can turn one live command into another archive or renew its retention age.
        return try await dbWriter.write { db in
            guard let record = try TaskRecord.fetchOne(db, key: id) else { return nil }
            let current = try record.toDomain()
            // Keep the original generation resolver's Swift-equivalent ID grouping.
            // Only unrelated payload JSON decoding is skipped, not matching-row errors.
            let queued = usesNoopQueue ? [] : try SyncQueueRecord
                .order(Column("timestamp"))
                .fetchAll(db)
                .filter { $0.taskId == id }
                .map { try $0.toDomain() }
            let mutation = try makeArchive(current, queued)
            let item = mutation.item
            guard item.taskId.utf8.elementsEqual(id.utf8), item.operation == .delete,
                  let payload = item.payload, payload == current else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            // Task equality admits canonically equivalent Strings. This local encoder
            // additionally preserves all scalar bytes and Date precision for validation;
            // persisted/wire bytes still come from the original record constructors.
            let comparisonEncoder = JSONEncoder()
            comparisonEncoder.outputFormatting = [.sortedKeys]
            guard try comparisonEncoder.encode(payload) == comparisonEncoder.encode(current) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            if !usesNoopQueue {
                guard try !SyncQueueRecord.exists(db, key: item.id) else {
                    throw AtomicArchiveMutationError.invalidMutation
                }
            }

            try ArchivedTaskRecord(current, archivedAt: mutation.archivedAt).save(db)
            guard try TaskRecord.deleteOne(db, key: id) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            if !usesNoopQueue {
                do {
                    try SyncQueueRecord(item).save(db)
                    // Reuse the original exact-ID/non-delete selector, including legacy
                    // unknown operations. Existing deletes and other IDs stay untouched.
                    _ = try SyncQueueRecord.writes(of: [id]).deleteAll(db)
                } catch {
                    // Archive already refuses BOTH bound and unbound enqueue failures.
                    // Throwing leaves row movement and every queue step in one rollback.
                    throw AtomicArchiveMutationError.queueNotRecorded
                }
            }
            guard let archived = try ArchivedTaskRecord.fetchOne(db, key: id) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            return try archived.toDomain()
        }
    }

    public func restoreArchivedTaskAndEnqueue(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (Task) throws -> Task,
        makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool)? {
        let usesNoopQueue = queue is NoopSyncQueueRepository
        if !usesNoopQueue {
            guard let persistedQueue = queue as? GRDBSyncQueueRepository else {
                throw AtomicArchiveMutationError.unsupportedQueue
            }
            guard persistedQueue.usesSameWriter(as: dbWriter) else {
                throw AtomicArchiveMutationError.mismatchedQueue
            }
        }

        // Preserve the original writer/busy policy. A command never retries by
        // reconstructing a missing archive or overwriting a concurrent live row.
        return try await dbWriter.write { db in
            guard let archived = try ArchivedTaskRecord.fetchOne(db, key: id) else { return nil }
            guard try !TaskRecord.exists(db, key: id) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            let current = try archived.toDomain()
            let updated = try transform(current)
            var expected = current
            expected.updatedAt = updated.updatedAt
            guard updated.id.utf8.elementsEqual(id.utf8), updated == expected else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            let comparisonEncoder = JSONEncoder()
            comparisonEncoder.outputFormatting = [.sortedKeys]
            guard try comparisonEncoder.encode(updated) == comparisonEncoder.encode(expected) else {
                throw AtomicArchiveMutationError.invalidMutation
            }

            // Unlike live archive, restoration retains the original global all()
            // decoding boundary, including errors in unrelated queued payloads.
            let queued = usesNoopQueue ? [] : try SyncQueueRecord
                .order(Column("timestamp")).fetchAll(db).map { try $0.toDomain() }
            let item = try makeQueueItem(updated, queued)
            guard item.taskId.utf8.elementsEqual(id.utf8), item.operation == .update,
                  let payload = item.payload, payload == updated else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            guard try comparisonEncoder.encode(payload) == comparisonEncoder.encode(updated) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            if !usesNoopQueue {
                guard try !SyncQueueRecord.exists(db, key: item.id) else {
                    throw AtomicArchiveMutationError.invalidMutation
                }
            }

            // Noop still counts as an enqueue. Ordinary unbound statement failures
            // keep local restoration available; bound failures roll everything back.
            var enqueued = usesNoopQueue
            if !usesNoopQueue {
                do {
                    try SyncQueueRecord(item).save(db)
                    enqueued = true
                } catch {
                    if item.serverDatasetGeneration != nil { throw error }
                    // GRDB's aborted-transaction guard prevents a swallowed SQLite
                    // ROLLBACK from letting later statements commit outside this write.
                }
            }
            try TaskRecord(updated).insert(db)
            guard try ArchivedTaskRecord.deleteOne(db, key: id) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            guard let restored = try TaskRecord.fetchOne(db, key: id) else {
                throw AtomicArchiveMutationError.invalidMutation
            }
            return (task: try restored.toDomain(), enqueued: enqueued)
        }
    }

    public func restore(id: String) async throws {
        try await dbWriter.write { db in
            guard let archived = try ArchivedTaskRecord.fetchOne(db, key: id) else { return }
            let task = try PlannedDatePreservation.resolve(archived.toDomain(), from: [.live], in: db)
            try TaskRecord(task).save(db)
            _ = try ArchivedTaskRecord.deleteOne(db, key: id)
        }
    }

    public func deletePermanently(id: String) async throws {
        _ = try await dbWriter.write { db in try ArchivedTaskRecord.deleteOne(db, key: id) }
    }

    public func fetchAll() async throws -> [Task] {
        try await dbWriter.read { db in
            try ArchivedTaskRecord.order(Column("archivedAt").desc).fetchAll(db).map { try $0.toDomain() }
        }
    }

    public func fetchAllStamped() async throws -> [ArchivedTask] {
        try await dbWriter.read { db in
            try ArchivedTaskRecord.order(Column("archivedAt").desc).fetchAll(db).map {
                ArchivedTask(task: try $0.toDomain(), stampedAt: $0.archivedAt, stampKey: .archivedAt)
            }
        }
    }

    public func observeAll() -> AsyncThrowingStream<[Task], Error> {
        AsyncThrowingStream { continuation in
            let observation = ValueObservation.tracking { db in
                try ArchivedTaskRecord.order(Column("archivedAt").desc).fetchAll(db).map { try $0.toDomain() }
            }
            let cancellable = observation.start(
                in: dbWriter,
                scheduling: .async(onQueue: observerQueue),
                onError: { continuation.finish(throwing: $0) },
                onChange: { continuation.yield($0) }
            )
            continuation.onTermination = { _ in cancellable.cancel() }
        }
    }
}
