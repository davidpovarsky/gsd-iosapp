import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreCompletionAtomicTests {
    @Test(arguments: SavedWriterMode.allCases)
    func completionPreservesAnEditAfterItsOldExternalRead(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let f = try CompletionAtomicFixture.make(mode, gate: gate)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let operation = _Concurrency.Task { @MainActor in
            await CompletionAtomicFixture.perform(f.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        var edited = try #require(try await f.repository.fetch(id: original.id))
        edited.title = "כותרת חדשה"
        edited.description = "Concurrent current note"
        edited.richContent = "{\"state\":{\"answer\":\"תשובה חדשה\",\"checked\":false}}"
        edited.subtasks.append(Subtask(id: "current-extra", title: "Added while caller held a snapshot"))
        try await f.repository.upsert(edited)
        await gate.release()
        #expect(await operation.value == "success")
        let persisted = try #require(try await f.repository.fetch(id: original.id))
        let child = try #require(try await f.repository.fetch(id: "completion-child-1"))
        print("COMPLETION edit \(mode): first=\(event), title=\(persisted.title)")
        #expect(persisted.completed)
        #expect(persisted.title == edited.title && persisted.description == edited.description)
        #expect(persisted.richContent?.utf8.elementsEqual(edited.richContent!.utf8) == true)
        #expect(persisted.subtasks == edited.subtasks)
        #expect(persisted.dependencies == original.dependencies && persisted.timeEntries == original.timeEntries)
        let source = event == "snapshot" ? edited : original
        #expect(child.title == source.title && child.description == source.description)
        #expect(child.richContent?.utf8.elementsEqual(source.richContent!.utf8) == true)
        #expect(child.subtasks.map(\.title) == source.subtasks.map(\.title))
        #expect(try await f.queue.all().count == 2)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func completionAndSavedTransitionRespectTheActualCommitOrder(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let f = try CompletionAtomicFixture.make(mode, gate: gate)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let operation = _Concurrency.Task { @MainActor in
            await CompletionAtomicFixture.perform(f.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        var saveError: TaskStoreError?
        do { _ = try await f.stores[1].moveToSaved(original) }
        catch let error as TaskStoreError { saveError = error }
        await gate.release()
        let outcome = await operation.value
        let parent = try #require(try await f.repository.fetch(id: original.id))
        let children = try await f.repository.fetchAll().filter { $0.id != original.id }
        print("COMPLETION Saved \(mode): first=\(event), complete=\(outcome), saveError=\(String(describing: saveError))")
        if event == "snapshot" {
            #expect(saveError == nil)
            #expect(outcome == String(describing: TaskStoreError.savedItemRequiresReturn))
            #expect(parent.isSaved && !parent.completed && children.isEmpty)
            #expect(try await f.queue.all().count == 1)
        } else {
            #expect(outcome == "success" && saveError == .completedTaskCannotBeSaved)
            #expect(!parent.isSaved && parent.completed && children.count == 1)
            #expect(try await f.queue.all().count == 2)
        }
        #expect(parent.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func completionNeverRecreatesAParentDeletedAfterItsOldRead(_ mode: SavedWriterMode) async throws {
        let gate = SavedMutationGate(.snapshot)
        let f = try CompletionAtomicFixture.make(mode, gate: gate)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original))
        let operation = _Concurrency.Task { @MainActor in
            await CompletionAtomicFixture.perform(f.stores[0], task: original, gate: gate)
        }
        let event = await gate.firstEvent()
        try await f.stores[1].delete(original)
        await gate.release()
        #expect(await operation.value == "success")
        let all = try await f.repository.fetchAll()
        let queue = try await f.queue.all()
        print("COMPLETION delete \(mode): first=\(event), tasks=\(all.count), queued=\(queue.count)")
        #expect(try await f.repository.fetch(id: original.id) == nil)
        let parentRows = queue.filter { $0.taskId == original.id }
        #expect(parentRows.count == 1 && parentRows.first?.operation == .delete)
        #expect(parentRows.first?.serverDatasetGeneration == "saved-generation")
        let expectedChildren = event == "snapshot" ? 0 : 1
        #expect(all.count == expectedChildren)
        #expect(queue.filter { $0.operation == .create }.count == expectedChildren)
        let trash = try await GRDBTrashRepository(f.databases[0]).fetchAll()
        #expect(trash.count == 1)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func twoConcurrentTogglesReopenAndSpawnExactlyOnce(_ mode: SavedWriterMode) async throws {
        let barrier = DependencyReadBarrier()
        let f = try CompletionAtomicFixture.make(mode, barrier: barrier)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        async let first = CompletionAtomicFixture.perform(f.stores[0], task: original, barrier: barrier)
        async let second = CompletionAtomicFixture.perform(f.stores[1], task: original, barrier: barrier)
        let outcomes = await [first, second]
        let parent = try #require(try await f.repository.fetch(id: original.id))
        let children = try await f.repository.fetchAll().filter { $0.id != original.id }
        let queue = try await f.queue.all()
        print("COMPLETION concurrent \(mode): outcomes=\(outcomes), complete=\(parent.completed), children=\(children.count), queued=\(queue.count)")
        #expect(outcomes == ["success", "success"])
        #expect(!parent.completed && parent.completedAt == nil)
        #expect(children.count == 1)
        #expect(queue.filter { $0.taskId == original.id && $0.operation == .update }.count == 2)
        #expect(queue.filter { $0.operation == .create }.count == 1)
        #expect(f.ids.count == 1)
        #expect(f.effects.events.filter { $0 == "mutation" }.count == 3)
        #expect(parent.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
    }

    @Test func missingCompletionTargetHasNoEffectsOrFactoryEvaluation() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        let before = try await f.snapshot()
        try await f.stores[0].toggleComplete(CompletionAtomicFixture.task())
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 0 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    @Test func savedCompletionRefusesBeforeIDQueueOrEffectsAndKeepsOriginalClockCount() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        var current = CompletionAtomicFixture.task()
        let stale = current
        current.savedAt = current.createdAt
        try await f.repository.upsert(current)
        let before = try await f.snapshot()
        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            try await f.stores[0].toggleComplete(stale)
        }
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 1 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    enum ClockCase: String, CaseIterable, Sendable { case oneOff, repeating, reopen }

    @Test(arguments: ClockCase.allCases)
    func completionPreservesOriginalClockAndFactoryCounts(_ variant: ClockCase) async throws {
        let clock = SavedClockCounter()
        let fixed = Date(timeIntervalSince1970: 1_700_000_120)
        let f = try CompletionAtomicFixture.make(clock: {
            fixed.addingTimeInterval(Double(clock.next() - 1))
        })
        defer { f.close() }
        var original = CompletionAtomicFixture.task()
        if variant == .oneOff { original.recurrence = .none }
        if variant == .reopen { original.completed = true; original.completedAt = original.createdAt }
        try await f.repository.upsert(original)
        try await f.stores[0].toggleComplete(original)
        let parent = try #require(try await f.repository.fetch(id: original.id))
        let rows = try await f.queue.all()
        let update = try #require(rows.first { $0.taskId == original.id })
        print("COMPLETION clock \(variant): reads=\(clock.count), ids=\(f.ids.count)")
        #expect(clock.count == (variant == .repeating ? 3 : 2))
        #expect(f.ids.count == (variant == .reopen ? 0 : 1))
        #expect(parent.updatedAt == fixed)
        #expect(parent.completed == (variant != .reopen))
        #expect(parent.completedAt == (variant == .reopen ? nil : fixed))
        #expect(update.timestamp == Int(fixed.addingTimeInterval(1).timeIntervalSince1970 * 1000))
        if variant == .repeating {
            let child = try #require(try await f.repository.fetch(id: "completion-child-1"))
            let create = try #require(rows.first { $0.operation == .create })
            #expect(child.createdAt == fixed && child.updatedAt == fixed)
            #expect(create.timestamp == Int(fixed.addingTimeInterval(2).timeIntervalSince1970 * 1000))
        } else {
            #expect(rows.count == 1)
            #expect(try await f.repository.fetchAll().count == 1)
        }
    }

    @Test func recurringCompletionKeepsOriginalCloneAndResetRules() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        try await f.stores[0].toggleComplete(original)
        let child = try #require(try await f.repository.fetch(id: "completion-child-1"))
        #expect(child.title == original.title && child.description == original.description)
        #expect(child.urgent == original.urgent && child.important == original.important)
        #expect(child.tags == original.tags && child.dependencies == original.dependencies)
        #expect(child.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
        #expect(child.parentTaskId == "original-root" && child.recurrence == original.recurrence)
        #expect(child.dueDate == original.dueDate?.addingTimeInterval(7 * 86_400))
        #expect(child.subtasks.map(\.title) == original.subtasks.map(\.title))
        #expect(child.subtasks.allSatisfy { !$0.completed })
        #expect(Set(child.subtasks.map(\.id)).count == original.subtasks.count)
        #expect(Set(child.subtasks.map(\.id)).isDisjoint(with: original.subtasks.map(\.id)))
        #expect(!child.completed && child.completedAt == nil && !child.isSaved)
        #expect(child.focusDate == nil && child.focusRank == nil)
        #expect(!child.notificationSent && child.lastNotificationAt == nil && child.snoozedUntil == nil)
        #expect(child.notificationEnabled == original.notificationEnabled && child.notifyBefore == original.notifyBefore)
        #expect(child.estimatedMinutes == original.estimatedMinutes && child.timeSpent == nil && child.timeEntries.isEmpty)
    }

    @Test func completionEffectsSeeBothCommittedRowsAndNormalizedSnapshots() async throws {
        let fixed = Date(timeIntervalSince1970: 1_700_000_120.0004)
        let f = try CompletionAtomicFixture.make(clock: { fixed })
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        let writer = f.databases[0].writer
        f.effects.snapshot = {
            try writer.read { db in
                try String.fetchAll(db, sql: "SELECT id FROM tasks ORDER BY id")
            }
        }
        try await f.stores[0].toggleComplete(original)
        let child = try #require(try await f.repository.fetch(id: "completion-child-1"))
        #expect(f.effects.events == [
            "mutation", "cancel:\(original.id)", "mutation", "schedule:\(child.id)"
        ])
        #expect(f.effects.snapshotErrors.isEmpty)
        #expect(f.effects.observedRows.count == 4)
        #expect(f.effects.observedRows.allSatisfy { $0 == [child.id, original.id].sorted() })
        #expect(f.effects.scheduled == [child])
        #expect(f.effects.scheduled.first?.richContent?.utf8.elementsEqual(child.richContent!.utf8) == true)
    }

    @Test func cancellationFromTheFirstPostcommitCallbackDoesNotSuppressCommittedEffects() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.repository.upsert(original)
        f.effects.onMutation = { withUnsafeCurrentTask { $0?.cancel() } }
        let operation = _Concurrency.Task { @MainActor in
            await CompletionAtomicFixture.perform(f.stores[0], task: original)
        }
        #expect(await operation.value == "success")
        #expect(try await f.repository.fetchAll().count == 2)
        #expect(try await f.queue.all().count == 2)
        #expect(f.effects.events == [
            "mutation", "cancel:\(original.id)", "mutation", "schedule:completion-child-1"
        ])
    }
}
