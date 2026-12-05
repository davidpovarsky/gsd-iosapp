import Foundation
import GRDB
import GSDModel

/// Async persistence boundary for tasks. Holds NO business rules.
///
/// Responsibility split for `updatedAt`:
/// - The caller (Phase 1 use-case/store layer) stamps `updatedAt` on the PRIMARY
///   mutation (upsert) with its own injected clock — the repository never touches
///   it there (increment spec §3.3, product spec §5.1).
/// - The repository stamps `updatedAt` on CASCADE SIDE-EFFECTS it originates —
///   specifically, the dependency-scrub rows produced by `delete` (§6.8). The
///   caller can't know which rows were scrubbed, so the repository owns that stamp
///   via its own injected clock (`now`).
public protocol TaskRepository: Sendable {
    func upsert(_ task: Task) async throws
    func fetchAll() async throws -> [Task]
    func fetch(id: String) async throws -> Task?
    /// Replace an existing row only if its complete persisted value still matches the read.
    /// Backfill uses this without stamping or queueing; a concurrent edit or removal wins.
    func replaceIfUnchanged(_ replacement: Task, expected: Task) async throws -> Bool
    /// One write that sets only `notifyBefore`, and only where it is still null (D-10). The sync
    /// drain settles a legacy null this way, so a local write that lands in between is never
    /// reverted by a whole-row save. Touches no other column, not even `updatedAt`.
    func setNotifyBeforeIfNull(id: String, value: Int) async throws
    /// One write that sets only `updatedAt` to `to`, and only where the row's stamp still equals `from`
    /// to the millisecond. Push uses it to record the stamp a bumped write sent, so a local edit made
    /// since is never reverted. Returns whether it wrote. Touches no other column.
    func restampIfUnchanged(id: String, from: Date, to: Date) async throws -> Bool
    func delete(id: String) async throws
    /// Replace the entire task table in a single transaction: delete all rows, then insert
    /// `tasks`. Erase All Data uses it with no tasks. No dependency-scrub is needed (a full clear
    /// leaves no surviving rows that could reference a deleted id).
    func replaceAll(_ tasks: [Task]) async throws
    /// Import Replace, as one write: queue `items`, then for each task in the table that `tasks` leaves
    /// out, queue `makeDelete(id)` and remove that task's queued creates and updates, then replace the
    /// task table with `tasks`. The left-out set is read inside the write, so a task saved after the
    /// caller read the table gets its delete like the rest. A create or update left queued for a removed
    /// task would come due after its delete landed and POST the task back. `makeDelete` runs inside the
    /// write, so it only builds the item. If the write fails, the tasks and the queue stay exactly as
    /// they were. This writes the queue rows through the task repository's own database writer. The task
    /// repository and the sync queue must therefore share one database, which `App/GSDApp.swift` does.
    func replaceAll(_ tasks: [Task], queueing items: [SyncQueueItem],
                    deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem) async throws
    /// Mutate an existing row from a transaction-current snapshot and enqueue its update
    /// in the same write. The closures contain domain policy; the repository supplies isolation.
    /// Supported queues must share this writer, or be the explicit no-op implementation.
    /// A missing row or nil transform result does not call makeQueueItem or write anything.
    func mutateTaskAndEnqueue(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (Task, [Task]) throws -> Task?,
        makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool)?
    /// Update a current row and optionally insert its new recurrence successor in one write.
    /// Both outboxes use their own retained per-ID generation policy. The successor is inserted,
    /// never upserted, so an active ID collision rolls the entire transaction back.
    /// Results are read back inside the transaction before callers emit postcommit effects.
    func mutateTaskAndInsertSuccessor(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (Task) throws -> (task: Task, successor: Task?),
        makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool, successor: Task?, successorEnqueued: Bool)?
    /// Receipt-bearing mutation on the original task/queue writer. The transform reads
    /// current rows; both snapshots are returned only after all task and outbox writes
    /// commit. Unlike legacy best-effort saves, this contract never swallows queue failure.
    /// An optional removed successor is retained in original Trash and its pending writes
    /// are replaced with a delete. Custom repositories must explicitly support isolation.
    func mutateTaskWithReceipt(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (Task, [Task]) throws -> TaskMutationPlan?,
        isMeaningfulChange: @Sendable (Task, Task) -> Bool,
        makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> TaskMutationCommit?
    func observeAll() -> AsyncThrowingStream<[Task], Error>
}

/// Configuration or contract failures for the atomic task/queue mutation boundary.
public enum AtomicTaskMutationError: Error, Equatable, Sendable {
    case unsupportedRepository
    case unsupportedQueue
    case mismatchedQueue
    case invalidMutation
}

public extension TaskRepository {
    func mutateTaskWithReceipt(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (Task, [Task]) throws -> TaskMutationPlan?,
        isMeaningfulChange: @Sendable (Task, Task) -> Bool,
        makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> TaskMutationCommit? {
        throw AtomicTaskMutationError.unsupportedRepository
    }

    /// Existing custom repositories must explicitly provide transaction isolation before
    /// supporting this operation; a sequence of separate writes is not a safe fallback.
    func mutateTaskAndEnqueue(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (Task, [Task]) throws -> Task?,
        makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool)? {
        throw AtomicTaskMutationError.unsupportedRepository
    }
    /// Custom repositories must opt into the complete multi-row transaction contract.
    func mutateTaskAndInsertSuccessor(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (Task) throws -> (task: Task, successor: Task?),
        makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool, successor: Task?, successorEnqueued: Bool)? {
        throw AtomicTaskMutationError.unsupportedRepository
    }

}

private enum TaskReceiptTransactionNoop: Error { case unchanged }

public final class GRDBTaskRepository: TaskRepository {
    private let dbWriter: any DatabaseWriter
    private let now: @Sendable () -> Date
    private let taskWriteAdmissionKey: TaskWriteAdmission.Key
    private let observerQueue = DispatchQueue(label: "com.itorah.gsd.task-observer")

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { Date() }) {
        self.dbWriter = database.writer
        self.now = now
        self.taskWriteAdmissionKey = TaskWriteAdmission.Key(database.writer)
    }

