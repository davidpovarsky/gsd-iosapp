import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreSnoozeMutationTests {
    private func snooze(_ fixture: SavedAtomicFixture, task: GSDModel.Task,
                        gate: SavedMutationGate) async -> String {
        let outcome: String
        do {
            try await fixture.stores[0].snooze(task, by: .oneHour)
            outcome = "success"
        } catch {
            outcome = String(describing: error)
        }
        await gate.finished()
        return outcome
    }

    @Test(arguments: SavedWriterMode.allCases)
    func snoozePreservesAConcurrentChild(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }
        let operation = _Concurrency.Task { @MainActor in
            await snooze(fixture, task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        try await fixture.stores[1].addSubtask(to: original, title: "Concurrent child")
        await gate.release()
        #expect(await operation.value == "success")
        let persisted = try #require(try await fixture.repository.fetch(id: original.id))
        print("SNOOZE child \(mode): first=\(event), children=\(persisted.subtasks.count)")
        #expect(persisted.subtasks.map(\.id) == ["concurrent-child"])
        #expect(persisted.title == original.title && persisted.description == original.description)
        #expect(persisted.dependencies == original.dependencies && persisted.timeEntries == original.timeEntries)
        #expect(persisted.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
        #expect(persisted.snoozedUntil == Date(timeIntervalSince1970: 1_700_003_720))
        #expect(try await fixture.queue.all().count == 2)
        #expect(callbacks == 2)
        #expect(fixture.reminders.flatMap(\.scheduleCancelCalls) == [.schedule(original.id)])
    }

    @Test(arguments: SavedWriterMode.allCases)
    func snoozePreservesAConcurrentSavedTransition(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }
        let operation = _Concurrency.Task { @MainActor in
            await snooze(fixture, task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        _ = try await fixture.stores[1].moveToSaved(original)
        await gate.release()
        #expect(await operation.value == "success")
        let persisted = try #require(try await fixture.repository.fetch(id: original.id))
        print("SNOOZE Saved \(mode): first=\(event), isSaved=\(persisted.isSaved)")
        #expect(persisted.isSaved)
        #expect(persisted.title == original.title && persisted.dependencies == original.dependencies)
        #expect(persisted.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
        #expect(persisted.notificationSent == original.notificationSent)
        #expect(try await fixture.queue.all().count == 2)
        #expect(callbacks == 2)
        let calls = fixture.reminders.flatMap(\.scheduleCancelCalls)
        #expect(calls.filter { $0 == .cancel(original.id) }.count == 1)
        #expect(calls.filter { $0 == .schedule(original.id) }.count == 1)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func snoozeNeverRecreatesAConcurrentlyDeletedTask(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let fixture = try SavedAtomicFixture.make(mode, gate: gate)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        try await fixture.queue.enqueue(SavedAtomicFixture.binding(original))
        let operation = _Concurrency.Task { @MainActor in
            await snooze(fixture, task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        try await fixture.stores[1].delete(original)
        await gate.release()
        #expect(await operation.value == "success")
        let rows = try await fixture.queue.all()
        print("SNOOZE delete \(mode): first=\(event), queued=\(rows.count)")
        #expect(try await fixture.repository.fetch(id: original.id) == nil)
        #expect(rows.count == 1 && rows.first?.operation == .delete)
        #expect(rows.first?.serverDatasetGeneration == "saved-generation")
    }

    @Test func missingSnoozeTargetHasNoClockQueueCallbackOrReminderEffect() async throws {
        let clock = SavedClockCounter()
        let fixture = try SavedAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { fixture.close() }
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }
        let missing = SavedAtomicFixture.task()
        try await fixture.stores[0].snooze(missing, by: .oneHour)
        #expect(try await fixture.repository.fetch(id: missing.id) == nil)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(clock.count == 0 && callbacks == 0)
        #expect(fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }

    @Test func oneClockDefinesThePersistedAndQueuedSnoozeWithoutReplacingCurrentFields() async throws {
        let clock = SavedClockCounter()
        let fixed = Date(timeIntervalSince1970: 1_700_000_120)
        let fixture = try SavedAtomicFixture.make(clock: {
            fixed.addingTimeInterval(Double(clock.next() - 1))
        })
        defer { fixture.close() }
        let stale = SavedAtomicFixture.task()
        var current = stale
        current.title = "כותרת עדכנית"
        current.description = "Current notes"
        current.completed = true
        current.completedAt = fixed
        current.updatedAt = fixed
        current.snoozedUntil = fixed.addingTimeInterval(3600)
        try await fixture.repository.upsert(current)
        let binding = SavedAtomicFixture.binding(current)
        try await fixture.queue.enqueue(binding)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        // The same timestamp/preset remains a write, as in the original Store.
        try await fixture.stores[0].snooze(stale, by: .oneHour)

        let persisted = try #require(try await fixture.repository.fetch(id: current.id))
        let rows = try await fixture.queue.all()
        let update = try #require(rows.first { $0.id != binding.id })
        print("SNOOZE clock reads=\(clock.count), queueTimestamp=\(update.timestamp)")
        #expect(clock.count == 1)
        #expect(persisted == current)
        #expect(persisted.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
        #expect(rows.count == 2 && rows.contains(binding))
        #expect(update.operation == .update && update.payload == persisted)
        #expect(update.timestamp == Int(fixed.timeIntervalSince1970 * 1000))
        #expect(update.serverDatasetGeneration == binding.serverDatasetGeneration)
        #expect(callbacks == 1)
        #expect(fixture.reminders[0].scheduleCancelCalls == [.schedule(current.id)])
    }

    enum Failure: String, CaseIterable, Sendable { case queue, row }

    @Test(arguments: Failure.allCases)
    func snoozeFailureRollsBackTheRowOutboxAndPostcommitEffects(_ failure: Failure) async throws {
        let fixture = try SavedAtomicFixture.make()
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        let binding = SavedAtomicFixture.binding(original)
        try await fixture.queue.enqueue(binding)
        let beforeRow = try await fixture.databases[0].writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM tasks WHERE id = 'saved-parent'")?.description
        }
        let trigger = failure == .queue
            ? "CREATE TRIGGER snooze_abort BEFORE INSERT ON syncQueue BEGIN SELECT RAISE(ABORT, 'synthetic snooze queue failure'); END"
            : "CREATE TRIGGER snooze_abort BEFORE UPDATE ON tasks BEGIN SELECT RAISE(ABORT, 'synthetic snooze row failure'); END"
        try await fixture.databases[0].writer.write { db in try db.execute(sql: trigger) }
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: DatabaseError.self) {
            try await fixture.stores[0].snooze(original, by: .oneHour)
        }

        let afterRow = try await fixture.databases[0].writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM tasks WHERE id = 'saved-parent'")?.description
        }
        print("SNOOZE failure \(failure): callbacks=\(callbacks)")
        #expect(afterRow == beforeRow)
        #expect(try await fixture.queue.all() == [binding])
        #expect(callbacks == 0)
        #expect(fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }

    @Test func unsupportedSnoozeQueueFailsBeforeWriting() async throws {
        let fixture = try SavedAtomicFixture.make(queueKind: .wrapped)
        defer { fixture.close() }
        let original = SavedAtomicFixture.task()
        try await fixture.repository.upsert(original)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            try await fixture.stores[0].snooze(original, by: .oneHour)
        }

        #expect(try await fixture.repository.fetch(id: original.id) == original)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0)
        #expect(fixture.reminders[0].scheduleCancelCalls.isEmpty)
    }
}
