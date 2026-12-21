import Foundation
import GRDB
import Synchronization
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreFocusAtomicTests {
    typealias F = PlannedDatePreservationFixture
    enum Interference: String, Sendable { case edit, archive, trash, delete, savedCompleted }
    final class Clock: Sendable {
        let calls = Mutex(0)
        func now() -> Date { calls.withLock { $0 += 1 }; return F.moveStamp }
    }
    final class Calls { var mutations = 0 }
    actor Reminders: ReminderScheduling {
        var events: [String] = []
        func schedule(_ task: GSDModel.Task) { events.append("schedule:" + task.id) }
        func cancel(taskID: String) { events.append("cancel:" + taskID) }
        func cancelAll() { events.append("cancelAll") }
        func requestAuthorizationIfNeeded() -> Bool { false }
        func setBadge(_ count: Int) { }
    }

    /// A real competing original writer lands once after a legacy read or just
    /// before the complete atomic call. No task/queue rows are synthesized here.
    actor Peer {
        let app: AppDatabase
        let kind: Interference
        var applied = false
        var committed: GSDModel.Task?
        var after: [String: [Data]]?
        init(_ app: AppDatabase, _ kind: Interference) { self.app = app; self.kind = kind }
        func applyOnce() async throws {
            guard !applied else { return }
            applied = true
            let repo = GRDBTaskRepository(app)
            guard var task = try await repo.fetch(id: "planning-row") else { return }
            switch kind {
            case .edit:
                task.title = "Peer title العربية"
                task.description = "Peer notes\npreserved"
                task.richContent = #"{"future":203,"text":"שלום é 👩🏽‍💻"}"#
                task.tags = ["peer", "é"]
                task.subtasks.append(Subtask(id: "peer-child", title: "Peer child", completed: false))
                task.dependencies = ["different-prerequisite"]
                task.dueDate = F.planned.addingTimeInterval(80)
                task.plannedDate = F.planned.addingTimeInterval(120)
                task.urgent = true
                task.important = false
                task.completed = true
                task.completedAt = F.stamp.addingTimeInterval(5)
                task.notifyBefore = 145
                task.timeSpent = 18
                task.timeEntries[0].notes = "Peer timer note"
                task.updatedAt = F.stamp.addingTimeInterval(5)
                try await repo.upsert(task)
            case .archive:
                try await GRDBArchiveRepository(app).archive(task, at: F.moveStamp)
            case .trash:
                try await GRDBTrashRepository(app).trash(task, at: F.moveStamp)
            case .delete:
                try await repo.delete(id: task.id)
            case .savedCompleted:
                task.savedAt = F.moveStamp
                task.completed = true
                task.completedAt = F.moveStamp
                try await repo.upsert(task)
            }
            committed = try await repo.fetch(id: "planning-row")
            after = try await F.snapshot(app)
        }
    }

    final class InterleavingRepository: TaskRepository {
        let base: GRDBTaskRepository
        let peer: Peer
        init(_ base: GRDBTaskRepository, peer: Peer) { self.base = base; self.peer = peer }
        func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
        func fetchAll() async throws -> [GSDModel.Task] { try await base.fetchAll() }
        func fetch(id: String) async throws -> GSDModel.Task? {
            let snapshot = try await base.fetch(id: id)
            try await peer.applyOnce()
            return snapshot
        }
        func replaceIfUnchanged(_ replacement: GSDModel.Task, expected: GSDModel.Task) async throws -> Bool {
            try await base.replaceIfUnchanged(replacement, expected: expected)
        }
        func setNotifyBeforeIfNull(id: String, value: Int) async throws {
            try await base.setNotifyBeforeIfNull(id: id, value: value)
        }
        func restampIfUnchanged(id: String, from: Date, to: Date) async throws -> Bool {
            try await base.restampIfUnchanged(id: id, from: from, to: to)
        }
        func delete(id: String) async throws { try await base.delete(id: id) }
        func replaceAll(_ tasks: [GSDModel.Task]) async throws { try await base.replaceAll(tasks) }
        func replaceAll(_ tasks: [GSDModel.Task], queueing items: [SyncQueueItem], sparing spared: Set<String>,
                        deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem) async throws {
            try await base.replaceAll(tasks, queueing: items, sparing: spared, deletingLeftOut: makeDelete)
        }
        func mutateTaskAndEnqueue(
            id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
            transform: @Sendable (GSDModel.Task, [GSDModel.Task]) throws -> GSDModel.Task?,
            makeQueueItem: @Sendable (GSDModel.Task, [SyncQueueItem]) throws -> SyncQueueItem
        ) async throws -> (task: GSDModel.Task, enqueued: Bool)? {
            try await peer.applyOnce()
            return try await base.mutateTaskAndEnqueue(
                id: id, includingTaskGraph: includingTaskGraph, queue: queue,
                transform: transform, makeQueueItem: makeQueueItem)
        }
        func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
    }

    struct Fixture {
        let app: AppDatabase
        let repo: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let store: TaskStore
        let clock: Clock
        let calls: Calls
        let reminders: Reminders
        let peer: Peer?
    }

    func fixture(_ task: GSDModel.Task = F.task(.value), interference: Interference? = nil) async throws -> Fixture {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        try await repo.upsert(task)
        let queue = GRDBSyncQueueRepository(app), clock = Clock(), calls = Calls(), reminders = Reminders()
        let peer = interference.map { Peer(app, $0) }
        let boundary: any TaskRepository
        if let peer { boundary = InterleavingRepository(repo, peer: peer) } else { boundary = repo }
        let defaults = try #require(UserDefaults(suiteName: "focus-atomic-\(UUID().uuidString)"))
        let store = TaskStore(repository: boundary, smartViewRepository: GRDBSmartViewRepository(app),
                              archiveRepository: GRDBArchiveRepository(app), trashRepository: GRDBTrashRepository(app),
                              defaults: defaults, clock: { clock.now() }, reminders: reminders, syncQueue: queue)
        store.onMutation = { calls.mutations += 1 }
        return Fixture(app: app, repo: repo, queue: queue, store: store,
                       clock: clock, calls: calls, reminders: reminders, peer: peer)
    }

    @Test(arguments: F.Presence.allCases, [false, true])
    func focusIntentPreservesEveryFieldChangedByTheCompetingWriter(
        _ presence: F.Presence, _ clearing: Bool
    ) async throws {
        var task = F.task(presence)
        if clearing { task.focusDate = "2027-01-13"; task.focusRank = 1 }
        let f = try await fixture(task, interference: .edit)
        let day: String? = clearing ? nil : "2027-01-15"
        let rank: Int? = clearing ? nil : 2
        try await f.store.setFocus(id: task.id, date: day, rank: rank)
        let peer = try #require(f.peer)
        var expected = try #require(await peer.committed)
        expected.focusDate = day
        expected.focusRank = rank
        expected.updatedAt = F.moveStamp
        let actual = try #require(try await f.repo.fetch(id: task.id))
        #expect(try TaskMutationIdentity.sameTask(actual, expected))
        let queued = try await f.queue.all()
        #expect(queued.count == 1)
        #expect(try TaskMutationIdentity.sameTask(try #require(queued.first?.payload), actual))
        #expect(f.calls.mutations == 1)
    }

    @Test(arguments: [Interference.archive, .trash, .delete], [false, true])
    func focusNeverRecreatesATargetRemovedDuringTheAction(_ move: Interference, _ clearing: Bool) async throws {
        var task = F.task(.value)
        if clearing { task.focusDate = "2027-01-13"; task.focusRank = 1 }
        let f = try await fixture(task, interference: move)
        try await f.store.setFocus(id: task.id, date: clearing ? nil : "2027-01-15", rank: clearing ? nil : 2)
        let peer = try #require(f.peer), expected = try #require(await peer.after)
        #expect(try await F.snapshot(f.app) == expected)
        #expect(try await f.repo.fetch(id: task.id) == nil)
        #expect(f.calls.mutations == 0)
        #expect(f.clock.calls.withLock { $0 } == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test func focusUsesTheTransactionCurrentSavedCompletionGuard() async throws {
        let f = try await fixture(interference: .savedCompleted)
        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            try await f.store.setFocus(id: "planning-row", date: "2027-01-15", rank: 1)
        }
        let peer = try #require(f.peer), expected = try #require(await peer.after)
        #expect(try await F.snapshot(f.app) == expected)
        #expect(f.calls.mutations == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test func focusMutationNotificationObservesTheCommittedOriginalRow() async throws {
        let f = try await fixture()
        var committedAtCallback = false
        f.store.onMutation = {
            f.calls.mutations += 1
            let current = try? f.app.writer.read { db in try TaskRecord.fetchOne(db, key: "planning-row")?.toDomain() }
            committedAtCallback = current?.focusDate == "2027-01-15" && current?.focusRank == 2
        }
        try await f.store.setFocus(id: "planning-row", date: "2027-01-15", rank: 2)
        #expect(committedAtCallback)
        #expect(f.calls.mutations == 1)
    }

    @Test(arguments: [false, true])
    func focusRetainsOriginalBoundAndUnboundQueueFailurePolicy(_ bound: Bool) async throws {
        let f = try await fixture()
        if bound { try await f.queue.enqueue(F.item(F.task(.value))) }
        try await f.app.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_focus_queue BEFORE INSERT ON syncQueue BEGIN SELECT RAISE(ABORT, 'focus queue'); END")
        }
        let before = try await F.snapshot(f.app)
        if bound {
            await #expect(throws: DatabaseError.self) {
                try await f.store.setFocus(id: "planning-row", date: "2027-01-15", rank: 2)
            }
            #expect(try await F.snapshot(f.app) == before)
            #expect(await f.reminders.events.isEmpty)
        } else {
            try await f.store.setFocus(id: "planning-row", date: "2027-01-15", rank: 2)
            #expect(try await f.repo.fetch(id: "planning-row")?.focusRank == 2)
            #expect(try await f.queue.all().isEmpty)
            #expect(await f.reminders.events.count == 1)
        }
        #expect(f.calls.mutations == 0)
    }

    @Test(arguments: [false, true])
    func failedFocusRowWriteCannotLeaveAQueueIntentOrPrecommitEffect(_ bound: Bool) async throws {
        let f = try await fixture()
        if bound { try await f.queue.enqueue(F.item(F.task(.value))) }
        try await f.app.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_focus_row BEFORE UPDATE ON tasks BEGIN SELECT RAISE(ABORT, 'focus row'); END")
            try db.execute(sql: "CREATE TRIGGER refuse_focus_cleanup BEFORE DELETE ON syncQueue BEGIN SELECT RAISE(ABORT, 'focus cleanup'); END")
        }
        let before = try await F.snapshot(f.app)
        await #expect(throws: DatabaseError.self) {
            try await f.store.setFocus(id: "planning-row", date: "2027-01-15", rank: 2)
        }
        #expect(try await F.snapshot(f.app) == before)
        #expect(f.calls.mutations == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test func cancellationAfterFocusCommitKeepsTheCommittedPickAndEffects() async throws {
        let f = try await fixture(), store = f.store
        var operation: _Concurrency.Task<Void, any Error>?
        store.onMutation = { f.calls.mutations += 1; operation?.cancel() }
        let running = _Concurrency.Task { @MainActor in
            try await store.setFocus(id: "planning-row", date: "2027-01-15", rank: 2)
        }
        operation = running
        try await running.value
        #expect(running.isCancelled)
        #expect(try await f.repo.fetch(id: "planning-row")?.focusRank == 2)
        #expect(try await f.queue.all().count == 1)
        #expect(f.calls.mutations == 1)
        #expect(await f.reminders.events.count == 1)
    }

    @Test func focusRetainsOriginalDefaultReminderAndTagNormalization() async throws {
        var task = F.task(.value)
        task.notifyBefore = nil
        task.tags = ["WORK", "work", "Keep"]
        let f = try await fixture(task)
        var settings = f.store.notificationSettings
        settings.defaultReminder = 120
        f.store.notificationSettings = settings
        #expect(f.store.notificationSettings.defaultReminder == 120)
        try await f.store.setFocus(id: task.id, date: "2027-01-15", rank: 3)
        let current = try #require(try await f.repo.fetch(id: task.id))
        #expect(current.tags == ["work", "keep"])
        #expect(current.notifyBefore == 120)
        #expect(current.focusDate == "2027-01-15" && current.focusRank == 3)
        #expect(try await f.queue.all().first?.payload == current)
    }
}
