import Foundation
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreSavedAtomicTests {
    @Test(arguments: SavedWriterMode.allCases)
    func competingSavesAreOneWriteAndOneExistingNoop(_ mode: SavedWriterMode) async throws {
        let barrier = DependencyReadBarrier()
        let fixture = try SavedAtomicFixture.make(mode, barrier: barrier)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }
        let trace = SavedWriterTrace()
        for (index, database) in fixture.databases.enumerated() {
            try await database.writer.writeWithoutTransaction { db in
                db.trace(options: [.statement, .profile]) { event in
                    trace.record(event, writer: index)
                }
            }
        }

        async let first = SavedAtomicFixture.perform(.save, store: fixture.stores[0],
                                                     task: original, barrier: barrier)
        async let second = SavedAtomicFixture.perform(.save, store: fixture.stores[1],
                                                      task: original, barrier: barrier)
        let results = await [first, second]
        try trace.report(mode: mode)
        let persisted = try #require(try await fixture.repository.fetch(id: original.id))
        let rows = try await fixture.queue.all()
        print("SAVED competing \(mode): \(results.map(\.outcome)), queue=\(rows.count), callbacks=\(callbacks); clientRetry=false")
        #expect(results.allSatisfy { $0.outcome == "success" && $0.token == persisted })
        #expect(persisted.isSaved)
        #expect(rows.count == 1 && rows.first?.payload == persisted)
        #expect(callbacks == 1)
        #expect(fixture.reminders.flatMap(\.scheduleCancelCalls) == [.cancel(original.id)])
    }

    @Test(arguments: SavedAtomicAction.allCases, SavedWriterMode.allCases)
    func transitionsPreserveACommittedConcurrentChild(_ action: SavedAtomicAction,
                                                      _ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task(saved: action != .save)
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }

        let operation = _Concurrency.Task { @MainActor in
            await SavedAtomicFixture.perform(action, store: fixture.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        try await fixture.stores[1].addSubtask(to: original, title: "Concurrent child")
        await gate.release()
        let result = await operation.value
        let persisted = try #require(try await fixture.repository.fetch(id: original.id))
        print("SAVED child \(action)/\(mode): first=\(event), outcome=\(result.outcome)")
        #expect(result.outcome == "success" || (action == .undo && result.outcome == "savedItemUnavailable"))
        #expect(persisted.subtasks.map(\.id) == ["concurrent-child"])
        #expect(persisted.title == original.title && persisted.dependencies == original.dependencies)
        #expect(persisted.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
        #expect(persisted.timeEntries == original.timeEntries)
        #expect(try await fixture.queue.all().count == (result.outcome == "success" ? 2 : 1))
        #expect(callbacks == (result.outcome == "success" ? 2 : 1))
    }

    @Test(arguments: SavedAtomicAction.allCases, SavedWriterMode.allCases)
    func transitionsNeverRecreateAConcurrentlyDeletedRow(_ action: SavedAtomicAction,
                                                       _ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task(saved: action != .save)
        try await fixture.repository.upsert(original)
        let operation = _Concurrency.Task { @MainActor in
            await SavedAtomicFixture.perform(action, store: fixture.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        try await fixture.stores[1].delete(original)
        await gate.release()
        let result = await operation.value
        let rows = try await fixture.queue.all()
        print("SAVED delete \(action)/\(mode): first=\(event), outcome=\(result.outcome), queue=\(rows.count)")
        #expect(result.outcome == "success" || result.outcome == "savedItemUnavailable")
        #expect(try await fixture.repository.fetch(id: original.id) == nil)
        #expect(rows.count == 1 && rows.first?.operation == .delete)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func savingCannotOverwriteATimerStartedAfterItsOldRead(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }
        let operation = _Concurrency.Task { @MainActor in
            await SavedAtomicFixture.perform(.save, store: fixture.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        let timerOutcome: String
        do {
            try await fixture.stores[1].startTimer(original)
            timerOutcome = "success"
        } catch let error as TaskStoreError {
            timerOutcome = String(describing: error)
        }
        await gate.release()
        let savedOutcome = await operation.value.outcome
        let persisted = try #require(try await fixture.repository.fetch(id: original.id))
        print("SAVED timer \(mode): first=\(event), save=\(savedOutcome), timer=\(timerOutcome)")
        #expect((savedOutcome == "success" && timerOutcome == "savedItemRequiresReturn")
             || (savedOutcome == "stopTimerBeforeSaving" && timerOutcome == "success"))
        #expect(persisted.isSaved ? persisted.timeEntries == original.timeEntries
                                 : TimeTracking.runningEntry(persisted.timeEntries) != nil)
        #expect(try await fixture.queue.all().count == 1)
        #expect(callbacks == 1)
    }

    @Test(arguments: [SavedWriterMode.twoStoresOneWriter, .twoStoresSeparatePools])
    func undoTokenBelongsToItsOwnCommitNotALaterEdit(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.committed)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate, clock: {
            Date(timeIntervalSince1970: 1_700_000_120.123456)
        })
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }
        let operation = _Concurrency.Task { @MainActor in
            await SavedAtomicFixture.perform(.save, store: fixture.stores[0], task: original, gate: gate)
        }
        #expect(await gate.firstEvent() == "committed")
        let justCommitted = try #require(try await fixture.repository.fetch(id: original.id))
        try await fixture.stores[1].addSubtask(to: original, title: "Later edit")
        await gate.release()
        let outcome = await operation.value
        let token = try #require(outcome.token)
        #expect(outcome.outcome == "success")
        #expect(token == justCommitted)
        #expect(token.subtasks.isEmpty)
        await #expect(throws: TaskStoreError.savedItemUnavailable) {
            try await fixture.stores[0].undoMoveToSaved(token)
        }
        let current = try #require(try await fixture.repository.fetch(id: original.id))
        #expect(current.isSaved && current.subtasks.map(\.id) == ["concurrent-child"])
        #expect(try await fixture.queue.all().count == 2)
        #expect(callbacks == 2)
        #expect(fixture.reminders.flatMap(\.scheduleCancelCalls) == [.cancel(original.id)])
    }

    @Test(arguments: [SavedQueueKind.original, .noop])
    func alreadySavedNoopSkipsClockQueueGenerationAndEffects(_ queueKind: SavedQueueKind) async throws {
        let reads = SavedClockCounter()
        let fixture = try SavedAtomicFixture.make(queueKind: queueKind, clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(reads.next()))
        })
        defer { fixture.close() }
        let current = SavedAtomicFixture.task(saved: true)
        try await fixture.repository.upsert(current)
        try await fixture.queue.enqueue(SavedAtomicFixture.binding(current))
        try await fixture.queue.enqueue(SavedAtomicFixture.binding(current, id: "other", generation: "other-generation"))
        let before = try await fixture.queue.all()
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        let returned = try await fixture.stores[0].moveToSaved(SavedAtomicFixture.task())

        #expect(returned == current)
        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.all() == before)
        #expect(reads.count == 0 && callbacks == 0)
        #expect(fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }

    @Test func savedTimestampAndUndoTokenUseOneClockAndPersistedPrecision() async throws {
        let reads = SavedClockCounter()
        let fixture = try SavedAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_120.123456 + Double(reads.next() - 1))
        })
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        let binding = SavedAtomicFixture.binding(original)
        try await fixture.queue.enqueue(binding)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        let saved = try await fixture.stores[0].moveToSaved(original)
        let persisted = try #require(try await fixture.repository.fetch(id: original.id))
        let rows = try await fixture.queue.all()
        #expect(saved == persisted && saved.savedAt == saved.updatedAt)
        #expect(reads.count == 1)
        #expect(rows.count == 2 && rows.first { $0.id == binding.id } == binding)
        #expect(rows.first { $0.id != binding.id }?.serverDatasetGeneration == "saved-generation")
        // Queue ISO-8601 and SQLite decode can differ below a millisecond.
        // Preserve the original wire representation, not cross-decoder Date identity.
        var authored = original
        authored.savedAt = Date(timeIntervalSince1970: 1_700_000_120.123456)
        authored.updatedAt = authored.savedAt!
        let wireSnapshot = try GSDJSON.value(GSDModel.Task.self, GSDJSON.string(authored))
        #expect(rows.first { $0.id != binding.id }?.payload == wireSnapshot)
        #expect(callbacks == 1)
        try await fixture.stores[0].undoMoveToSaved(saved)
        #expect(try await fixture.repository.fetch(id: saved.id)?.isSaved == false)
        #expect(callbacks == 2)
        #expect(fixture.reminders[0].scheduleCancelCalls == [.cancel(original.id), .schedule(original.id)])
    }

    @Test(arguments: SavedAtomicAction.allCases)
    func missingTargetsKeepTheExistingTypedRefusal(_ action: SavedAtomicAction) async throws {
        let fixture = try SavedAtomicFixture.make()
        defer { fixture.close() }
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }
        let result = await SavedAtomicFixture.perform(action, store: fixture.stores[0],
                                                     task: SavedAtomicFixture.task(saved: true))
        #expect(result.outcome == "savedItemUnavailable")
        #expect(try await fixture.repository.fetchAll().isEmpty)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0 && fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }

    @Test(arguments: SavedAtomicAction.allCases)
    func unsupportedCustomQueuesFailExplicitlyWithoutWriting(_ action: SavedAtomicAction) async throws {
        let fixture = try SavedAtomicFixture.make(queueKind: .wrapped)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task(saved: action != .save)
        try await fixture.repository.upsert(original)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }
        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            switch action {
            case .save: _ = try await fixture.stores[0].moveToSaved(original)
            case .returnToMatrix:
                try await fixture.stores[0].returnToMatrix(id: original.id, quadrant: .urgentImportant, dueDate: nil)
            case .undo: try await fixture.stores[0].undoMoveToSaved(original)
            }
        }
        #expect(try await fixture.repository.fetch(id: original.id) == original)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0 && fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }
}
