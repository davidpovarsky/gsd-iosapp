import Foundation
import GRDB
import Synchronization
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct TaskMutationUndoTests {
    typealias F = PlannedDatePreservationFixture
    enum Edit: String, CaseIterable, Sendable { case quadrant, planned, due, add, remove, completed }

    final class Calls { var mutations = 0 }
    final class Factories: Sendable {
        let clocks = Mutex(0)
        let identities = Mutex(0)
        func now() -> Date { clocks.withLock { $0 += 1 }; return F.moveStamp }
        func id() -> String { identities.withLock { $0 += 1; return "undo-successor-\($0)" } }
    }
    actor Reminders: ReminderScheduling {
        var events: [String] = []
        func schedule(_ task: GSDModel.Task) { events.append("schedule:" + task.id) }
        func cancel(taskID: String) { events.append("cancel:" + taskID) }
        func cancelAll() { events.append("cancelAll") }
        func requestAuthorizationIfNeeded() -> Bool { false }
        func setBadge(_ count: Int) { }
    }
    struct Fixture {
        let app: AppDatabase
        let repo: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let store: TaskStore
        let factories: Factories
        let calls: Calls
        let reminders: Reminders
    }

    private func makeStore(_ app: AppDatabase, factories: Factories,
                           reminders: any ReminderScheduling = NoopReminderScheduler()) throws -> TaskStore {
        let defaults = try #require(UserDefaults(suiteName: "undo-\(UUID().uuidString)"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        return TaskStore(repository: GRDBTaskRepository(app),
                         smartViewRepository: GRDBSmartViewRepository(app),
                         archiveRepository: GRDBArchiveRepository(app),
                         trashRepository: GRDBTrashRepository(app),
                         defaults: defaults, feedbackDefaults: defaults,
                         clock: { factories.now() }, newID: { factories.id() },
                         calendar: calendar, reminders: reminders,
                         syncQueue: GRDBSyncQueueRepository(app))
    }

    private func fixture(_ task: GSDModel.Task = F.task(.value)) async throws -> Fixture {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let queue = GRDBSyncQueueRepository(app)
        for id in ["dependency", "other"] {
            var prerequisite = F.task(.unread, id: id)
            prerequisite.dependencies = []
            try await repo.upsert(prerequisite)
        }
        try await repo.upsert(task)
        let factories = Factories(), calls = Calls(), reminders = Reminders()
        let store = try makeStore(app, factories: factories, reminders: reminders)
        store.onMutation = { calls.mutations += 1 }
        return Fixture(app: app, repo: repo, queue: queue, store: store,
                       factories: factories, calls: calls, reminders: reminders)
    }

    private func row(_ f: Fixture, id: String = "planning-row") async throws -> GSDModel.Task {
        let result = try await f.repo.fetch(id: id)
        return try #require(result)
    }

    private func apply(_ f: Fixture, _ action: UndoableTaskAction) async throws -> TaskMutationReceipt {
        let result = try await f.store.performUndoable(action, taskID: "planning-row")
        return try #require(result)
    }

    private func action(_ edit: Edit, from task: GSDModel.Task, matching: Bool = false) -> UndoableTaskAction {
        switch edit {
        case .quadrant: .quadrant(matching ? task.quadrant : .urgentImportant)
        case .planned: .plannedDate(matching ? task.plannedDate : F.planned.addingTimeInterval(500))
        case .due: .dueDate(matching ? task.dueDate : F.planned.addingTimeInterval(1000))
        case .add: .addDependency(matching ? "dependency" : "other")
        case .remove: .removeDependency(matching ? "absent" : "dependency")
        case .completed: .completed(matching ? task.completed : !task.completed)
        }
    }

    @Test(arguments: Edit.allCases)
    func receiptsAndInversesPreserveCurrentUnrelatedFields(_ edit: Edit) async throws {
        let f = try await fixture()
        var original = try await row(f)
        original.title = "Current title, newer than the canvas"
        try await f.repo.upsert(original)
        let receipt = try await apply(f, action(edit, from: original))
        #expect(receipt.before == original)
        #expect(receipt.after == (try await row(f)))
        #expect(!receipt.changedFields.isEmpty)
        #expect(receipt.before.id == original.id && receipt.after.id == original.id)
        var concurrent = try await row(f)
        concurrent.description = "Concurrent notes العربية"
        concurrent.richContent = #"{"future":99,"text":"é"}"#
        concurrent.timeEntries[0].notes = "Concurrent timer annotation"
        concurrent.tags = ["kept-concurrent"]
        try await f.repo.upsert(concurrent)
        #expect(try await f.store.undo(receipt))
        let restored = try await row(f)
        var expected = concurrent
        switch edit {
        case .quadrant: expected.urgent = original.urgent; expected.important = original.important
        case .planned: expected.plannedDate = original.plannedDate
        case .due: expected.dueDate = original.dueDate
        case .add, .remove: expected.dependencies = original.dependencies
        case .completed: expected.completed = original.completed; expected.completedAt = original.completedAt
        }
        expected.updatedAt = F.moveStamp
        #expect(restored == expected)
        #expect(restored.richContent.map { Data($0.utf8) } == concurrent.richContent.map { Data($0.utf8) })
        let queued = try await f.queue.all()
        #expect(queued.count == 2)
        #expect(queued.last?.payload == restored)
    }

    @Test(arguments: Edit.allCases)
    func noOpDoesNotOfferUndoOrTouchClockIdentityTaskOrQueue(_ edit: Edit) async throws {
        let f = try await fixture()
        let original = try await row(f), before = try await F.snapshot(f.app)
        let result = try await f.store.performUndoable(action(edit, from: original, matching: true), taskID: original.id)
        #expect(result == nil)
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(f.factories.clocks.withLock { $0 } == 0)
        #expect(f.factories.identities.withLock { $0 } == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: Edit.allCases)
    func staleRelevantStateRefusesWithoutOverwritingAnyCurrentData(_ edit: Edit) async throws {
        let f = try await fixture()
        let original = try await row(f)
        let receipt = try await apply(f, action(edit, from: original))
        var changed = try await row(f)
        switch edit {
        case .quadrant: changed.urgent = false
        case .planned: changed.plannedDate = F.planned.addingTimeInterval(2000)
        case .due: changed.dueDate = nil
        case .add, .remove: changed.dependencies.append("third")
        case .completed: changed.completed = false; changed.completedAt = nil
        }
        try await f.repo.upsert(changed)
        let before = try await F.snapshot(f.app), callbacks = f.calls.mutations
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == callbacks)
    }

    @Test(arguments: [false, true])
    func dependencyInverseRevalidatesCurrentGraph(_ missing: Bool) async throws {
        let f = try await fixture()
        let receipt = try await apply(f, .removeDependency("dependency"))
        if missing { try await f.repo.delete(id: "dependency") }
        else {
            var prerequisite = try await row(f, id: "dependency")
            prerequisite.dependencies = ["planning-row"]
            try await f.repo.upsert(prerequisite)
        }
        let before = try await F.snapshot(f.app)
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
    }

    @Test(arguments: [false, true])
    func inverseNeverResurrectsArchivedOrTrashedTarget(_ archived: Bool) async throws {
        let f = try await fixture()
        let receipt = try await apply(f, .quadrant(.urgentImportant))
        if archived { try await GRDBArchiveRepository(f.app).archive(receipt.after, at: F.moveStamp) }
        else { try await GRDBTrashRepository(f.app).trash(receipt.after, at: F.moveStamp) }
        let before = try await F.snapshot(f.app)
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
        #expect(try await f.repo.fetch(id: receipt.after.id) == nil)
    }

    @Test func receiptIsSingleUseAndBoundToItsIssuingStoreAndScope() async throws {
        let f = try await fixture()
        let receipt = try await apply(f, .quadrant(.urgentImportant))
        let anotherStore = try makeStore(f.app, factories: Factories())
        #expect(try await !anotherStore.undo(receipt))
        #expect(try await f.store.undo(receipt))
        try await f.repo.upsert(receipt.after)
        let before = try await F.snapshot(f.app)
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
        let later = try await apply(f, .dueDate(F.planned))
        f.store.invalidateUndoReceipts()
        let beforeInvalidation = try await F.snapshot(f.app)
        #expect(try await !f.store.undo(later))
        #expect(try await F.snapshot(f.app) == beforeInvalidation)
    }

    @Test func sameIdentityImportReplacementInvalidatesEarlierReceipt() async throws {
        let f = try await fixture()
        let receipt = try await apply(f, .quadrant(.urgentImportant))
        let data = try GSDJSON.encoder.encode(TaskExport(tasks: [receipt.after], exportedAt: F.moveStamp))
        _ = try await f.store.importTasks(data, mode: .replace)
        let before = try await F.snapshot(f.app)
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
    }

    @Test func movedToSavedOrRecreatedIdentityRefusesInverse() async throws {
        let f = try await fixture()
        let receipt = try await apply(f, .quadrant(.urgentImportant))
        var changed = receipt.after
        changed.savedAt = F.moveStamp
        try await f.repo.upsert(changed)
        #expect(try await !f.store.undo(receipt))
        changed.savedAt = nil
        changed.createdAt = F.moveStamp
        try await f.repo.upsert(changed)
        let before = try await F.snapshot(f.app)
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
    }

    @Test func recurringCompletionInverseUsesOriginalSuccessorAndAtomicTrashDelete() async throws {
        var task = F.task(.value)
        task.recurrence = .daily
        let f = try await fixture(task)
        let receipt = try await apply(f, .completed(true))
        let successor = try #require(receipt.successor)
        #expect(successor == (try await row(f, id: successor.id)))
        #expect(successor.parentTaskId == task.id)
        #expect(successor.richContent == task.richContent)
        #expect(successor.subtasks.allSatisfy { !$0.completed })
        #expect(successor.timeEntries.isEmpty)
        #expect(receipt.changedFields == [.completion])
        #expect(await f.reminders.events == ["cancel:" + task.id, "schedule:" + successor.id])
        #expect(try await f.store.undo(receipt))
        #expect(try await f.repo.fetch(id: successor.id) == nil)
        let trash = try await GRDBTrashRepository(f.app).fetchAll()
        #expect(trash == [successor])
        #expect(!(try await row(f)).completed)
        let queued = try await f.queue.all()
        let childItems = queued.filter { $0.taskId == successor.id }
        #expect(childItems.count == 1 && childItems.first?.operation == .delete)
        #expect(childItems.first?.payload == nil)
        #expect(queued.filter { $0.taskId == task.id }.count == 2)
        #expect(await f.reminders.events == [
            "cancel:" + task.id, "schedule:" + successor.id,
            "schedule:" + task.id, "cancel:" + successor.id
        ])
    }

    @Test(arguments: ["edit", "dependent", "unicode"])
    func recurringInverseRefusesChangedOrReferencedSuccessor(_ change: String) async throws {
        var task = F.task(.value)
        task.recurrence = .daily
        task.richContent = "{\"text\":\"e\u{301}\"}"
        let f = try await fixture(task)
        let receipt = try await apply(f, .completed(true))
        let successor = try #require(receipt.successor)
        if change == "dependent" {
            var dependent = try await row(f, id: "other")
            dependent.dependencies = [successor.id]
            try await f.repo.upsert(dependent)
        } else {
            var edited = successor
            if change == "unicode" {
                edited.richContent = "{\"text\":\"\u{e9}\"}"
                #expect(edited == successor)
                #expect(Data(edited.richContent!.utf8) != Data(successor.richContent!.utf8))
            } else { edited.title = "User edited successor" }
            try await f.repo.upsert(edited)
        }
        let before = try await F.snapshot(f.app), callbacks = f.calls.mutations
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == callbacks)
    }

    @Test(arguments: ["perform", "inverse", "successorTrash"])
    func taskOutboxAndSuccessorFailuresRollbackWholeMutation(_ phase: String) async throws {
        var task = F.task(.value)
        if phase == "successorTrash" { task.recurrence = .daily }
        let f = try await fixture(task)
        let receipt: TaskMutationReceipt?
        if phase == "perform" { receipt = nil }
        else { receipt = try await apply(f, phase == "successorTrash" ? .completed(true) : .quadrant(.urgentImportant)) }
        try await f.app.writer.write { db in
            let table = phase == "successorTrash" ? "deletedTasks" : "syncQueue"
            try db.execute(sql: "CREATE TRIGGER fail_undo BEFORE INSERT ON \(table) BEGIN SELECT RAISE(ABORT, 'undo atomic rollback'); END")
        }
        let before = try await F.snapshot(f.app), callbacks = f.calls.mutations
        let reminders = await f.reminders.events
        await #expect(throws: DatabaseError.self) {
            if let receipt { _ = try await f.store.undo(receipt) }
            else { _ = try await f.store.performUndoable(.quadrant(.urgentImportant), taskID: task.id) }
        }
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == callbacks)
        #expect(await f.reminders.events == reminders)
    }

    @Test func originalGenerationBindingIsRetainedAndConflictsFailAtomically() async throws {
        let f = try await fixture()
        let original = try await row(f)
        try await f.queue.enqueue(F.item(original, id: "bound-first"))
        let receipt = try await apply(f, .quadrant(.urgentImportant))
        #expect(try await f.store.undo(receipt))
        let bound = try await f.queue.all()
        #expect(bound.allSatisfy { $0.serverDatasetGeneration == "generation-planning" })
        var conflicting = F.item(original, id: "conflicting")
        conflicting.serverDatasetGeneration = "different-generation"
        try await f.queue.enqueue(conflicting)
        let before = try await F.snapshot(f.app)
        await #expect(throws: SyncQueueGenerationError.conflictingGenerations) {
            _ = try await f.store.performUndoable(.dueDate(nil), taskID: original.id)
        }
        #expect(try await F.snapshot(f.app) == before)
    }

    @Test func originalUnreadPlanningIsUndoneAsExplicitTransmittableClear() async throws {
        let f = try await fixture(F.task(.unread))
        let receipt = try await apply(f, .plannedDate(F.planned))
        #expect(!receipt.before.hasReadPlannedDate && receipt.after.hasReadPlannedDate)
        #expect(try await f.store.undo(receipt))
        let restored = try await row(f)
        #expect(restored.plannedDate == nil && restored.hasReadPlannedDate)
        let items = try await f.queue.all()
        #expect(items.last?.payload?.plannedDate == nil)
        #expect(items.last?.payload?.hasReadPlannedDate == true)
    }

    @Test func storageNormalizedNoOpRollsBackStampAndOutbox() async throws {
        let f = try await fixture()
        let before = try await F.snapshot(f.app)
        let receipt = try await f.store.performUndoable(
            .plannedDate(F.planned.addingTimeInterval(0.00005)), taskID: "planning-row")
        #expect(receipt == nil)
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
    }

    @Test func missingTaskAndSuccessorCollisionDoNotCreateAnyRows() async throws {
        let f = try await fixture()
        let missing = try await f.store.performUndoable(.completed(true), taskID: "absent")
        #expect(missing == nil)
        var current = try await row(f)
        current.recurrence = .daily
        try await f.repo.upsert(current)
        let reserved = F.task(.value, id: "undo-successor-1")
        try await GRDBArchiveRepository(f.app).archive(reserved, at: F.moveStamp)
        let before = try await F.snapshot(f.app)
        await #expect(throws: AtomicTaskMutationError.invalidMutation) {
            _ = try await f.store.performUndoable(.completed(true), taskID: current.id)
        }
        #expect(try await F.snapshot(f.app) == before)
    }

    @Test func independentStoreTransactionsRetainBothEditsAndTheirConditionalInverses() async throws {
        let f = try await fixture()
        let other = try makeStore(f.app, factories: Factories())
        let firstStore = f.store
        async let first = firstStore.performUndoable(.quadrant(.urgentImportant), taskID: "planning-row")
        async let second = other.performUndoable(.dueDate(nil), taskID: "planning-row")
        let (firstResult, secondResult) = try await (first, second)
        let a = try #require(firstResult), b = try #require(secondResult)
        let edited = try await row(f)
        #expect(edited.urgent && edited.dueDate == nil)
        #expect(try await f.store.undo(a))
        #expect(try await other.undo(b))
        let restored = try await row(f)
        #expect(!restored.urgent && restored.dueDate == F.task(.value).dueDate)
    }
}