    public func upsert(_ task: Task) async throws {
        let record = try TaskRecord(task)
        try await dbWriter.write { db in
            var record = record
            let resolved = try PlannedDatePreservation.resolve(task, from: [.live], in: db)
            record.plannedDate = resolved.plannedDate
            record.plannedDateKnown = resolved.hasReadPlannedDate
            try record.save(db)
        }
    }

    public func fetchAll() async throws -> [Task] {
        try await dbWriter.read { db in
            try TaskRecord.order(Column("updatedAt").desc).fetchAll(db).map { try $0.toDomain() }
        }
    }

    public func fetch(id: String) async throws -> Task? {
        try await dbWriter.read { db in
            guard let record = try TaskRecord.fetchOne(db, key: id) else { return nil }
            return try record.toDomain()
        }
    }

    public func replaceIfUnchanged(_ replacement: Task, expected: Task) async throws -> Bool {
        guard replacement.id == expected.id else { return false }
        return try await dbWriter.write { db in
            guard let row = try TaskRecord.fetchOne(db, key: expected.id) else { return false }
            let current = try row.toDomain()
            guard current == expected,
                  current.richContent.map({ Array($0.utf8) }) == expected.richContent.map({ Array($0.utf8) }) else {
                return false
            }
            let resolved = PlannedDatePreservation.resolve(replacement, current: current)
            try TaskRecord(resolved).update(db)
            return true
        }
    }

    public func setNotifyBeforeIfNull(id: String, value: Int) async throws {
        try await dbWriter.write { db in
            try db.execute(sql: "UPDATE tasks SET notifyBefore = ? WHERE id = ? AND notifyBefore IS NULL",
                           arguments: [value, id])
        }
    }

    public func restampIfUnchanged(id: String, from: Date, to: Date) async throws -> Bool {
        try await dbWriter.write { db in
            guard let record = try TaskRecord.fetchOne(db, key: id),
                  Self.ms(record.updatedAt) == Self.ms(from) else { return false }
            try db.execute(sql: "UPDATE tasks SET updatedAt = ? WHERE id = ?", arguments: [to, id])
            return true
        }
    }

    // Rounds, not truncates: GRDB's .datetime and the queue's JSON both round to the millisecond, and their read-back Dates differ below it.
    private static func ms(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }

    public func delete(id: String) async throws {
        let scrubTimestamp = now()
        try await dbWriter.write { db in
            // O(n) scrub: scans every row to strip the deleted id from `dependencies`.
            // This relies on every row's `dependencies` being well-formed JSON (guaranteed
            // by the NOT NULL DEFAULT '[]' column constraint + all writes going through
            // TaskRecord). A malformed row would throw here and abort the whole transaction.
            // YAGNI: a targeted index-based approach is not worth the added complexity yet.
            //
            // `updatedAt` is stamped here (via injected clock) because this repository
            // originates the scrub — the caller can't know which rows were affected.
            for var record in try TaskRecord.fetchAll(db) where record.id != id {
                var deps = try GSDJSON.value([String].self, record.dependencies)
                guard deps.contains(id) else { continue }
                deps.removeAll { $0 == id }
                record.dependencies = try GSDJSON.string(deps)
                record.updatedAt = scrubTimestamp
                try record.update(db, columns: ["dependencies", "updatedAt"])
            }
            _ = try TaskRecord.deleteOne(db, key: id)
        }
    }

