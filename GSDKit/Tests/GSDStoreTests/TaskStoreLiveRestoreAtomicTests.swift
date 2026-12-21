import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreLiveRestoreAtomicTests {
    @Test(arguments: SavedWriterMode.allCases)
    func staleCardRestoresTheCurrentArchivedTask(_ mode: SavedWriterMode) async throws {
        let f = try CompletionAtomicFixture.make(mode)
        defer { f.close() }
        let current = try await LiveRestoreAtomicSupport.stage(f)
        try await f.stores[1].restore(LiveRestoreAtomicSupport.stale(current))
        let restored = try #require(try await f.repository.fetch(id: current.id))
        var expected = current
        expected.updatedAt = LiveRestoreAtomicSupport.stamp
        #expect(try LiveRestoreAtomicSupport.exactTask(restored, expected))
        #expect(restored.richContent.map { Array($0.utf8) } == current.richContent.map { Array($0.utf8) })
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().isEmpty)
        let queued = try await f.queue.all()
        #expect(queued.count == 1 && queued.first?.operation == .update)
        #expect(try LiveArchiveAtomicSupport.payloadMatches(queued.first?.payload, expected))
        #expect(f.effects.events == ["mutation"] && f.effects.scheduled.isEmpty)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func repeatedStaleRestorePreservesTheAcknowledgedLiveEdit(_ mode: SavedWriterMode) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(mode, clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(ticks.next()))
        })
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.stores[0].restore(archived)
        let opened = try #require(try await f.repository.fetch(id: archived.id))
        var edit = opened
        edit.title = "Accepted newer edit"
        edit.richContent = "{\"document\":{\"answer\":\"new e\u{301} עריכה\",\"checked\":false}}"
        edit.subtasks.append(Subtask(id: "new-after-restore", title: "Keep this child"))
        #expect(try await f.stores[1].saveEdits(edit, openedAs: opened))
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let beforeTicks = ticks.count
        f.effects.events.removeAll()
        try await f.stores[0].restore(archived)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == beforeTicks && f.effects.events.isEmpty)
    }

    enum Missing: String, CaseIterable, Sendable { case neverArchived, permanentlyDeleted, restoredThenTrashed }

    @Test(arguments: Missing.allCases)
    func staleRestoreDoesNotRecreateAMissingArchive(_ missing: Missing) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(ticks.next()))
        })
        defer { f.close() }
        let archived = LiveRestoreAtomicSupport.task()
        let archive = GRDBArchiveRepository(f.databases[0])
        switch missing {
        case .neverArchived:
            break
        case .permanentlyDeleted:
            try await archive.archive(archived, at: LiveRestoreAtomicSupport.buried)
            try await f.stores[0].deletePermanently(archived)
        case .restoredThenTrashed:
            try await archive.archive(archived, at: LiveRestoreAtomicSupport.buried)
            try await f.stores[0].restore(archived)
            let live = try #require(try await f.repository.fetch(id: archived.id))
            try await f.stores[0].delete(live)
            #expect(try await GRDBTrashRepository(f.databases[0]).fetchAll().count == 1)
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let beforeTicks = ticks.count
        f.effects.events.removeAll()
        try await f.stores[0].restore(archived)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(try await f.repository.fetch(id: archived.id) == nil)
        #expect(ticks.count == beforeTicks && f.effects.events.isEmpty)
    }

    @Test(arguments: [SavedWriterMode.twoStoresOneWriter, .twoStoresSeparatePools])
    func acknowledgedEditCannotBeOverwrittenByTheOriginalSecondWrite(_ mode: SavedWriterMode) async throws {
        let f = try CompletionAtomicFixture.make(mode)
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let gate = SavedMutationGate(.snapshot)
        let store = LiveRestoreAtomicSupport.gapStore(f, gate: gate)
        let work = _Concurrency.Task { @MainActor in
            await LiveRestoreAtomicSupport.perform(store, task: archived, gate: gate)
        }
        let first = await gate.firstEvent()
        var expected: GSDModel.Task?
        var editError: String?
        do {
            let opened = try #require(try await f.repository.fetch(id: archived.id))
            var edit = opened
            edit.title = "Acknowledged between old writes"
            edit.richContent = "{\"document\":{\"answer\":\"e\u{301} concurrent\"}}"
            edit.subtasks.append(Subtask(id: "concurrent-child", title: "שמור"))
            #expect(try await f.stores[1].saveEdits(edit, openedAs: opened))
            expected = try await f.repository.fetch(id: archived.id)
        } catch {
            editError = String(describing: error)
        }
        await gate.release()
        let outcome = await work.value
        print("RESTORE_LIVE gap \(mode): first=\(first), restore=\(outcome), editError=\(String(describing: editError))")
        #expect(first == "snapshot" || first == "finished")
        #expect(outcome == "success" && editError == nil)
        let accepted = try #require(expected)
        let final = try #require(try await f.repository.fetch(id: archived.id))
        #expect(try LiveRestoreAtomicSupport.exactTask(final, accepted))
        #expect(final.richContent.map { Array($0.utf8) } == accepted.richContent.map { Array($0.utf8) })
    }

    @Test(arguments: [false, true])
    func callbackObservesOnlyTheCommittedRestoration(noop: Bool) async throws {
        let f = try CompletionAtomicFixture.make(queueKind: noop ? .noop : .original)
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let writer = f.databases[0].writer
        f.effects.snapshot = {
            try writer.read { db in
                try ["tasks", "archivedTasks", "syncQueue"].map { table in
                    "\(table):\(try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table)")!)"
                }
            }
        }
        try await f.stores[0].restore(archived)
        #expect(f.effects.events == ["mutation"] && f.effects.snapshotErrors.isEmpty)
        #expect(f.effects.observedRows == [["tasks:1", "archivedTasks:0", "syncQueue:\(noop ? 0 : 1)"]])
        #expect(f.effects.scheduled.isEmpty)
    }

    @Test func callbackCancellationCannotUndoAnAlreadyCommittedRestoration() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        f.effects.onMutation = { withUnsafeCurrentTask { $0?.cancel() } }
        let operation = _Concurrency.Task { @MainActor in
            await LiveRestoreAtomicSupport.perform(f.stores[0], task: archived)
        }
        #expect(await operation.value == "success")
        #expect(try await f.repository.fetch(id: archived.id) != nil)
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().isEmpty)
        #expect(try await f.queue.all().count == 1)
        #expect(f.effects.events == ["mutation"])
    }

    @Test func cancellationBeforeAdmissionHasNoPersistentEffects() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let operation = _Concurrency.Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await LiveRestoreAtomicSupport.perform(f.stores[0], task: archived)
        }
        #expect(await operation.value != "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
    }

    @Test func twoClocksAndEveryRetainedOutboxRowKeepTheOriginalOrder() async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(ticks.next()))
        })
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        for (id, taskID, operation) in [
            ("retained-delete", archived.id, SyncQueueItem.Operation.delete),
            ("retained-write", archived.id, .update),
            ("foreign-row", "foreign-task", .create)
        ] {
            try await f.queue.enqueue(SyncQueueItem(
                id: id, taskId: taskID, operation: operation, timestamp: 1,
                payload: archived, status: .failed, serverDatasetGeneration: "original-generation"))
        }
        let before = try await LiveRestoreAtomicSupport.queuedBytes(f)
        try await f.stores[0].restore(archived)
        let restored = try #require(try await f.repository.fetch(id: archived.id))
        let rows = try await f.queue.all()
        let added = try #require(rows.first { !["retained-delete", "retained-write", "foreign-row"].contains($0.id) })
        #expect(restored.updatedAt == Date(timeIntervalSince1970: 1_700_000_121))
        #expect(added.timestamp == 1_700_000_122_000 && ticks.count == 2)
        #expect(added.serverDatasetGeneration == "original-generation" && added.operation == .update)
        #expect(try LiveArchiveAtomicSupport.payloadMatches(added.payload, restored))
        let allBytes = try await LiveRestoreAtomicSupport.queuedBytes(f)
        #expect(rows.count == 4 && before.allSatisfy(allBytes.contains))
        #expect(f.effects.events == ["mutation"])
    }

    @Test func noopKeepsTheRetainedOutboxAndStillPublishesOnce() async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .noop)
        defer { f.close() }
        let archived = try await LiveRestoreAtomicSupport.stage(f)
        try await f.queue.enqueue(SavedAtomicFixture.binding(archived))
        let before = try await LiveRestoreAtomicSupport.queuedBytes(f)
        try await f.stores[0].restore(archived)
        #expect(try await LiveRestoreAtomicSupport.queuedBytes(f) == before)
        #expect(try await f.repository.fetch(id: archived.id) != nil)
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().isEmpty)
        #expect(f.effects.events == ["mutation"])
    }

    @Test(arguments: [false, true])
    func generationResolutionKeepsSwiftEquivalentTaskIDs(conflicting: Bool) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        var proposed = LiveRestoreAtomicSupport.task()
        proposed.id = "restore-caf\u{e9}"
        let archived = try await LiveRestoreAtomicSupport.stage(f, task: proposed)
        let equivalentID = "restore-cafe\u{301}"
        #expect(archived.id == equivalentID && !archived.id.utf8.elementsEqual(equivalentID.utf8))
        let retained = SyncQueueItem(
            id: "equivalent-generation", taskId: equivalentID, operation: .delete,
            timestamp: 1, status: .failed, serverDatasetGeneration: "original-generation")
        try await f.queue.enqueue(retained)
        if conflicting {
            try await f.queue.enqueue(SavedAtomicFixture.binding(archived, generation: "other-generation"))
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        var caught: Error?
        do { try await f.stores[0].restore(archived) } catch { caught = error }
        if conflicting {
            #expect(caught as? SyncQueueGenerationError == .conflictingGenerations)
            #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
            #expect(ticks.count == 1 && f.effects.events.isEmpty)
        } else {
            #expect(caught == nil)
            let rows = try await f.queue.all()
            let added = try #require(rows.first { $0.id != retained.id })
            #expect(rows.count == 2 && rows.contains(retained))
            #expect(added.serverDatasetGeneration == "original-generation")
            #expect(added.taskId.utf8.elementsEqual(archived.id.utf8))
            #expect(ticks.count == 2 && f.effects.events == ["mutation"])
        }
    }
}
