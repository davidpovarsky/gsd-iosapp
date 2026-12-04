import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct ArchiveRepositoryRestoreContractTests {
    enum MutationField: String, CaseIterable, Sendable {
        case title, richContent, taskID, childTitle, createdAt, completed, children
    }

    @Test(arguments: MutationField.allCases)
    func transformMayOnlyChangeUpdatedAt(_ field: MutationField) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        var seed = LiveRestoreAtomicSupport.task()
        seed.id = "restore-caf\u{e9}"
        seed.title = "caf\u{e9}"
        seed.richContent = "{\"answer\":\"caf\u{e9}\"}"
        seed.subtasks = [Subtask(id: "child", title: "caf\u{e9}")]
        let archived = try await LiveRestoreAtomicSupport.stage(f, task: seed)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let transforms = SavedClockCounter(), queues = SavedClockCounter()
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            _ = try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
                id: archived.id, queue: f.queue,
                transform: { current in
                    _ = transforms.next()
                    var updated = current
                    updated.updatedAt = Date(timeIntervalSince1970: 1_700_000_121)
                    switch field {
                    case .title: updated.title = "cafe\u{301}"
                    case .richContent: updated.richContent = "{\"answer\":\"cafe\u{301}\"}"
                    case .taskID: updated.id = "restore-cafe\u{301}"
                    case .childTitle: updated.subtasks[0].title = "cafe\u{301}"
                    case .createdAt: updated.createdAt = current.createdAt.addingTimeInterval(0.0001)
                    case .completed: updated.completed.toggle()
                    case .children: updated.subtasks.removeAll()
                    }
                    return updated
                },
                makeQueueItem: { current, _ in
                    _ = queues.next()
                    return SyncQueueItem(id: "never-written", taskId: current.id, operation: .update,
                                         timestamp: 123, payload: current)
                })
        }
        #expect(transforms.count == 1 && queues.count == 0)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    enum QueueField: String, CaseIterable, Sendable {
        case title, richContent, payloadID, taskID, submillisecondDate, operation, nilPayload
    }

    @Test(arguments: QueueField.allCases)
    func queueFactoryMustCarryTheExactRestoredTask(_ field: QueueField) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        var seed = LiveRestoreAtomicSupport.task()
        seed.id = "restore-caf\u{e9}"
        seed.title = "caf\u{e9}"
        seed.richContent = "{\"answer\":\"caf\u{e9}\"}"
        let archived = try await LiveRestoreAtomicSupport.stage(f, task: seed)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            _ = try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
                id: archived.id, queue: f.queue,
                transform: { current in
                    var updated = current
                    updated.updatedAt = Date(timeIntervalSince1970: 1_700_000_121)
                    return updated
                },
                makeQueueItem: { current, _ in
                    var payload = current
                    var taskID = current.id
                    var operation = SyncQueueItem.Operation.update
                    switch field {
                    case .title: payload.title = "cafe\u{301}"
                    case .richContent: payload.richContent = "{\"answer\":\"cafe\u{301}\"}"
                    case .payloadID: payload.id = "restore-cafe\u{301}"
                    case .taskID: taskID = "restore-cafe\u{301}"
                    case .submillisecondDate: payload.updatedAt = current.updatedAt.addingTimeInterval(0.0001)
                    case .operation: operation = .delete
                    case .nilPayload: break
                    }
                    return SyncQueueItem(id: "never-written", taskId: taskID, operation: operation,
                                         timestamp: 123, payload: field == .nilPayload ? nil : payload)
                })
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    @Test(arguments: [false, true])
    func occupiedQueueIDCannotOverwriteAnyExistingItem(sameTask: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.queue.enqueue(SyncQueueItem(
            id: "occupied", taskId: sameTask ? archived.id : "foreign-task",
            operation: .delete, timestamp: 1, status: .failed, serverDatasetGeneration: "retained"))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            _ = try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
                id: archived.id, queue: f.queue, transform: { $0 },
                makeQueueItem: { current, _ in
                    SyncQueueItem(id: "occupied", taskId: current.id, operation: .update,
                                  timestamp: 123, payload: current)
                })
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    @Test(arguments: [false, true])
    func unsupportedQueueFailsBeforeAnyMissingRowFallback(missing: Bool) async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .wrapped)
        defer { f.close() }
        let task = LiveRestoreAtomicSupport.task()
        if !missing { _ = try await LiveRestoreAtomicSupport.stage(f, task: task) }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        await #expect(throws: AtomicArchiveMutationError.unsupportedQueue) {
            try await f.stores[0].restore(task)
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func separatePoolsOnOneFileAreNotAnAtomicRestoreQueuePair() async throws {
        let f = try CompletionAtomicFixture.make(.twoStoresSeparatePools)
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let calls = SavedClockCounter()
        await #expect(throws: AtomicArchiveMutationError.mismatchedQueue) {
            _ = try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
                id: archived.id, queue: GRDBSyncQueueRepository(f.databases[1]),
                transform: { current in _ = calls.next(); return current },
                makeQueueItem: { current, _ in
                    SyncQueueItem(id: "never-written", taskId: current.id, operation: .update,
                                  timestamp: 123, payload: current)
                })
        }
        #expect(calls.count == 0)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    @Test func customArchiveRepositoryMustOptIntoTheWholeRestoreTransaction() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let log = TaskStoreWriteOrderTests.EventLog()
        let custom = TaskStoreWriteOrderTests.LoggingArchive(log: log)
        let calls = SavedClockCounter()
        await #expect(throws: AtomicArchiveMutationError.unsupportedRepository) {
            _ = try await custom.restoreArchivedTaskAndEnqueue(
                id: archived.id, queue: f.queue,
                transform: { current in _ = calls.next(); return current },
                makeQueueItem: { current, _ in
                    SyncQueueItem(id: "never-written", taskId: current.id, operation: .update,
                                  timestamp: 123, payload: current)
                })
        }
        #expect(calls.count == 0 && log.events.isEmpty)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    /// Deliberate live-command conflict policy. Legacy restore(id:) remains separate.
    @Test(arguments: [false, true])
    func simultaneousLiveAndArchivedIdentityPreservesBothCopies(sameVersion: Bool) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_121)
        })
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        var live = archived
        if !sameVersion {
            live.title = "Live version must survive"
            live.richContent = "{\"live\":\"different e\u{301}\"}"
        }
        try await f.repository.upsert(live)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            try await f.stores[0].restore(archived)
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 0 && f.effects.events.isEmpty)
    }

    @Test func absentArchiveDoesNotInvokeEitherFactory() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let task = LiveRestoreAtomicSupport.task()
        try await f.repository.upsert(task)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let calls = SavedClockCounter()
        let result = try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
            id: task.id, queue: f.queue,
            transform: { current in _ = calls.next(); return current },
            makeQueueItem: { current, _ in
                _ = calls.next()
                return SyncQueueItem(id: "never-written", taskId: current.id, operation: .update,
                                     timestamp: 123, payload: current)
            })
        #expect(result == nil && calls.count == 0)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
    }

    @Test func noopDoesNotConsultAnUnrelatedRetainedQueueID() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let retained = SyncQueueItem(
            id: "occupied", taskId: "foreign-task", operation: .delete, timestamp: 1,
            status: .failed, serverDatasetGeneration: "foreign-generation")
        try await f.queue.enqueue(retained)
        let result = try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
            id: archived.id, queue: NoopSyncQueueRepository(), transform: { $0 },
            makeQueueItem: { current, queued in
                #expect(queued.isEmpty)
                return SyncQueueItem(id: "occupied", taskId: current.id, operation: .update,
                                     timestamp: 123, payload: current)
            })
        #expect(result?.enqueued == true)
        #expect(try await f.queue.all() == [retained])
        #expect(try await f.repository.fetch(id: archived.id) != nil)
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().isEmpty)
    }

    @Test func returnedSnapshotUsesSQLiteDatesWhileQueueUsesTheOriginalCodec() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let stamp = Date(timeIntervalSince1970: 1_700_000_121.123456)
        let result = try #require(try await GRDBArchiveRepository(f.databases[0]).restoreArchivedTaskAndEnqueue(
            id: archived.id, queue: f.queue,
            transform: { current in
                var updated = current; updated.updatedAt = stamp; return updated
            },
            makeQueueItem: { current, _ in
                SyncQueueItem(id: "fractional-item", taskId: current.id, operation: .update,
                              timestamp: 1_700_000_122_000, payload: current)
            }))
        let persisted = try #require(try await f.repository.fetch(id: archived.id))
        var intended = archived
        intended.updatedAt = stamp
        #expect(try LiveRestoreAtomicSupport.exactTask(result.task, persisted))
        #expect(result.enqueued)
        let queued = try #require(try await f.queue.all().first)
        #expect(try LiveArchiveAtomicSupport.payloadMatches(queued.payload, intended))
    }

    @Test(arguments: [false, true])
    func failedNormalizedReadbackRollsBackEveryRestorationWrite(malformed: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.queue.enqueue(SavedAtomicFixture.binding(archived))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let body = malformed
            ? "UPDATE tasks SET tags = '[' WHERE id = NEW.id;"
            : "DELETE FROM tasks WHERE id = NEW.id;"
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "CREATE TRIGGER restore_readback_failure AFTER INSERT ON tasks BEGIN \(body) END")
        }
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        #expect(caught != nil)
        if !malformed { #expect(caught as? AtomicArchiveMutationError == .invalidMutation) }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func ignoredArchiveDeletionCannotCommitBothCopies() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER restore_ignore_delete BEFORE DELETE ON archivedTasks
                BEGIN SELECT RAISE(IGNORE); END
                """)
        }
        await #expect(throws: AtomicArchiveMutationError.invalidMutation) {
            try await f.stores[0].restore(archived)
        }
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    /// A whole-transaction rollback is distinct from an ordinary statement ABORT.
    @Test(arguments: [false, true])
    func transactionAbortingQueueFailureCannotEscapeTheOriginalWrite(bound: Bool) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.queue.enqueue(SyncQueueItem(
            id: "retained-delete", taskId: archived.id, operation: .delete, timestamp: 1,
            payload: archived, status: .failed, serverDatasetGeneration: bound ? "original-generation" : nil))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER restore_queue_rollback BEFORE INSERT ON syncQueue
                WHEN NEW.operation = 'update'
                BEGIN SELECT RAISE(ROLLBACK, 'synthetic restore whole transaction abort'); END
                """)
        }
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        print("RESTORE_LIVE whole transaction rollback/bound=\(bound): \(String(describing: caught))")
        #expect(caught is DatabaseError)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func cancellationBeforeAdmissionDoesNotConsumeTheDomainClock() async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_121)
        })
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let work = _Concurrency.Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await LiveRestoreAtomicSupport.perform(f.stores[0], task: archived)
        }
        #expect(await work.value != "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 0 && f.effects.events.isEmpty)
    }
}