    public func replaceAll(_ tasks: [Task]) async throws {
        let records = try tasks.map { try TaskRecord($0) }
        try await dbWriter.write { db in
            _ = try TaskRecord.deleteAll(db)
            for record in records { try record.insert(db) }
        }
    }

    public func replaceAll(_ tasks: [Task], queueing items: [SyncQueueItem],
                           deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem) async throws {
        let records = try tasks.map { try TaskRecord($0) }
        let queued = try items.map { try SyncQueueRecord($0) }
        let kept = Set(tasks.map(\.id))
        try await dbWriter.write { db in
            let leftOut = try TaskRecord.select(Column("id"), as: String.self).fetchSet(db).subtracting(kept)
            for item in queued { try item.save(db) }
            for id in leftOut { try SyncQueueRecord(makeDelete(id)).save(db) }
            _ = try SyncQueueRecord.writes(of: leftOut).deleteAll(db)
            _ = try TaskRecord.deleteAll(db)
            for record in records { try record.insert(db) }
        }
    }

    public func mutateTaskAndEnqueue(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (Task, [Task]) throws -> Task?,
        makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool)? {
        let usesNoopQueue = queue is NoopSyncQueueRepository
        if !usesNoopQueue {
            guard let persistedQueue = queue as? GRDBSyncQueueRepository else {
                throw AtomicTaskMutationError.unsupportedQueue
            }
            guard persistedQueue.usesSameWriter(as: dbWriter) else {
                throw AtomicTaskMutationError.mismatchedQueue
            }
        }

        // GRDB's write uses an IMMEDIATE transaction. Another connection cannot change
        // a prerequisite after validation but before this row and its outbox commit.
        return try await withAtomicTaskTransaction {
            try await self.dbWriter.write { db in
                guard let record = try TaskRecord.fetchOne(db, key: id) else { return nil }
                let current = try record.toDomain()
                let snapshot = includingTaskGraph
                    ? try TaskRecord.fetchAll(db).map { try $0.toDomain() }
                    : [current]
                guard let proposed = try transform(current, snapshot) else { return nil }
                guard proposed.id == id else { throw AtomicTaskMutationError.invalidMutation }
                let updated = PlannedDatePreservation.resolve(proposed, current: current)

                let queued = usesNoopQueue ? [] : try SyncQueueRecord
                    .filter(Column("taskId") == id)
                    .order(Column("timestamp"))
                    .fetchAll(db)
                    .map { try $0.toDomain() }
                let item = try makeQueueItem(updated, queued)
                guard item.taskId == id, item.operation == .update,
                      let payload = item.payload, payload == updated,
                      payload.richContent.map({ Array($0.utf8) }) == updated.richContent.map({ Array($0.utf8) }) else {
                    throw AtomicTaskMutationError.invalidMutation
                }

                // Noop enqueue succeeds and still emits the store's mutation callback, as before.
                var enqueued = usesNoopQueue
                if !usesNoopQueue {
                    do {
                        try SyncQueueRecord(item).save(db)
                        enqueued = true
                    } catch {
                        // Keep the original unbound best-effort contract. Bound writes fail closed.
                        if item.serverDatasetGeneration != nil { throw error }
                    }
                }
                // update, rather than upsert: this transaction never recreates a removed target.
                // A failed row write rolls back the newly inserted queue item automatically.
                try TaskRecord(updated).update(db)
                // Capture storage-normalized dates before another writer can change the Undo snapshot.
                guard let persisted = try TaskRecord.fetchOne(db, key: id) else {
                    throw AtomicTaskMutationError.invalidMutation
                }
                return (task: try persisted.toDomain(), enqueued: enqueued)
            }
        }
    }

