import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreLiveArchiveAtomicTests {
    @Test(arguments: SavedWriterMode.allCases)
    func repeatedStaleArchivePreservesRecoveryAgeBytesAndEffects(_ mode: SavedWriterMode) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(mode, clock: {
            Date(timeIntervalSince1970: 1_700_000_200 + Double(ticks.next()))
        })
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        var stale = current
        stale.title = "Old title"
        stale.description = "Old notes"
        stale.richContent = "{\"old\":true}"
        stale.subtasks = []
        try await f.repository.upsert(current)
        try await f.stores[0].archive(current)
        let archive = GRDBArchiveRepository(f.databases[0])
        let first = try #require(try await archive.fetchAll().first)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let effects = f.effects.events
        let clockCount = ticks.count

        try await f.stores[1].archive(stale)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == clockCount)
        #expect(f.effects.events == effects)
        let retained = try #require(try await archive.fetchAll().first)
        #expect(retained == first)
        #expect(retained.richContent?.utf8.elementsEqual(first.richContent!.utf8) == true)
        try await archive.restore(id: current.id)
        let restored = try #require(try await f.repository.fetch(id: current.id))
        #expect(restored == first)
        #expect(restored.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
    }

    @Test(arguments: [SavedWriterMode.twoStoresOneWriter, .twoStoresSeparatePools])
    func anAcknowledgedConcurrentEditorCannotDisappearFromTheRecoveryCopy(
        _ mode: SavedWriterMode
    ) async throws {
        let gate = SavedMutationGate(.snapshot)
        let f = try CompletionAtomicFixture.make(mode, gate: gate)
        defer { f.close() }
        let original = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(original)
        var changed = original
        changed.title = "Acknowledged current title"
        changed.description = "Acknowledged notes"
        changed.richContent = "{\"document\":{\"answer\":\"new e\u{301}\",\"checked\":false}}"
        let edited = changed
        let operation = _Concurrency.Task { @MainActor in
            await LiveArchiveAtomicSupport.perform(f.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        var accepted = false
        var expected = original
        var editorError: Error?
        do {
            accepted = try await f.stores[1].saveEdits(edited, openedAs: original)
            if accepted {
                expected = try #require(try await f.repository.fetch(id: original.id))
            }
        } catch { editorError = error }
        // Always release/join the original product call before making fatal assertions.
        await gate.release()
        let outcome = await operation.value
        if let editorError { throw editorError }
        let archived = try #require(try await GRDBArchiveRepository(f.databases[0]).fetchAll().first)
        let queued = try await f.queue.all()
        print("ARCHIVE_LIVE editor \(mode): first=\(event), accepted=\(accepted), archive=\(outcome)")
        #expect(outcome == "success")
        #expect(accepted == (event == "snapshot"))
        #expect(archived == expected)
        #expect(archived.richContent?.utf8.elementsEqual(expected.richContent!.utf8) == true)
        #expect(try await f.repository.fetch(id: original.id) == nil)
        #expect(queued.count == 1 && queued.first?.operation == .delete)
        #expect(try LiveArchiveAtomicSupport.payloadMatches(queued.first?.payload, expected))
    }

    @Test(arguments: [false, true])
    func aMissingOrTrashedLiveRowDoesNotCreateArchiveRecovery(trashOnly: Bool) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_200 + Double(ticks.next()))
        })
        defer { f.close() }
        let stale = LiveArchiveAtomicSupport.task()
        if trashOnly {
            try await f.repository.upsert(stale)
            try await f.stores[0].delete(stale)
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let effects = f.effects.events
        let clockCount = ticks.count
        try await f.stores[0].archive(stale)
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events == effects)
        #expect(ticks.count == clockCount)
    }

    @Test func currentLiveContentWinsOverAnOlderRecoveryRow() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        var older = current
        older.title = "Previous recovery"
        older.richContent = "{\"previous\":true}"
        let archive = GRDBArchiveRepository(f.databases[0])
        try await archive.archive(older, at: Date(timeIntervalSince1970: 10))
        try await f.repository.upsert(current)
        try await f.stores[0].archive(older)
        let stored = try #require(try await archive.fetchAll().first)
        #expect(stored == current)
        #expect(stored.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
        #expect(try await f.repository.fetch(id: current.id) == nil)
        #expect(try LiveArchiveAtomicSupport.payloadMatches(try await f.queue.all().first?.payload, current))
        #expect(f.effects.events == ["mutation", "cancel:\(current.id)"])
    }

    @Test func oneClockAndOriginalNonDeleteSelectorPreserveGenerationAndOtherRows() async throws {
        let ticks = SavedClockCounter()
        let stamp = Date(timeIntervalSince1970: 1_700_000_200.0004)
        let f = try CompletionAtomicFixture.make(clock: { _ = ticks.next(); return stamp })
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(current)
        for (index, operation) in [SyncQueueItem.Operation.create, .update, .update].enumerated() {
            try await f.queue.enqueue(SyncQueueItem(
                id: "write-\(index)", taskId: current.id, operation: operation,
                timestamp: index + 1, payload: current, status: index == 0 ? .pending : .failed,
                serverDatasetGeneration: "archive-generation"))
        }
        let earlierDelete = SyncQueueItem(
            id: "earlier-delete", taskId: current.id, operation: .delete, timestamp: 0,
            status: .failed, serverDatasetGeneration: "archive-generation")
        let foreign = SyncQueueItem(
            id: "foreign-write", taskId: "foreign-task", operation: .update, timestamp: 7,
            serverDatasetGeneration: "foreign-generation")
        try await f.queue.enqueue(earlierDelete)
        try await f.queue.enqueue(foreign)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "UPDATE syncQueue SET operation = 'legacy-non-delete' WHERE id = 'write-2'")
        }
        try await f.stores[0].archive(current)
        let rows = try await f.queue.all()
        let added = try #require(rows.first { $0.id != earlierDelete.id && $0.id != foreign.id })
        #expect(rows.count == 3 && rows.contains(earlierDelete) && rows.contains(foreign))
        #expect(added.operation == .delete && added.serverDatasetGeneration == "archive-generation")
        #expect(added.timestamp == Int(stamp.timeIntervalSince1970 * 1000))
        #expect(try LiveArchiveAtomicSupport.payloadMatches(added.payload, current))
        #expect(ticks.count == 1)
        #expect(f.effects.events == ["mutation", "cancel:\(current.id)"])
        let archivedStamp = try await f.databases[0].writer.read { db in
            try Date.fetchOne(db, sql: "SELECT archivedAt FROM archivedTasks WHERE id = ?", arguments: [current.id])
        }
        #expect(try #require(archivedStamp).timeIntervalSince1970.rounded() == stamp.timeIntervalSince1970.rounded())
    }

    @Test func noopQueueLeavesRetainedOutboxUntouchedAndStillPublishesOneMutation() async throws {
        let f = try CompletionAtomicFixture.make(queueKind: .noop)
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(current)
        let retained = SavedAtomicFixture.binding(current)
        try await f.queue.enqueue(retained)
        try await f.stores[0].archive(current)
        #expect(try await f.queue.all() == [retained])
        #expect(try await f.repository.fetch(id: current.id) == nil)
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll() == [current])
        #expect(f.effects.events == ["mutation", "cancel:\(current.id)"])
    }

    @Test func committedCallbackCancellationDoesNotSuppressReminderCancellation() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(current)
        let writer = f.databases[0].writer
        f.effects.snapshot = {
            try writer.read { db in
                try ["tasks", "archivedTasks", "syncQueue"].map { table in
                    "\(table):\(try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table)")!)"
                }
            }
        }
        f.effects.onMutation = { withUnsafeCurrentTask { $0?.cancel() } }
        let operation = _Concurrency.Task { @MainActor in
            await LiveArchiveAtomicSupport.perform(f.stores[0], task: current)
        }
        #expect(await operation.value == "success")
        #expect(f.effects.events == ["mutation", "cancel:\(current.id)"])
        #expect(f.effects.snapshotErrors.isEmpty)
        #expect(f.effects.observedRows == Array(
            repeating: ["tasks:0", "archivedTasks:1", "syncQueue:1"], count: 2))
    }

    @Test func cancellationBeforeAdmissionHasNoClockOrPersistentEffects() async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_200)
        })
        defer { f.close() }
        let current = LiveArchiveAtomicSupport.task()
        try await f.repository.upsert(current)
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let operation = _Concurrency.Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await LiveArchiveAtomicSupport.perform(f.stores[0], task: current)
        }
        #expect(await operation.value != "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 0 && f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func generationGroupingRetainsOriginalSwiftEquivalentTaskIDs(conflicting: Bool) async throws {
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = ticks.next(); return Date(timeIntervalSince1970: 1_700_000_200)
        })
        defer { f.close() }
        var current = LiveArchiveAtomicSupport.task()
        current.id = "archive-caf\u{e9}"
        let task = current
        let equivalentID = "archive-cafe\u{301}"
        #expect(task.id == equivalentID && !task.id.utf8.elementsEqual(equivalentID.utf8))
        try await f.repository.upsert(task)
        let equivalent = SyncQueueItem(
            id: "equivalent-binding", taskId: equivalentID, operation: .update,
            timestamp: 1, payload: task, status: .failed, serverDatasetGeneration: "equivalent-generation")
        try await f.queue.enqueue(equivalent)
        if conflicting {
            try await f.queue.enqueue(SavedAtomicFixture.binding(task, generation: "other-generation"))
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        var caught: Error?
        do { try await f.stores[0].archive(task) } catch { caught = error }
        if conflicting {
            #expect(caught as? SyncQueueGenerationError == .conflictingGenerations)
            #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
            #expect(ticks.count == 0 && f.effects.events.isEmpty)
        } else {
            #expect(caught == nil)
            let rows = try await f.queue.all()
            #expect(rows.count == 2 && rows.contains(equivalent))
            let added = try #require(rows.first { $0.id != equivalent.id })
            #expect(added.serverDatasetGeneration == "equivalent-generation")
            #expect(added.taskId.utf8.elementsEqual(task.id.utf8))
            #expect(ticks.count == 1)
        }
    }
}
