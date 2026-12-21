import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreEditorSaveAtomicTests {
    enum CurrentState: String, CaseIterable, Sendable { case completed, saved }
    enum Removal: String, CaseIterable, Sendable { case trash, archive }

    @Test(arguments: SavedWriterMode.allCases, CurrentState.allCases)
    func editPreservesCurrentContentAndLifecycleAfterItsOldRead(
        _ mode: SavedWriterMode, _ state: CurrentState
    ) async throws {
        let gate = SavedMutationGate(.snapshot)
        let f = try CompletionAtomicFixture.make(mode, gate: gate)
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        var edited = original
        edited.important = false
        let submitted = edited
        let operation = _Concurrency.Task { @MainActor in
            await EditorSaveAtomicSupport.perform(
                f.stores[0], edited: submitted, original: original, gate: gate)
        }
        let event = await gate.firstEvent()
        var current = try #require(try await f.repository.fetch(id: original.id))
        current.title = "כותרת ממכשיר נוסף"
        current.description = "Current readable content"
        current.richContent = "{\"state\":{\"answer\":\"e\u{301} תשובה\",\"checked\":false}}"
        current.subtasks.append(Subtask(id: "current-child", title: "Current checklist"))
        current.dependencies.append("current-prerequisite")
        current.timeEntries.append(TimeEntry(
            id: "current-time", startedAt: original.createdAt.addingTimeInterval(10),
            endedAt: original.createdAt.addingTimeInterval(30)))
        current.completed = state == .completed
        current.completedAt = state == .completed ? original.createdAt.addingTimeInterval(90) : nil
        current.savedAt = state == .saved ? original.createdAt.addingTimeInterval(100) : nil
        try await GRDBTaskRepository(f.databases.last!).upsert(current)
        await gate.release()
        let outcome = await operation.value
        let stored = try #require(try await f.repository.fetch(id: original.id))
        let rows = try await f.queue.all()
        print("EDITOR_SAVE current \(mode)/\(state): first=\(event), outcome=\(outcome)")
        #expect(outcome == "saved")
        #expect(!stored.important)
        #expect(stored.title == current.title && stored.description == current.description)
        #expect(stored.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
        #expect(stored.subtasks == current.subtasks && stored.dependencies == current.dependencies)
        #expect(stored.timeEntries == current.timeEntries && stored.timeSpent == current.timeSpent)
        #expect(stored.completed == current.completed && stored.completedAt == current.completedAt)
        #expect(stored.savedAt == current.savedAt && stored.createdAt == current.createdAt)
        #expect(rows.count == 1 && rows.first?.operation == .update)
        if event == "snapshot" {
            let payload = try #require(rows.first?.payload)
            #expect(payload.title == current.title && payload.completed == current.completed)
            #expect(payload.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
        }
    }

    @Test(arguments: SavedWriterMode.allCases, Removal.allCases)
    func aRemovedTaskIsNeverRecreatedByAnInFlightEditor(
        _ mode: SavedWriterMode, _ removal: Removal
    ) async throws {
        let gate = SavedMutationGate(.snapshot)
        let f = try CompletionAtomicFixture.make(mode, gate: gate)
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        try await f.queue.enqueue(SavedAtomicFixture.binding(original))
        var edited = original
        edited.title = "Editor title"
        let submitted = edited
        let operation = _Concurrency.Task { @MainActor in
            await EditorSaveAtomicSupport.perform(
                f.stores[0], edited: submitted, original: original, gate: gate)
        }
        let event = await gate.firstEvent()
        // The new command may have finished without an external read. Do not let
        // a later archive read become the obsolete editor barrier in that case.
        if event == "finished" { await gate.release() }
        let live = try #require(try await f.repository.fetch(id: original.id))
        switch removal {
        case .trash: try await f.stores[1].delete(live)
        case .archive: try await f.stores[1].archive(live)
        }
        let afterRemoval = try await EditorSaveAtomicSupport.snapshot(f)
        await gate.release()
        let outcome = await operation.value
        let rows = try await f.queue.all()
        print("EDITOR_SAVE removed \(mode)/\(removal): first=\(event), outcome=\(outcome), rows=\(rows.count)")
        #expect(outcome == (event == "snapshot" ? "missing" : "saved"))
        #expect(try await f.repository.fetch(id: original.id) == nil)
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == afterRemoval)
        #expect(rows.filter { $0.taskId == original.id }.allSatisfy { $0.operation == .delete })
        if removal == .trash {
            #expect(try await GRDBTrashRepository(f.databases[0]).fetchAll().count == 1)
        } else {
            #expect(try await GRDBArchiveRepository(f.databases[0]).fetchAll().count == 1)
        }
    }

    @Test(arguments: SavedWriterMode.allCases)
    func twoConcurrentEditorsKeepBothDisjointChanges(_ mode: SavedWriterMode) async throws {
        let barrier = DependencyReadBarrier()
        let f = try CompletionAtomicFixture.make(mode, barrier: barrier)
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        var titleEdit = original
        titleEdit.title = "Window one title"
        var contentEdit = original
        contentEdit.description = "Window two readable text"
        contentEdit.richContent = "{\"state\":{\"window\":2,\"answer\":\"עברית\"}}"
        let titleSubmission = titleEdit
        let contentSubmission = contentEdit
        async let first = EditorSaveAtomicSupport.perform(
            f.stores[0], edited: titleSubmission, original: original, barrier: barrier)
        async let second = EditorSaveAtomicSupport.perform(
            f.stores[1], edited: contentSubmission, original: original, barrier: barrier)
        let outcomes = await [first, second]
        let stored = try #require(try await f.repository.fetch(id: original.id))
        let rows = try await f.queue.all()
        print("EDITOR_SAVE concurrent \(mode): outcomes=\(outcomes), queued=\(rows.count)")
        #expect(outcomes == ["saved", "saved"])
        #expect(stored.title == titleEdit.title && stored.description == contentEdit.description)
        #expect(stored.richContent?.utf8.elementsEqual(contentEdit.richContent!.utf8) == true)
        #expect(stored.subtasks == original.subtasks && stored.timeEntries == original.timeEntries)
        #expect(rows.count == 2 && rows.allSatisfy { $0.operation == .update })
        #expect(f.effects.events.filter { $0 == "mutation" }.count == 2)
        #expect(f.ids.count == 0)
    }

    @Test func anInitiallyMissingEditorTargetReturnsFalseWithoutEffects() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(clock.next()))
        })
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        #expect(try await f.stores[0].saveEdits(original, openedAs: original) == false)
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(clock.count == 0 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    @Test func unchangedEditorStillUsesOriginalTwoClockAndNormalizationPolicy() async throws {
        let clock = SavedClockCounter()
        let fixed = Date(timeIntervalSince1970: 1_700_000_120)
        let f = try CompletionAtomicFixture.make(clock: {
            fixed.addingTimeInterval(Double(clock.next() - 1))
        })
        defer { f.close() }
        var current = EditorSaveAtomicSupport.task()
        current.tags = ["Work", "work", "עברית", "Work", "HOME"]
        current.notifyBefore = nil
        try await f.repository.upsert(current)
        var settings = f.stores[0].notificationSettings
        settings.defaultReminder = 60
        f.stores[0].notificationSettings = settings
        #expect(try await f.stores[0].saveEdits(current, openedAs: current))
        let stored = try #require(try await f.repository.fetch(id: current.id))
        let item = try #require(try await f.queue.all().first)
        #expect(clock.count == 2)
        #expect(stored.updatedAt == fixed && stored.createdAt == current.createdAt)
        #expect(item.timestamp == Int(fixed.addingTimeInterval(1).timeIntervalSince1970 * 1000))
        #expect(stored.tags == ["work", "עברית", "home"] && stored.notifyBefore == 60)
        #expect(item.payload == stored)
        #expect(stored.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
        #expect(f.effects.events == ["mutation", "schedule:\(current.id)"])
        #expect(f.ids.count == 0)
    }

    @Test func originalContentAndReminderGroupsRemainAuthoritative() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        var current = original
        current.title = "Current unedited title"
        current.notifyBefore = 60
        current.completed = true
        current.completedAt = current.createdAt.addingTimeInterval(15)
        try await f.repository.upsert(current)
        var edited = original
        edited.id = "ignored-editor-identity"
        edited.description = "Changed plain text without a new document"
        edited.dueDate = original.dueDate?.addingTimeInterval(86_400)
        edited.notificationEnabled = false
        edited.notifyBefore = 5
        #expect(try await f.stores[0].saveEdits(edited, openedAs: original))
        let stored = try #require(try await f.repository.fetch(id: original.id))
        #expect(stored.title == current.title && stored.completed && stored.completedAt == current.completedAt)
        #expect(stored.description == edited.description && stored.richContent == "")
        #expect(stored.dueDate == edited.dueDate && !stored.notificationEnabled && stored.notifyBefore == 5)
        #expect(try await f.repository.fetch(id: edited.id) == nil)
        #expect(try await f.repository.fetchAll().count == 1)
    }

    @Test func currentSavedStateCancelsItsReminderAndRejectsInvalidCompletedSavedRowsFirst() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(clock.next()))
        })
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        var saved = original
        saved.savedAt = saved.createdAt
        try await f.repository.upsert(saved)
        var edited = original
        edited.title = "Saved edited title"
        #expect(try await f.stores[0].saveEdits(edited, openedAs: original))
        #expect(try await f.repository.fetch(id: saved.id)?.savedAt == saved.savedAt)
        #expect(f.effects.events == ["mutation", "cancel:\(saved.id)"])
        #expect(clock.count == 2)
        var invalid = try #require(try await f.repository.fetch(id: saved.id))
        invalid.completed = true
        invalid.title = ""
        try await f.repository.upsert(invalid)
        try await f.queue.enqueue(SavedAtomicFixture.binding(invalid, id: "generation-a", generation: "A"))
        try await f.queue.enqueue(SavedAtomicFixture.binding(invalid, id: "generation-b", generation: "B"))
        let before = try await EditorSaveAtomicSupport.snapshot(f)
        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            try await f.stores[0].saveEdits(invalid, openedAs: invalid)
        }
        #expect(try await EditorSaveAtomicSupport.snapshot(f) == before)
        #expect(clock.count == 2 && f.effects.events.count == 2)
    }

    @Test func editorEffectsObserveTheCommittedNormalizedRow() async throws {
        let fixed = Date(timeIntervalSince1970: 1_700_000_120.0004)
        let f = try CompletionAtomicFixture.make(clock: { fixed })
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        let writer = f.databases[0].writer
        f.effects.snapshot = {
            try writer.read { db in
                try String.fetchAll(db, sql: "SELECT title FROM tasks ORDER BY id")
            }
        }
        var edited = original
        edited.title = "Committed editor title"
        #expect(try await f.stores[0].saveEdits(edited, openedAs: original))
        let stored = try #require(try await f.repository.fetch(id: original.id))
        #expect(f.effects.events == ["mutation", "schedule:\(original.id)"])
        #expect(f.effects.snapshotErrors.isEmpty)
        #expect(f.effects.observedRows == [[edited.title], [edited.title]])
        #expect(f.effects.scheduled == [stored])
        #expect(f.effects.scheduled.first?.richContent?.utf8.elementsEqual(stored.richContent!.utf8) == true)
    }

    @Test func cancellationAfterCommitDoesNotSuppressEditorReminderEffects() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let original = EditorSaveAtomicSupport.task()
        try await f.repository.upsert(original)
        f.effects.onMutation = { withUnsafeCurrentTask { $0?.cancel() } }
        var edited = original
        edited.title = "Committed despite later cancellation"
        let submitted = edited
        let operation = _Concurrency.Task { @MainActor in
            await EditorSaveAtomicSupport.perform(f.stores[0], edited: submitted, original: original)
        }
        #expect(await operation.value == "saved")
        #expect(try await f.repository.fetch(id: original.id)?.title == edited.title)
        #expect(try await f.queue.all().count == 1)
        #expect(f.effects.events == ["mutation", "schedule:\(original.id)"])
    }
}