    public func mutateTaskAndInsertSuccessor(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (Task) throws -> (task: Task, successor: Task?),
        makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: Task, enqueued: Bool, successor: Task?, successorEnqueued: Bool)? {
        let usesNoopQueue = queue is NoopSyncQueueRepository
        if !usesNoopQueue {
            guard let persistedQueue = queue as? GRDBSyncQueueRepository else {
                throw AtomicTaskMutationError.unsupportedQueue
            }
            guard persistedQueue.usesSameWriter(as: dbWriter) else {
                throw AtomicTaskMutationError.mismatchedQueue
            }
        }

        return try await withAtomicTaskTransaction {
            try await self.dbWriter.write { db in
                guard let record = try TaskRecord.fetchOne(db, key: id) else { return nil }
                let current = try record.toDomain()
                var mutation = try transform(current)
                guard mutation.task.id == id, mutation.successor?.id != id else {
                    throw AtomicTaskMutationError.invalidMutation
                }
                mutation.task = PlannedDatePreservation.resolve(mutation.task, current: current)

                func enqueue(_ task: Task, operation: SyncQueueItem.Operation) throws -> Bool {
                    let queued = usesNoopQueue ? [] : try SyncQueueRecord
                        .filter(Column("taskId") == task.id)
                        .order(Column("timestamp"))
                        .fetchAll(db)
                        .map { try $0.toDomain() }
                    let item = try makeQueueItem(task, operation, queued)
                    guard item.taskId == task.id, item.operation == operation,
                          let payload = item.payload, payload == task,
                          payload.richContent.map({ Array($0.utf8) }) == task.richContent.map({ Array($0.utf8) }) else {
                        throw AtomicTaskMutationError.invalidMutation
                    }
                    if usesNoopQueue { return true }
                    do {
                        try SyncQueueRecord(item).save(db)
                        return true
                    } catch {
                        // Preserve the original per-row unbound best-effort policy. GRDB's
                        // transaction guard prevents a swallowed automatic rollback from
                        // allowing later statements to persist outside this write.
                        if item.serverDatasetGeneration != nil { throw error }
                        return false
                    }
                }

                let enqueued = try enqueue(mutation.task, operation: .update)
                try TaskRecord(mutation.task).update(db)
                var successorEnqueued = false
                if let successor = mutation.successor {
                    successorEnqueued = try enqueue(successor, operation: .create)
                    try TaskRecord(successor).insert(db)
                }

                guard let parent = try TaskRecord.fetchOne(db, key: id) else {
                    throw AtomicTaskMutationError.invalidMutation
                }
                var successor: Task?
                if let successorID = mutation.successor?.id {
                    guard let persisted = try TaskRecord.fetchOne(db, key: successorID) else {
                        throw AtomicTaskMutationError.invalidMutation
                    }
                    successor = try persisted.toDomain()
                }
                return (task: try parent.toDomain(), enqueued: enqueued,
                        successor: successor, successorEnqueued: successorEnqueued)
            }
        }
    }

