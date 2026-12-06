import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreBulkAtomicTests {
    typealias F = PlannedDatePreservationFixture
    typealias Core = TaskStoreFocusAtomicTests
    enum Action: String, CaseIterable, Sendable { case addTags, removeTags, due, clearDue }
    static let due = F.planned.addingTimeInterval(250)

    func ready(_ task: GSDModel.Task = F.task(.value),
               interference: Core.Interference? = nil) async throws -> Core.Fixture {
        let f = try await Core().fixture(task, interference: interference)
        f.store.start()
        try await waitForRows(["planning-row"], in: f.store)
        return f
    }

    func waitForRows(_ ids: Set<String>, in store: TaskStore) async throws {
        for _ in 0..<200 {
            if store.hasLoadedTasks && ids.isSubset(of: Set(store.tasks.map(\.id))) { return }
            try await _Concurrency.Task.sleep(for: .milliseconds(5))
        }
        #expect(Bool(false), "Original observer did not deliver the seeded rows")
        throw F.GateFailure.timeout
    }

    func apply(_ action: Action, to store: TaskStore,
               ids: Set<String> = ["planning-row"]) async throws -> BulkActionResult {
        switch action {
        case .addTags: try await store.bulkAddTags(ids: ids, tags: ["BATCH", "batch"])
        case .removeTags: try await store.bulkRemoveTags(ids: ids, tags: ["PEER"])
        case .due: try await store.bulkSetDue(ids: ids, to: Self.due)
        case .clearDue: try await store.bulkSetDue(ids: ids, to: nil)
        }
    }

    func expected(_ action: Action, after current: GSDModel.Task) -> GSDModel.Task {
        var next = current
        switch action {
        case .addTags: next.tags.append("batch")
        case .removeTags: next.tags.removeAll { $0 == "peer" }
        case .due: next.dueDate = Self.due
        case .clearDue: next.dueDate = nil
        }
        next.updatedAt = F.moveStamp
        return next
    }

    @Test(arguments: Action.allCases, F.Presence.allCases)
    func batchFieldIntentPreservesTheCompetingWritersOriginalRow(
        _ action: Action, _ presence: F.Presence
    ) async throws {
        let f = try await ready(F.task(presence), interference: .edit)
        let result = try await apply(action, to: f.store)
        let peer = try #require(f.peer)
        let current = try #require(await peer.committed)
        let actual = try #require(try await f.repo.fetch(id: "planning-row"))
        #expect(try TaskMutationIdentity.sameTask(actual, expected(action, after: current)))
        let queued = try await f.queue.all()
        #expect(queued.count == 1)
        #expect(try TaskMutationIdentity.sameTask(try #require(queued.first?.payload), actual))
        #expect(result.completedIDs == ["planning-row"] && result.failures.isEmpty)
        #expect(f.calls.mutations == 1)
        #expect(await f.reminders.events.count == 1)
    }

    @Test(arguments: Action.allCases, [Core.Interference.archive, .trash, .delete])
    func batchNeverResurrectsATargetRemovedByAnotherWriter(
        _ action: Action, _ move: Core.Interference
    ) async throws {
        let f = try await ready(interference: move)
        let result = try await apply(action, to: f.store)
        let peer = try #require(f.peer), after = try #require(await peer.after)
        #expect(try await F.snapshot(f.app) == after)
        #expect(try await f.repo.fetch(id: "planning-row") == nil)
        #expect(result.completedIDs == ["planning-row"] && result.failures.isEmpty)
        #expect(f.calls.mutations == 0)
        #expect(f.clock.calls.withLock { $0 } == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: Action.allCases)
    func batchUsesTheCurrentSavedCompletionRefusal(_ action: Action) async throws {
        let f = try await ready(interference: .savedCompleted)
        let result = try await apply(action, to: f.store)
        let peer = try #require(f.peer), after = try #require(await peer.after)
        #expect(try await F.snapshot(f.app) == after)
        #expect(result.failedIDs == ["planning-row"] && result.completedIDs.isEmpty)
        #expect(f.calls.mutations == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: Action.allCases, [false, true])
    func batchRetainsOriginalBoundAndUnboundQueueFailurePolicy(
        _ action: Action, _ bound: Bool
    ) async throws {
        var task = F.task(.value); task.tags = ["peer", "é"]
        let f = try await ready(task)
        if bound { try await f.queue.enqueue(F.item(task)) }
        let initial = try #require(try await f.repo.fetch(id: task.id))
        try await f.app.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_bulk_queue BEFORE INSERT ON syncQueue BEGIN SELECT RAISE(ABORT, 'bulk queue'); END")
        }
        let before = try await F.snapshot(f.app)
        let result = try await apply(action, to: f.store)
        if bound {
            #expect(result.failedIDs == [task.id] && result.completedIDs.isEmpty)
            #expect(try await F.snapshot(f.app) == before)
            #expect(await f.reminders.events.isEmpty)
        } else {
            #expect(result.completedIDs == [task.id] && result.failures.isEmpty)
            let actual = try #require(try await f.repo.fetch(id: task.id))
            #expect(try TaskMutationIdentity.sameTask(actual, expected(action, after: initial)))
            #expect(try await f.queue.all().isEmpty)
            #expect(await f.reminders.events.count == 1)
        }
        #expect(f.calls.mutations == 0)
    }

    @Test(arguments: Action.allCases)
    func failedBatchRowWriteLeavesNoOrphanIntentOrPrecommitEffects(_ action: Action) async throws {
        let f = try await ready()
        try await f.app.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_bulk_row BEFORE UPDATE ON tasks BEGIN SELECT RAISE(ABORT, 'bulk row'); END")
            try db.execute(sql: "CREATE TRIGGER refuse_bulk_cleanup BEFORE DELETE ON syncQueue BEGIN SELECT RAISE(ABORT, 'bulk cleanup'); END")
        }
        let before = try await F.snapshot(f.app)
        let result = try await apply(action, to: f.store)
        #expect(result.failedIDs == ["planning-row"] && result.completedIDs.isEmpty)
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: Action.allCases)
    func batchMutationCallbackObservesItsCommittedFieldChange(_ action: Action) async throws {
        var task = F.task(.value); task.tags = ["peer", "é"]
        let f = try await ready(task)
        let initial = try #require(try await f.repo.fetch(id: task.id))
        let committed = expected(action, after: initial)
        var observedCommit = false
        f.store.onMutation = {
            f.calls.mutations += 1
            if let current = try? f.app.writer.read({ db in
                try TaskRecord.fetchOne(db, key: "planning-row")?.toDomain()
            }) {
                observedCommit = (try? TaskMutationIdentity.sameTask(current, committed)) == true
            }
        }
        let result = try await apply(action, to: f.store)
        #expect(result.completedIDs == [task.id] && result.failures.isEmpty)
        #expect(observedCommit && f.calls.mutations == 1)
    }

    @Test(arguments: Action.allCases)
    func batchKeepsItsOriginalPerTaskFailureAndContinues(_ action: Action) async throws {
        var task = F.task(.value); task.tags = ["peer", "é"]
        let f = try await ready(task)
        var other = F.task(.clear, id: "ok"); other.tags = ["peer", "é"]
        try await f.repo.upsert(other)
        try await waitForRows(["planning-row", "ok"], in: f.store)
        try await f.queue.enqueue(F.item(task))
        let first = try #require(try await f.repo.fetch(id: task.id))
        let second = try #require(try await f.repo.fetch(id: other.id))
        try await f.app.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_one_bulk_queue BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'planning-row' BEGIN SELECT RAISE(ABORT, 'bound bulk queue'); END")
        }
        let result = try await apply(action, to: f.store, ids: ["planning-row", "ok"])
        #expect(result.failedIDs == ["planning-row"] && result.completedIDs == ["ok"])
        #expect(try TaskMutationIdentity.sameTask(try #require(try await f.repo.fetch(id: task.id)), first))
        #expect(try TaskMutationIdentity.sameTask(
            try #require(try await f.repo.fetch(id: other.id)), expected(action, after: second)))
        let queued = try await f.queue.all()
        #expect(queued.filter { $0.taskId == task.id }.count == 1)
        #expect(queued.filter { $0.taskId == task.id }.first?.serverDatasetGeneration == "generation-planning")
        #expect(queued.filter { $0.taskId == other.id }.count == 1)
        #expect(f.calls.mutations == 1)
        #expect(await f.reminders.events.count == 1)
    }

    @Test(arguments: Action.allCases)
    func cancellationFromTheCommittedBatchCallbackDoesNotReportFailure(_ action: Action) async throws {
        var task = F.task(.value); task.tags = ["peer", "é"]
        let f = try await ready(task), store = f.store
        let initial = try #require(try await f.repo.fetch(id: task.id))
        var operation: _Concurrency.Task<BulkActionResult, any Error>?
        store.onMutation = { f.calls.mutations += 1; operation?.cancel() }
        let running = _Concurrency.Task { @MainActor in
            try await apply(action, to: store)
        }
        operation = running
        let result = try await running.value
        #expect(running.isCancelled)
        #expect(result.completedIDs == [task.id] && result.failures.isEmpty)
        #expect(try TaskMutationIdentity.sameTask(
            try #require(try await f.repo.fetch(id: task.id)), expected(action, after: initial)))
        #expect(try await f.queue.all().count == 1)
        #expect(f.calls.mutations == 1)
        #expect(await f.reminders.events.count == 1)
    }

    @Test func batchRetainsOriginalDefaultReminderAndCanonicalTags() async throws {
        var task = F.task(.value)
        task.tags = ["WORK", "work", "Keep"]; task.notifyBefore = nil
        let f = try await ready(task)
        var settings = f.store.notificationSettings
        settings.defaultReminder = 120; f.store.notificationSettings = settings
        #expect(f.store.notificationSettings.defaultReminder == 120)
        let result = try await apply(.addTags, to: f.store)
        let current = try #require(try await f.repo.fetch(id: task.id))
        #expect(result.completedIDs == [task.id] && result.failures.isEmpty)
        #expect(current.tags == ["work", "keep", "batch"])
        #expect(current.notifyBefore == 120)
        #expect(try await f.queue.all().first?.payload == current)
    }
}
