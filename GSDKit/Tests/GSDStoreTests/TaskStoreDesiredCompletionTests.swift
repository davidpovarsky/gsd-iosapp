import Foundation
import Testing
import GRDB
import Synchronization
import GSDModel
@testable import GSDStore

/// Delivery control only: the initial snapshot is emitted by the original
/// GRDB observation. Later real snapshots are withheld to represent a UI that
/// has not received an acknowledged concurrent write yet. No row is fabricated.
private final class DesiredCompletionRepository: TaskRepository {
    let base: GRDBTaskRepository
    private let observations = Mutex<[AsyncThrowingStream<[GSDModel.Task], Error>.Continuation]>([])

    init(_ base: GRDBTaskRepository) { self.base = base }
    func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
    func fetchAll() async throws -> [GSDModel.Task] { try await base.fetchAll() }
    func fetch(id: String) async throws -> GSDModel.Task? { try await base.fetch(id: id) }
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
        try await base.mutateTaskAndEnqueue(
            id: id, includingTaskGraph: includingTaskGraph, queue: queue,
            transform: transform, makeQueueItem: makeQueueItem)
    }
    func mutateTaskAndInsertSuccessor(
        id: String, queue: any SyncQueueRepository,
        transform: @Sendable (GSDModel.Task) throws -> (task: GSDModel.Task, successor: GSDModel.Task?),
        makeQueueItem: @Sendable (GSDModel.Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
    ) async throws -> (task: GSDModel.Task, enqueued: Bool, successor: GSDModel.Task?, successorEnqueued: Bool)? {
        try await base.mutateTaskAndInsertSuccessor(
            id: id, queue: queue, transform: transform, makeQueueItem: makeQueueItem)
    }
    func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> {
        let upstream = base.observeAll()
        return AsyncThrowingStream { continuation in
            observations.withLock { $0.append(continuation) }
            let reader = _Concurrency.Task {
                var deliveredFirst = false
                do {
                    for try await snapshot in upstream {
                        guard !_Concurrency.Task.isCancelled else { break }
                        if !deliveredFirst {
                            deliveredFirst = true
                            continuation.yield(snapshot)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
    }
    func finishObservations() {
        let held = observations.withLock { values in
            let held = values
            values.removeAll()
            return held
        }
        for continuation in held { continuation.finish() }
    }
}

@MainActor
private final class DesiredCompletionReminders: ReminderScheduling {
    let effects: CompletionEffects
    init(_ effects: CompletionEffects) { self.effects = effects }
    func schedule(_ task: GSDModel.Task) async {
        effects.scheduled.append(task)
        effects.record("schedule:\(task.id)")
    }
    func cancel(taskID: String) async { effects.record("cancel:\(taskID)") }
    func cancelAll() async { effects.record("cancelAll") }
    func requestAuthorizationIfNeeded() async -> Bool { true }
    func setBadge(_ count: Int) async {}
}

@MainActor
private struct DesiredCompletionFixture {
    let base: CompletionAtomicFixture
    let stores: [TaskStore]
    let observers: [DesiredCompletionRepository]
    let defaults: [(UserDefaults, String)]
    let clock: SavedClockCounter

    static func make(_ mode: SavedWriterMode) throws -> Self {
        let clock = SavedClockCounter()
        let now: @Sendable () -> Date = {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(clock.next() - 1))
        }
        let base = try CompletionAtomicFixture.make(mode, clock: now)
        var observers: [DesiredCompletionRepository] = []
        var defaults: [(UserDefaults, String)] = []
        func store(_ database: AppDatabase) -> TaskStore {
            let repository = DesiredCompletionRepository(GRDBTaskRepository(database))
            observers.append(repository)
            let name = "desired-completion-\(UUID().uuidString)"
            let settings = UserDefaults(suiteName: name)!
            defaults.append((settings, name))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let ids = base.ids
            let result = TaskStore(
                repository: repository,
                smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database),
                trashRepository: GRDBTrashRepository(database),
                defaults: settings, clock: now, newID: { ids.next() }, calendar: calendar,
                reminders: DesiredCompletionReminders(base.effects),
                syncQueue: GRDBSyncQueueRepository(database))
            result.onMutation = { base.effects.mutation() }
            return result
        }
        let first = store(base.databases[0])
        let second = mode == .oneStore ? first : store(base.databases.last!)
        return Self(base: base, stores: [first, second], observers: observers,
                    defaults: defaults, clock: clock)
    }

    func start() async throws {
        for store in stores { store.retryTaskObservation() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !stores.allSatisfy(\.hasLoadedTasks) && ContinuousClock.now < deadline {
            try await _Concurrency.Task.sleep(for: .milliseconds(5))
        }
        let loaded = stores.allSatisfy(\.hasLoadedTasks)
        try #require(loaded, "Original GRDB initial snapshot must arrive")
    }

    func close() {
        for observer in observers { observer.finishObservations() }
        for (settings, name) in defaults { settings.removePersistentDomain(forName: name) }
        base.close()
    }
}


/// Statement/profile observation only. No lock, wait, retry or database policy is changed.
private final class DesiredCompletionTransactionTrace: Sendable {
    private struct Entry: Codable, Sendable {
        let writer: Int
        let kind: String
        let sql: String
        let elapsedNanoseconds: UInt64
        let profileSeconds: Double?
    }
    private let origin = DispatchTime.now().uptimeNanoseconds
    private let entries = Mutex<[Entry]>([])
    func record(_ event: Database.TraceEvent, writer: Int) {
        let sql: String
        let kind: String
        let duration: Double?
        switch event {
        case .statement(let statement):
            sql = statement.sql; kind = "statement"; duration = nil
        case .profile(let statement, let seconds):
            sql = statement.sql; kind = "profile"; duration = seconds
        }
        guard sql.hasPrefix("BEGIN ") || sql.hasPrefix("COMMIT") || sql.hasPrefix("ROLLBACK") else { return }
        let entry = Entry(writer: writer, kind: kind, sql: sql,
                          elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - origin,
                          profileSeconds: duration)
        entries.withLock { $0.append(entry) }
    }
    func report(label: String, mode: SavedWriterMode) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let rows = entries.withLock { $0.sorted { $0.elapsedNanoseconds < $1.elapsedNanoseconds } }
            let data = try encoder.encode(rows)
            print("DESIRED_TX_TRACE \(label) \(mode.rawValue) \(String(decoding: data, as: UTF8.self))")
        } catch {
            print("DESIRED_TRACE_ENCODING_ERROR \(label) \(mode.rawValue) \(error)")
        }
    }
}

@MainActor
private func installDesiredCompletionTrace(
    _ databases: [AppDatabase], label: String, mode: SavedWriterMode
) async throws -> DesiredCompletionTransactionTrace {
    let trace = DesiredCompletionTransactionTrace()
    for (index, database) in databases.enumerated() {
        try await database.writer.writeWithoutTransaction { db in
            let busyTimeout = try Int.fetchOne(db, sql: "PRAGMA busy_timeout")
            print("DESIRED_WRITER_POLICY \(label) \(mode.rawValue) writer=\(index) busyTimeout=\(String(describing: busyTimeout))")
            db.trace(options: [.statement, .profile]) { event in
                trace.record(event, writer: index)
            }
        }
    }
    return trace
}

@MainActor
struct TaskStoreDesiredCompletionTests {
    // BEGIN ORIGINAL-INTERFACE CASES — frozen unchanged through RED and GREEN.
    @Test(arguments: SavedWriterMode.allCases, [false, true])
    func bulkCompletionUsesCurrentStateAfterAnAcknowledgedChange(
        _ mode: SavedWriterMode, initiallyCompleted: Bool
    ) async throws {
        let f = try DesiredCompletionFixture.make(mode)
        defer { f.close() }
        var original = CompletionAtomicFixture.task()
        original.completed = initiallyCompleted
        original.completedAt = initiallyCompleted ? original.createdAt : nil
        try await f.base.repository.upsert(original)
        try await f.start()
        #expect(f.stores.allSatisfy { $0.tasks.first?.completed == initiallyCompleted })

        var edited = try #require(try await f.base.repository.fetch(id: original.id))
        edited.title = "כותרת ששונתה במקביל"
        edited.richContent = "{\"state\":{\"answer\":\"תוכן נוכחי\",\"checked\":false}}"
        edited.subtasks.append(Subtask(id: "later-child", title: "Current sibling"))
        try await f.base.repository.upsert(edited)
        // This is an acknowledged original product mutation, not a fabricated
        // observation value. It deliberately makes the frozen UI snapshot stale.
        try await f.stores[1].toggleComplete(original)
        let current = try #require(try await f.base.repository.fetch(id: original.id))
        try #require(current.completed != initiallyCompleted)
        let before = try await f.base.snapshot()
        let clocksBefore = f.clock.count
        let idsBefore = f.base.ids.count
        let effectsBefore = f.base.effects.events

        let result = try await f.stores[0].bulkComplete(ids: [original.id])
        let parent = try #require(try await f.base.repository.fetch(id: original.id))
        let children = try await f.base.repository.fetchAll().filter { $0.id != original.id }
        let queued = try await f.base.queue.all()
        print("DESIRED bulk current \(mode.rawValue) initial=\(initiallyCompleted) final=\(parent.completed) queue=\(queued.count)")
        #expect(result.completedIDs == [original.id] && result.failures.isEmpty)
        #expect(parent.completed)
        #expect(parent.title == edited.title && parent.subtasks == edited.subtasks)
        #expect(parent.richContent?.utf8.elementsEqual(edited.richContent!.utf8) == true)
        #expect(children.count == 1)
        #expect(children.first?.richContent?.utf8.elementsEqual(edited.richContent!.utf8) == true)
        #expect(children.first?.subtasks.map(\.title) == edited.subtasks.map(\.title))
        #expect(f.stores.allSatisfy { $0.tasks.first?.completed == initiallyCompleted })
        if initiallyCompleted {
            #expect(queued.count == 3)
            #expect(f.clock.count == clocksBefore + 3 && f.base.ids.count == idsBefore + 1)
            #expect(f.base.effects.events == effectsBefore + [
                "mutation", "cancel:\(original.id)", "mutation", "schedule:completion-child-1"
            ])
        } else {
            // Already desired on the current row: no timestamp, queue, identity,
            // reminder or callback may be produced by a stale bulk request.
            #expect(try await f.base.snapshot() == before)
            #expect(f.clock.count == clocksBefore && f.base.ids.count == idsBefore)
            #expect(f.base.effects.events == effectsBefore)
        }
    }

    @Test(arguments: SavedWriterMode.allCases)
    func concurrentBulkCompletionCompletesOnceAndSpawnsOneSuccessor(_ mode: SavedWriterMode) async throws {
        let f = try DesiredCompletionFixture.make(mode)
        defer { f.close() }
        let original = CompletionAtomicFixture.task()
        try await f.base.repository.upsert(original)
        try await f.start()
        let trace = try await installDesiredCompletionTrace(f.base.databases, label: "bulk", mode: mode)
        defer { trace.report(label: "bulk", mode: mode) }
        async let first = f.stores[0].bulkComplete(ids: [original.id])
        async let second = f.stores[1].bulkComplete(ids: [original.id])
        let results = try await [first, second]
        let outcomes = results.map { result in
            ["completedIDs": result.completedIDs.sorted(),
             "failures": result.failures.map { ["taskID": $0.taskID, "message": $0.message] }] as [String: Any]
        }
        let outcomeBytes = try JSONSerialization.data(withJSONObject: outcomes, options: [.sortedKeys])
        print("DESIRED_BULK_OUTCOMES \(mode.rawValue) \(String(decoding: outcomeBytes, as: UTF8.self))")
        let parent = try #require(try await f.base.repository.fetch(id: original.id))
        let children = try await f.base.repository.fetchAll().filter { $0.id != original.id }
        let queued = try await f.base.queue.all()
        print("DESIRED bulk concurrent \(mode.rawValue) final=\(parent.completed) children=\(children.count) queue=\(queued.count)")
        #expect(results.allSatisfy { $0.completedIDs == [original.id] && $0.failures.isEmpty })
        #expect(parent.completed && parent.completedAt != nil)
        #expect(children.count == 1 && children.first?.parentTaskId == original.parentTaskId)
        #expect(queued.filter { $0.taskId == original.id && $0.operation == .update }.count == 1)
        #expect(queued.filter { $0.operation == .create }.count == 1)
        #expect(f.clock.count == 3 && f.base.ids.count == 1)
        #expect(f.base.effects.events == [
            "mutation", "cancel:\(original.id)", "mutation", "schedule:completion-child-1"
        ])
        #expect(parent.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
        #expect(children.first?.richContent?.utf8.elementsEqual(original.richContent!.utf8) == true)
    }

    @Test(arguments: SavedWriterMode.allCases)
    func freshBulkPreservesSavedFailureAlreadyCompleteAndMissingSelection(_ mode: SavedWriterMode) async throws {
        let f = try DesiredCompletionFixture.make(mode)
        defer { f.close() }
        let open = CompletionAtomicFixture.task()
        var saved = open
        saved.id = "saved-selection"
        saved.savedAt = saved.createdAt
        var complete = open
        complete.id = "already-complete-selection"
        complete.completed = true
        complete.completedAt = complete.createdAt
        for task in [open, saved, complete] { try await f.base.repository.upsert(task) }
        let savedBefore = try await f.base.repository.fetch(id: saved.id)
        let completedBefore = try await f.base.repository.fetch(id: complete.id)
        try await f.start()

        let result = try await f.stores[0].bulkComplete(ids: [open.id, saved.id, complete.id, "missing-selection"])
        #expect(result.completedIDs == [open.id, complete.id, "missing-selection"])
        #expect(result.failedIDs == [saved.id] && result.failures.count == 1)
        #expect(try await f.base.repository.fetch(id: saved.id) == savedBefore)
        #expect(try await f.base.repository.fetch(id: complete.id) == completedBefore)
        #expect(try await f.base.repository.fetch(id: open.id)?.completed == true)
        #expect(try await f.base.repository.fetch(id: "missing-selection") == nil)
        #expect(try await f.base.repository.fetchAll().count == 4)
        #expect(try await f.base.queue.all().count == 2)
        #expect(f.clock.count == 4 && f.base.ids.count == 1)
        #expect(f.base.effects.events.filter { $0 == "mutation" }.count == 2)
    }
    // END ORIGINAL-INTERFACE CASES.
    // Candidate-only direct public API contracts.

    enum MatchingState: String, CaseIterable, Sendable { case open, completed, saved }

    @Test(arguments: MatchingState.allCases)
    func matchingDesiredStateHasNoEffectsEvenWithConflictingRetainedGenerations(_ state: MatchingState) async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        var current = CompletionAtomicFixture.task()
        current.completed = state == .completed
        current.completedAt = current.completed ? current.createdAt : nil
        if state == .saved { current.savedAt = current.createdAt }
        try await f.repository.upsert(current)
        try await f.queue.enqueue(SavedAtomicFixture.binding(current, id: "retained-one", generation: "first"))
        try await f.queue.enqueue(SavedAtomicFixture.binding(current, id: "retained-two", generation: "second"))
        let before = try await f.snapshot()
        try await f.stores[0].setCompleted(id: current.id, completed: current.completed)
        try await f.stores[0].setCompleted(id: current.id, completed: current.completed)
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 0 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    @Test(arguments: SavedWriterMode.allCases, [false, true])
    func concurrentDirectRequestsApplyTheDesiredStateOnlyOnce(
        _ mode: SavedWriterMode, desired: Bool
    ) async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(mode, clock: {
            Date(timeIntervalSince1970: 1_700_000_120 + Double(clock.next() - 1))
        })
        defer { f.close() }
        var current = CompletionAtomicFixture.task()
        current.completed = !desired
        current.completedAt = current.completed ? current.createdAt : nil
        try await f.repository.upsert(current)
        let currentID = current.id
        let traceLabel = "direct-\(desired)"
        let trace = try await installDesiredCompletionTrace(f.databases, label: traceLabel, mode: mode)
        defer { trace.report(label: traceLabel, mode: mode) }
        async let first: Void = f.stores[0].setCompleted(id: currentID, completed: desired)
        async let second: Void = f.stores[1].setCompleted(id: currentID, completed: desired)
        do {
            _ = try await (first, second)
        } catch {
            print("DESIRED_DIRECT_ERROR \(mode.rawValue) desired=\(desired) type=\(String(reflecting: type(of: error))) code=\(String(describing: (error as? DatabaseError)?.resultCode)) error=\(error)")
            throw error
        }
        let parent = try #require(try await f.repository.fetch(id: current.id))
        let children = try await f.repository.fetchAll().filter { $0.id != current.id }
        let queued = try await f.queue.all()
        #expect(parent.completed == desired)
        #expect((parent.completedAt != nil) == desired)
        #expect(parent.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
        #expect(parent.subtasks == current.subtasks && parent.dependencies == current.dependencies)
        #expect(queued.filter { $0.taskId == current.id && $0.operation == .update }.count == 1)
        #expect(children.count == (desired ? 1 : 0))
        #expect(queued.filter { $0.operation == .create }.count == (desired ? 1 : 0))
        #expect(clock.count == (desired ? 3 : 2) && f.ids.count == (desired ? 1 : 0))
        #expect(f.effects.events.filter { $0 == "mutation" }.count == (desired ? 2 : 1))
        if desired {
            #expect(f.effects.events == [
                "mutation", "cancel:\(current.id)", "mutation", "schedule:completion-child-1"
            ])
            #expect(children.first?.richContent?.utf8.elementsEqual(current.richContent!.utf8) == true)
            #expect(children.first?.subtasks.map(\.title) == current.subtasks.map(\.title))
        } else {
            #expect(f.effects.events == ["mutation", "schedule:\(current.id)"])
            #expect(f.effects.scheduled == [parent])
        }
    }

    @Test func changedDesiredStateRetainsTheOriginalSavedRefusal() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        var current = CompletionAtomicFixture.task()
        current.savedAt = current.createdAt
        try await f.repository.upsert(current)
        let before = try await f.snapshot()
        await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
            try await f.stores[0].setCompleted(id: current.id, completed: true)
        }
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 1 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    enum MissingLocation: String, CaseIterable, Sendable { case trash, archive }

    @Test(arguments: MissingLocation.allCases)
    func desiredStateNeverRecreatesAnActuallyRemovedLiveRow(_ location: MissingLocation) async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        let current = CompletionAtomicFixture.task()
        try await f.repository.upsert(current)
        switch location {
        case .trash: try await f.stores[0].delete(current)
        case .archive: try await f.stores[0].archive(current)
        }
        try #require(try await f.repository.fetch(id: current.id) == nil)
        let before = try await f.snapshot()
        let archive = GRDBArchiveRepository(f.databases[0])
        let archivedBefore = try await archive.fetchAll()
        let clocksBefore = clock.count
        let effectsBefore = f.effects.events
        for desired in [false, true] {
            try await f.stores[0].setCompleted(id: current.id, completed: desired)
        }
        #expect(try await f.snapshot() == before)
        #expect(try await archive.fetchAll() == archivedBefore)
        #expect(clock.count == clocksBefore && f.ids.count == 0 && f.effects.events == effectsBefore)
    }

    enum FailureSite: String, CaseIterable, Sendable {
        case boundParentQueue, boundSuccessorQueue, successorInsert, transactionRollback
    }

    @Test(arguments: FailureSite.allCases)
    func desiredCompletionRollsBackEveryRowAndOutboxOnAtomicFailure(_ site: FailureSite) async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let current = CompletionAtomicFixture.task()
        try await f.repository.upsert(current)
        if site == .boundParentQueue {
            try await f.queue.enqueue(SavedAtomicFixture.binding(current))
        }
        if site == .boundSuccessorQueue {
            var childBinding = current
            childBinding.id = "completion-child-1"
            try await f.queue.enqueue(SavedAtomicFixture.binding(childBinding, generation: "child-generation"))
        }
        let statement: String
        switch site {
        case .boundParentQueue:
            statement = """
                CREATE TRIGGER desired_failure BEFORE INSERT ON syncQueue
                WHEN NEW.taskId = 'completion-parent'
                BEGIN SELECT RAISE(ABORT, 'bound parent queue failure'); END
                """
        case .boundSuccessorQueue:
            statement = """
                CREATE TRIGGER desired_failure BEFORE INSERT ON syncQueue
                WHEN NEW.taskId = 'completion-child-1'
                BEGIN SELECT RAISE(ABORT, 'bound successor queue failure'); END
                """
        case .successorInsert:
            statement = """
                CREATE TRIGGER desired_failure BEFORE INSERT ON tasks
                WHEN NEW.id = 'completion-child-1'
                BEGIN SELECT RAISE(ABORT, 'successor row failure'); END
                """
        case .transactionRollback:
            // Distinct from an ordinary unbound ABORT: the original GRDB
            // aborted-transaction guard must reject later statements.
            statement = """
                CREATE TRIGGER desired_failure BEFORE INSERT ON syncQueue
                WHEN NEW.taskId = 'completion-child-1'
                BEGIN SELECT RAISE(ROLLBACK, 'whole transaction aborted'); END
                """
        }
        try await f.databases[0].writer.write { db in try db.execute(sql: statement) }
        let before = try await f.snapshot()
        var databaseFailure = false
        do { try await f.stores[0].setCompleted(id: current.id, completed: true) }
        catch is DatabaseError { databaseFailure = true }
        #expect(databaseFailure)
        #expect(try await f.snapshot() == before)
        #expect(f.effects.events.isEmpty && f.effects.scheduled.isEmpty)
        #expect(f.ids.count == 1)
    }

    @Test func explicitNoopQueueKeepsOriginalSuccessEffectsAndMatchingCallsStaySilent() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(queueKind: .noop, clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        var current = CompletionAtomicFixture.task()
        current.recurrence = .none
        try await f.repository.upsert(current)
        try await f.stores[0].setCompleted(id: current.id, completed: true)
        let before = try await f.snapshot()
        #expect(f.effects.events == ["mutation", "cancel:\(current.id)"])
        #expect(clock.count == 2 && f.ids.count == 1)
        #expect(try await f.queue.all().isEmpty)
        try await f.stores[0].setCompleted(id: current.id, completed: true)
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 2 && f.ids.count == 1)
        #expect(f.effects.events == ["mutation", "cancel:\(current.id)"])
    }

    @Test func unsupportedQueueStillFailsBeforeEvenAMatchingTransform() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(queueKind: .wrapped, clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        let current = CompletionAtomicFixture.task()
        try await f.repository.upsert(current)
        let before = try await f.snapshot()
        await #expect(throws: AtomicTaskMutationError.unsupportedQueue) {
            try await f.stores[0].setCompleted(id: current.id, completed: false)
        }
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 0 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    @Test func cancellationBeforeAdmissionIsNotConvertedIntoSuccessfulNoop() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        let current = CompletionAtomicFixture.task()
        try await f.repository.upsert(current)
        let before = try await f.snapshot()
        let operation = _Concurrency.Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try await f.stores[0].setCompleted(id: current.id, completed: false)
        }
        await #expect(throws: CancellationError.self) { try await operation.value }
        #expect(try await f.snapshot() == before)
        #expect(clock.count == 0 && f.ids.count == 0 && f.effects.events.isEmpty)
    }

    @Test func cancellationAfterCommitDoesNotSuppressDesiredStateEffects() async throws {
        let f = try CompletionAtomicFixture.make()
        defer { f.close() }
        let current = CompletionAtomicFixture.task()
        try await f.repository.upsert(current)
        f.effects.onMutation = { withUnsafeCurrentTask { $0?.cancel() } }
        let operation = _Concurrency.Task { @MainActor in
            try await f.stores[0].setCompleted(id: current.id, completed: true)
        }
        try await operation.value
        #expect(try await f.repository.fetch(id: current.id)?.completed == true)
        #expect(try await f.repository.fetchAll().count == 2)
        #expect(try await f.queue.all().count == 2)
        #expect(f.effects.events == [
            "mutation", "cancel:\(current.id)", "mutation", "schedule:completion-child-1"
        ])
    }

    @Test func aMatchingNoopReleasesTheStoreQueueForTheNextChangedRequest() async throws {
        let clock = SavedClockCounter()
        let f = try CompletionAtomicFixture.make(clock: {
            _ = clock.next()
            return Date(timeIntervalSince1970: 1_700_000_120)
        })
        defer { f.close() }
        let current = CompletionAtomicFixture.task()
        try await f.repository.upsert(current)
        try await f.stores[0].setCompleted(id: current.id, completed: false)
        #expect(clock.count == 0 && f.ids.count == 0 && f.effects.events.isEmpty)
        try await f.stores[0].setCompleted(id: current.id, completed: true)
        #expect(try await f.repository.fetch(id: current.id)?.completed == true)
        #expect(try await f.queue.all().count == 2)
        #expect(clock.count == 3 && f.ids.count == 1)
    }

}