extension TaskMutationUndoTests {
    @Test func undoOfReopeningDoesNotSpawnAnotherRecurrenceInstance() async throws {
        var task = F.task(.value)
        task.recurrence = .daily
        task.completed = true
        task.completedAt = F.stamp
        let f = try await fixture(task)
        var existingChild = F.task(.value, id: "previous-successor")
        existingChild.parentTaskId = task.id
        existingChild.recurrence = .daily
        try await f.repo.upsert(existingChild)
        let receipt = try await apply(f, .completed(false))
        #expect(receipt.successor == nil)
        #expect(try await f.store.undo(receipt))
        let restored = try await row(f)
        #expect(restored.completed && restored.completedAt == F.stamp)
        #expect(try await row(f, id: existingChild.id) == existingChild)
        #expect(try await f.repo.fetchAll().count == 4)
        #expect(f.factories.identities.withLock { $0 } == 0)
        let queued = try await f.queue.all()
        #expect(queued.count == 2 && queued.allSatisfy { $0.taskId == task.id })
    }

    @Test func cancellationBeforeAdmissionMakesNoMutation() async throws {
        let f = try await fixture()
        let before = try await F.snapshot(f.app)
        let store = f.store
        let operation = _Concurrency.Task { @MainActor in
            try await store.performUndoable(.quadrant(.urgentImportant), taskID: "planning-row")
        }
        operation.cancel()
        await #expect(throws: CancellationError.self) { _ = try await operation.value }
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
    }

