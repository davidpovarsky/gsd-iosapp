import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreAutoArchiveEligibilityTests {
    typealias Support = AutoArchiveEligibilitySupport

    @Test(arguments: SavedWriterMode.allCases)
    func reopenedAfterSnapshotRemainsLive(_ mode: SavedWriterMode) async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(mode, clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        let mutator = mode == .oneStore ? store : f.stores[1]
        var before: [String: [String]] = [:]
        var events: [String] = []
        var beforeTicks = 0
        let outcome = try await Support.interleave(store, gate: gate) {
            try await mutator.toggleComplete(task)
            let current = try #require(try await f.repository.fetch(id: task.id))
            #expect(!current.completed && current.completedAt == nil)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
            events = f.effects.events
            beforeTicks = ticks.count
        }
        print("AUTOARCHIVE reopened \(mode): \(outcome)")
        #expect(outcome == "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events == events)
        #expect(ticks.count == beforeTicks + 1) // The original selection clock only.
    }

    @Test(arguments: SavedWriterMode.allCases)
    func movedToSavedAfterSnapshotRemainsSaved(_ mode: SavedWriterMode) async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(mode, clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        let mutator = mode == .oneStore ? store : f.stores[1]
        var before: [String: [String]] = [:]
        var events: [String] = []
        var beforeTicks = 0
        let outcome = try await Support.interleave(store, gate: gate) {
            // These are valid shipped commands, not a completed+Saved synthetic UI state.
            try await mutator.toggleComplete(task)
            let reopened = try #require(try await f.repository.fetch(id: task.id))
            _ = try await mutator.moveToSaved(reopened)
            let current = try #require(try await f.repository.fetch(id: task.id))
            #expect(current.isSaved && !current.completed)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
            events = f.effects.events
            beforeTicks = ticks.count
        }
        print("AUTOARCHIVE saved \(mode): \(outcome)")
        #expect(outcome == "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events == events)
        #expect(ticks.count == beforeTicks + 1)
    }

    enum CompletionDateChange: String, CaseIterable, Sendable { case missing, recent, exactCutoff }

    @Test(arguments: CompletionDateChange.allCases)
    func currentCompletionDateRevokesOldSelection(_ change: CompletionDateChange) async throws {
        let now = Support.now
        let cutoff = Support.cutoff
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(.twoStoresSeparatePools, clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var before: [String: [String]] = [:]
        let outcome = try await Support.interleave(store, gate: gate) {
            // A real persisted pull/import-like timestamp change through the second pool.
            var changed = task
            switch change {
            case .missing: changed.completedAt = nil
            case .recent: changed.completedAt = now.addingTimeInterval(-60)
            case .exactCutoff: changed.completedAt = cutoff
            }
            changed.richContent = "{\"answer\":\"עדכני e\u{301}\"}"
            try await GRDBTaskRepository(f.databases[1]).upsert(changed)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
        }
        print("AUTOARCHIVE completion date \(change): \(outcome)")
        #expect(outcome == "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events.isEmpty)
        #expect(ticks.count == 1)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func eligibleMetadataChangeIsArchivedFromCurrentRow(_ mode: SavedWriterMode) async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(mode, clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var expected = task
        let outcome = try await Support.interleave(store, gate: gate) {
            var changed = task
            changed.title = "Current title café"
            changed.description = "תוכן חדש e\u{301}"
            changed.richContent = "{\"document\":{\"answer\":\"e\u{301} עדכני\",\"checked\":false}}"
            changed.subtasks.append(Subtask(id: "latest-child", title: "חדש", completed: true))
            changed.updatedAt = now.addingTimeInterval(10)
            try await GRDBTaskRepository(f.databases.last!).upsert(changed)
            expected = try #require(try await f.repository.fetch(id: task.id))
        }
        #expect(outcome == "success")
        #expect(try await f.repository.fetch(id: task.id) == nil)
        let archived = try #require(try await GRDBArchiveRepository(f.databases[0]).fetchAll().first)
        #expect(try LiveRestoreAtomicSupport.exactTask(archived, expected))
        let pending = try await f.queue.pending()
        #expect(pending.count == 1)
        let deletion = try #require(pending.first)
        #expect(deletion.operation == .delete && deletion.serverDatasetGeneration == "sweep-generation")
        #expect(try LiveArchiveAtomicSupport.payloadMatches(deletion.payload, expected))
        #expect(f.effects.events == ["mutation", "cancel:\(task.id)"])
        #expect(ticks.count == 2)
    }

    @Test func aSkippedCandidateDoesNotStopTheNextEligibleTask() async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(.twoStoresSeparatePools, clock: { now })
        defer { f.close() }
        let first = Support.task("first", order: 20)
        let second = Support.task("second", order: 10)
        try await Support.seed(f, task: first)
        try await Support.seed(f, task: second)
        #expect(try await f.repository.fetchAll().map(\.id) == [first.id, second.id])
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var expected = first
        var events: [String] = []
        let outcome = try await Support.interleave(store, gate: gate) {
            try await f.stores[1].toggleComplete(first)
            expected = try #require(try await f.repository.fetch(id: first.id))
            events = f.effects.events
        }
        #expect(outcome == "success")
        #expect(try await f.repository.fetch(id: first.id) == expected)
        #expect(try await f.repository.fetch(id: second.id) == nil)
        #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().map(\.id) == [second.id])
        #expect(f.effects.events == events + ["mutation", "cancel:\(second.id)"])
        #expect(ticks.count == 2) // One selection and one actual archive.
    }

    @Test func aRemovedCandidateDoesNotCreateNewArchiveRecovery() async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var before: [String: [String]] = [:]
        var events: [String] = []
        let outcome = try await Support.interleave(store, gate: gate) {
            try await f.stores[0].delete(task)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
            events = f.effects.events
        }
        #expect(outcome == "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(f.effects.events == events)
        #expect(ticks.count == 1)
    }

    @Test(arguments: [false, true])
    func selectionTimeAndSettingsStayFrozen(changeToBoundary: Bool) async throws {
        let now = Support.now
        let cutoff = Support.cutoff
        let lastSecond = Support.calendar.startOfDay(for: now).addingTimeInterval(86_399)
        let nextDay = lastSecond.addingTimeInterval(2)
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: {
            ticks.next() == 1 ? lastSecond : nextDay
        })
        var before: [String: [String]] = [:]
        let outcome = try await Support.interleave(store, gate: gate) {
            store.archiveSettings = ArchiveSettings(autoEnabled: false, afterDays: 90)
            if changeToBoundary {
                var changed = task
                changed.completedAt = cutoff
                try await f.repository.upsert(changed)
            }
            before = try await LiveArchiveAtomicSupport.snapshot(f)
        }
        #expect(outcome == "success")
        if changeToBoundary {
            #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
            #expect(ticks.count == 1 && f.effects.events.isEmpty)
        } else {
            #expect(try await f.repository.fetch(id: task.id) == nil)
            let archived = try #require(try await GRDBArchiveRepository(f.databases[0]).fetchAllStamped().first)
            #expect(archived.stampedAt == nextDay)
            #expect(ticks.count == 2)
            #expect(f.effects.events == ["mutation", "cancel:\(task.id)"])
        }
    }

    @Test func newlyEligibleRowsDoNotJoinAnExistingSelection() async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        var initial = Support.task()
        initial.completed = false
        initial.completedAt = nil
        let task = initial
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var before: [String: [String]] = [:]
        let outcome = try await Support.interleave(store, gate: gate) {
            var changed = task
            changed.completed = true
            changed.completedAt = Support.cutoff.addingTimeInterval(-60)
            try await f.repository.upsert(changed)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
        }
        #expect(outcome == "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 1 && f.effects.events.isEmpty)
    }

    /// This newly specified no-op boundary is separate from the data-loss RED cases.
    @Test func anIneligibleRowDoesNotResolveConflictingGenerations() async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        try await f.queue.enqueue(SyncQueueItem(
            id: "conflicting-generation", taskId: task.id, operation: .update,
            timestamp: 3, payload: task, status: .failed,
            serverDatasetGeneration: "another-generation"))
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var before: [String: [String]] = [:]
        let outcome = try await Support.interleave(store, gate: gate) {
            var changed = task
            changed.completed = false
            changed.completedAt = nil
            try await f.repository.upsert(changed)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
        }
        print("AUTOARCHIVE explicit generation no-op policy: \(outcome)")
        #expect(outcome == "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 1 && f.effects.events.isEmpty)
    }

    @Test func malformedMatchingQueueStillRefusesBeforePredicate() async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "UPDATE syncQueue SET payload = '[' WHERE id = ?",
                           arguments: ["retained-write-\(task.id)"])
        }
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now })
        var before: [String: [String]] = [:]
        let outcome = try await Support.interleave(store, gate: gate) {
            var changed = task
            changed.completed = false
            changed.completedAt = nil
            try await f.repository.upsert(changed)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
        }
        #expect(outcome != "success")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 1 && f.effects.events.isEmpty)
    }

    @Test func unsupportedQueueStillRefusesBeforePredicate() async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task)
        let gate = SavedMutationGate(.snapshot)
        let store = Support.store(f, gate: gate, clock: { _ = ticks.next(); return now }, wrappedQueue: true)
        var before: [String: [String]] = [:]
        let outcome = try await Support.interleave(store, gate: gate) {
            var changed = task
            changed.completed = false
            changed.completedAt = nil
            try await f.repository.upsert(changed)
            before = try await LiveArchiveAtomicSupport.snapshot(f)
        }
        #expect(outcome == "unsupportedQueue")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 1 && f.effects.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func anEligibleQueueFailureStillRollsBackEverything(bound: Bool) async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        let task = Support.task()
        try await Support.seed(f, task: task, generation: bound ? "sweep-generation" : nil)
        let store = Support.store(f, clock: { _ = ticks.next(); return now })
        try await f.databases[0].writer.write { db in
            try db.execute(sql: "CREATE TRIGGER sweep_queue_failure BEFORE INSERT ON syncQueue WHEN NEW.operation = 'delete' BEGIN SELECT RAISE(ABORT, 'synthetic sweep queue refusal'); END")
        }
        let before = try await LiveArchiveAtomicSupport.snapshot(f)
        let outcome = await Support.perform(store)
        #expect(outcome == "archiveNotRecorded")
        #expect(try await LiveArchiveAtomicSupport.snapshot(f) == before)
        #expect(ticks.count == 2 && f.effects.events.isEmpty)
    }

    enum ManualState: String, CaseIterable, Sendable { case incomplete, saved, recent, unstamped }

    /// Existing Store API acceptance, not a claim that every state has a manual UI affordance.
    @Test(arguments: ManualState.allCases)
    func manualArchiveStillAcceptsIneligibleRows(_ state: ManualState) async throws {
        let now = Support.now
        let ticks = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: { now })
        defer { f.close() }
        var changed = Support.task()
        switch state {
        case .incomplete: changed.completed = false; changed.completedAt = nil
        case .saved: changed.completed = false; changed.completedAt = nil; changed.savedAt = now
        case .recent: changed.completedAt = now
        case .unstamped: changed.completedAt = nil
        }
        let task = changed
        try await Support.seed(f, task: task)
        let store = Support.store(f, clock: { _ = ticks.next(); return now })
        try await store.archive(task)
        #expect(try await f.repository.fetch(id: task.id) == nil)
        let archived = try #require(try await GRDBArchiveRepository(f.databases[0]).fetchAll().first)
        #expect(try LiveRestoreAtomicSupport.exactTask(archived, task))
        let item = try #require(try await f.queue.pending().first)
        #expect(try LiveArchiveAtomicSupport.payloadMatches(item.payload, task))
        #expect(ticks.count == 1)
        #expect(f.effects.events == ["mutation", "cancel:\(task.id)"])
    }
}