    public func mutateTaskWithReceipt(
        id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
        transform: @Sendable (Task, [Task]) throws -> TaskMutationPlan?,
        isMeaningfulChange: @Sendable (Task, Task) -> Bool,
        makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> TaskMutationCommit? {
        let usesNoopQueue = queue is NoopSyncQueueRepository
        if !usesNoopQueue {
            guard let persistedQueue = queue as? GRDBSyncQueueRepository else {
                throw AtomicTaskMutationError.unsupportedQueue
            }
            guard persistedQueue.usesSameWriter(as: dbWriter) else {
                throw AtomicTaskMutationError.mismatchedQueue
            }
        }
        do {
            return try await withAtomicTaskTransaction {
                try await self.dbWriter.write { db in
                    guard let record = try TaskRecord.fetchOne(db, key: id) else { return nil }
                    let before = try record.toDomain()
                    let snapshot = includingTaskGraph
                        ? try TaskRecord.fetchAll(db).map { try $0.toDomain() } : [before]
                    guard let plan = try transform(before, snapshot) else { return nil }
                    guard TaskMutationIdentity.sameID(plan.task.id, id),
                          plan.successor == nil || plan.removingSuccessor == nil else {
                        throw AtomicTaskMutationError.invalidMutation
                    }
                    let proposed = PlannedDatePreservation.resolve(plan.task, current: before)
                    // Update never resurrects a missing row. Reading back here captures the
                    // original storage normalization, before another writer can intervene.
                    try TaskRecord(proposed).update(db)
                    guard let persisted = try TaskRecord.fetchOne(db, key: id) else {
                        throw AtomicTaskMutationError.invalidMutation
                    }
                    let after = try persisted.toDomain()
                    guard isMeaningfulChange(before, after) else {
                        // Roll back even the stamp when a fractional date normalizes to the
                        // same stored value. No outbox or observation escapes this write.
                        throw TaskReceiptTransactionNoop.unchanged
                    }

                    func enqueue(_ task: Task, operation: SyncQueueItem.Operation) throws {
                        let queued = usesNoopQueue ? [] : try SyncQueueRecord
                            .filter(Column("taskId") == task.id)
                            .order(Column("timestamp"))
                            .fetchAll(db).map { try $0.toDomain() }
                        let item = try makeQueueItem(task, operation, queued)
                        guard TaskMutationIdentity.sameID(item.taskId, task.id),
                              item.operation == operation else {
                            throw AtomicTaskMutationError.invalidMutation
                        }
                        if operation == .delete {
                            guard item.payload == nil else { throw AtomicTaskMutationError.invalidMutation }
                        } else {
                            guard let payload = item.payload,
                                  try TaskMutationIdentity.sameTask(payload, task) else {
                                throw AtomicTaskMutationError.invalidMutation
                            }
                        }
                        if !usesNoopQueue { try SyncQueueRecord(item).save(db) }
                    }

                    try enqueue(after, operation: .update)
                    var successor: Task?
                    if let next = plan.successor {
                        guard !TaskMutationIdentity.sameID(next.id, id),
                              try !TaskRecord.exists(db, key: next.id),
                              try !ArchivedTaskRecord.exists(db, key: next.id),
                              try !DeletedTaskRecord.exists(db, key: next.id) else {
                            throw AtomicTaskMutationError.invalidMutation
                        }
                        try TaskRecord(next).insert(db)
                        guard let created = try TaskRecord.fetchOne(db, key: next.id) else {
                            throw AtomicTaskMutationError.invalidMutation
                        }
                        successor = try created.toDomain()
                        try enqueue(created.toDomain(), operation: .create)
                    }
                    var removed: Task?
                    if let expected = plan.removingSuccessor {
                        guard includingTaskGraph,
                              !TaskMutationIdentity.sameID(expected.id, id),
                              let live = try TaskRecord.fetchOne(db, key: expected.id),
                              try !DeletedTaskRecord.exists(db, key: expected.id),
                              try !ArchivedTaskRecord.exists(db, key: expected.id) else {
                            throw AtomicTaskMutationError.invalidMutation
                        }
                        let current = try live.toDomain()
                        guard try TaskMutationIdentity.sameTask(current, expected) else {
                            throw AtomicTaskMutationError.invalidMutation
                        }
                        // Use the original recovery row and queue semantics: retain all
                        // successor data, queue deletion, remove creates/updates that could
                        // resurrect it, and commit this together with the parent's inverse.
                        let retained = try PlannedDatePreservation.resolve(current, from: [.trash], in: db)
                        try DeletedTaskRecord(retained, deletedAt: after.updatedAt).save(db)
                        _ = try TaskRecord.deleteOne(db, key: expected.id)
                        try enqueue(current, operation: .delete)
                        if !usesNoopQueue {
                            _ = try SyncQueueRecord.writes(of: [expected.id]).deleteAll(db)
                        }
                        removed = current
                    }
                    return TaskMutationCommit(before: before, after: after,
                                              successor: successor, removedSuccessor: removed)
                }
            }
        } catch TaskReceiptTransactionNoop.unchanged {
            return nil
        }
    }

    private func withAtomicTaskTransaction<Value: Sendable>(
        _ operation: @Sendable () async throws -> Value
    ) async throws -> Value {
        try await TaskWriteAdmission.shared.withPermit(for: taskWriteAdmissionKey) {
            try await Self.retryDependencyTransaction(operation)
        }
    }

    /// Short, dependency-only contention recovery. Each attempt executes a new transaction.
    /// The original connection busy policy and all other repository writes stay unchanged.
    private static let dependencyRetryPauses: [Duration] = [
        .milliseconds(10), .milliseconds(20), .milliseconds(40)
    ]

    private static func retryDependencyTransaction<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async throws -> T {
        var failedAttempts = 0
        while true {
            try _Concurrency.Task<Never, Never>.checkCancellation()
            do {
                return try await operation()
            } catch {
                try _Concurrency.Task<Never, Never>.checkCancellation()
                guard let databaseError = error as? DatabaseError,
                      databaseError.resultCode == .SQLITE_BUSY || databaseError.resultCode == .SQLITE_LOCKED,
                      failedAttempts < dependencyRetryPauses.count else {
                    throw error
                }
                let pause = dependencyRetryPauses[failedAttempts]
                failedAttempts += 1
                try await _Concurrency.Task.sleep(for: pause)
            }
        }
    }

    public func observeAll() -> AsyncThrowingStream<[Task], Error> {
        AsyncThrowingStream { continuation in
            let observation = ValueObservation.tracking { db in
                try TaskRecord.order(Column("updatedAt").desc).fetchAll(db).map { try $0.toDomain() }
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