    @Test func cancellationAfterCommitKeepsReceiptAndCommittedEffects() async throws {
        let f = try await fixture()
        let store = f.store
        var operation: _Concurrency.Task<TaskMutationReceipt?, any Error>?
        store.onMutation = {
            f.calls.mutations += 1
            operation?.cancel()
        }
        let running = _Concurrency.Task { @MainActor in
            try await store.performUndoable(.dueDate(nil), taskID: "planning-row")
        }
        operation = running
        let result = try await running.value
        let receipt = try #require(result)
        #expect(running.isCancelled)
        #expect(try await row(f) == receipt.after)
        #expect(f.calls.mutations == 1)
        #expect(await f.reminders.events == ["schedule:planning-row"])
        #expect(try await f.store.undo(receipt))
    }
}

extension TaskMutationUndoTests {
    @Test(arguments: [false, true])
    func clearDueDateDisablesNotificationAndUndoRestoresIt(_ enabled: Bool) async throws {
        var task = F.task(.value)
        task.notificationEnabled = enabled
        let f = try await fixture(task)
        let receipt = try await apply(f, .dueDate(nil))
        #expect(receipt.after.dueDate == nil)
        #expect(!receipt.after.notificationEnabled)
        #expect(receipt.changedFields.map(\.rawValue).contains("notificationEnabled") == enabled)
        let firstQueue = try await f.queue.all()
        #expect(firstQueue.count == 1 && firstQueue[0].payload == receipt.after)
        var concurrent = try await row(f)
        concurrent.notifyBefore = 75
        concurrent.description = "Keep independent reminder preference"
        try await f.repo.upsert(concurrent)
        #expect(try await f.store.undo(receipt))
        let restored = try await row(f)
        #expect(restored.dueDate == task.dueDate && restored.notificationEnabled == enabled)
        #expect(restored.notifyBefore == 75 && restored.description == concurrent.description)
        #expect(try await f.queue.all().count == 2)
        #expect(await f.reminders.events.count == 2)
    }

    @Test func clearingInconsistentUndatedReminderIsOneMeaningfulChange() async throws {
        var task = F.task(.value)
        task.dueDate = nil
        task.notificationEnabled = true
        let f = try await fixture(task)
        let receipt = try await apply(f, .dueDate(nil))
        #expect(receipt.before.dueDate == nil && receipt.after.dueDate == nil)
        #expect(receipt.changedFields.map(\.rawValue) == ["notificationEnabled"])
        #expect(!receipt.after.notificationEnabled)
        #expect(await f.reminders.events.count == 1)
        let beforeNoOp = try await F.snapshot(f.app)
        #expect(try await f.store.performUndoable(.dueDate(nil), taskID: task.id) == nil)
        #expect(try await F.snapshot(f.app) == beforeNoOp)
        #expect(try await f.store.undo(receipt))
        #expect(try await row(f).notificationEnabled)
        #expect(await f.reminders.events.count == 2)
    }

    @Test func notificationChangeRefusesStaleInverse() async throws {
        var task = F.task(.value)
        task.notificationEnabled = true
        let f = try await fixture(task)
        let receipt = try await apply(f, .dueDate(nil))
        var concurrent = try await row(f)
        concurrent.notificationEnabled = true
        try await f.repo.upsert(concurrent)
        let before = try await F.snapshot(f.app), callbacks = f.calls.mutations
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == callbacks)
    }

    @Test(arguments: Edit.allCases)
    func savedTargetRejectedInsideReceiptTransaction(_ edit: Edit) async throws {
        let f = try await fixture()
        // The UI held an active snapshot before another original repository saved it.
        let prefetched = try await row(f)
        var saved = prefetched
        saved.savedAt = F.moveStamp
        try await GRDBTaskRepository(f.app).upsert(saved)
        let before = try await F.snapshot(f.app)
        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            _ = try await f.store.performUndoable(action(edit, from: prefetched), taskID: prefetched.id)
        }
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(f.factories.clocks.withLock { $0 } == 0)
        #expect(f.factories.identities.withLock { $0 } == 0)
        #expect(await f.reminders.events.isEmpty)
    }
}

extension TaskMutationUndoTests {
    final class AdmissionClock: Sendable {
        let first = Mutex(true)
        let entered = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        func now() -> Date {
            let wait = first.withLock { value in defer { value = false }; return value }
            if wait { entered.continuation.yield(()); release.wait() }
            return F.moveStamp
        }
    }

    @Test func queuedIntentCannotAdoptTheReplacementAccountScope() async throws {
        let f = try await fixture()
        let gate = AdmissionClock()
        let defaults = try #require(UserDefaults(suiteName: "undo-admission-\(UUID().uuidString)"))
        let store = TaskStore(repository: f.repo,
                              smartViewRepository: GRDBSmartViewRepository(f.app),
                              archiveRepository: GRDBArchiveRepository(f.app),
                              trashRepository: GRDBTrashRepository(f.app),
                              defaults: defaults, clock: { gate.now() }, syncQueue: f.queue)
        let before = try await F.snapshot(f.app)
        let active = _Concurrency.Task { @MainActor in
            try await store.performUndoable(.quadrant(.urgentImportant), taskID: "planning-row")
        }
        defer { gate.release.signal() }
        var entered = gate.entered.stream.makeAsyncIterator()
        await entered.next()
        let waiting = AsyncStream<Void>.makeStream()
        let queued = _Concurrency.Task { @MainActor in
            waiting.continuation.yield(())
            return try await store.performUndoable(.dueDate(nil), taskID: "planning-row")
        }
        var started = waiting.stream.makeAsyncIterator()
        await started.next()
        // MainActor execution reached the Store's queued admission before this invalidation.
        store.invalidateUndoReceipts()
        gate.release.signal()
        #expect(try await active.value == nil)
        #expect(try await queued.value == nil)
        #expect(try await F.snapshot(f.app) == before)
    }
}

extension TaskMutationUndoTests {
    @Test(arguments: [false, true], [false, true])
    func urgentIntentPreservesTransactionCurrentImportance(
        _ desired: Bool, _ renderedImportance: Bool
    ) async throws {
        var rendered = F.task(.value)
        rendered.urgent = !desired
        rendered.important = renderedImportance
        let f = try await fixture(rendered)
        // A different original Store changes importance after the action was rendered.
        var current = rendered
        current.important = !renderedImportance
        current.description = "Keep current notes before urgency"
        try await GRDBTaskRepository(f.app).upsert(current)
        let receipt = try await apply(f, .urgent(desired))
        #expect(receipt.before == current)
        #expect(receipt.after.urgent == desired)
        #expect(receipt.after.important == current.important)
        #expect(receipt.changedFields == [.urgent])
        #expect(receipt.successor == nil)
        var concurrent = try await row(f)
        concurrent.important = renderedImportance
        concurrent.description = "Keep current notes before Undo"
        concurrent.richContent = #"{"future":101,"text":"שלום العربية é"}"#
        try await GRDBTaskRepository(f.app).upsert(concurrent)
        #expect(try await f.store.undo(receipt))
        let restored = try await row(f)
        var expected = concurrent
        expected.urgent = rendered.urgent
        expected.updatedAt = F.moveStamp
        #expect(try TaskMutationIdentity.sameTask(restored, expected))
        let queued = try await f.queue.all()
        #expect(queued.count == 2)
        #expect(queued.last?.payload == restored)
        #expect(f.factories.identities.withLock { $0 } == 0)
    }
}

extension TaskMutationUndoTests {
    @Test(arguments: [false, true], [false, true])
    func urgentNoOpDoesNotOfferUndoOrTouchOriginalState(
        _ desired: Bool, _ importance: Bool
    ) async throws {
        var task = F.task(.value)
        task.urgent = desired
        task.important = importance
        let f = try await fixture(task)
        let before = try await F.snapshot(f.app)
        #expect(try await f.store.performUndoable(.urgent(desired), taskID: task.id) == nil)
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(f.factories.clocks.withLock { $0 } == 0)
        #expect(f.factories.identities.withLock { $0 } == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func urgentStaleRelevantStateRefusesInverse(_ desired: Bool) async throws {
        var task = F.task(.value)
        task.urgent = !desired
        let f = try await fixture(task)
        let receipt = try await apply(f, .urgent(desired))
        var current = try await row(f)
        current.urgent = !desired
        current.description = "Independent decision after urgency"
        try await GRDBTaskRepository(f.app).upsert(current)
        let before = try await F.snapshot(f.app), callbacks = f.calls.mutations
        #expect(try await !f.store.undo(receipt))
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == callbacks)
    }

    @Test(arguments: [false, true])
    func urgentSavedTargetIsRejectedInsideOriginalTransaction(_ desired: Bool) async throws {
        var task = F.task(.value)
        task.urgent = !desired
        let f = try await fixture(task)
        var saved = task
        saved.savedAt = F.moveStamp
        try await GRDBTaskRepository(f.app).upsert(saved)
        let before = try await F.snapshot(f.app)
        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            _ = try await f.store.performUndoable(.urgent(desired), taskID: task.id)
        }
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(f.factories.clocks.withLock { $0 } == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test func urgentOutboxFailureRollsBackWithoutAReceiptOrEffects() async throws {
        var task = F.task(.value)
        task.urgent = false
        let f = try await fixture(task)
        try await f.app.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER fail_urgent BEFORE INSERT ON syncQueue BEGIN SELECT RAISE(ABORT, 'urgent rollback'); END")
        }
        let before = try await F.snapshot(f.app)
        await #expect(throws: DatabaseError.self) {
            _ = try await f.store.performUndoable(.urgent(true), taskID: task.id)
        }
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(await f.reminders.events.isEmpty)
    }
}
