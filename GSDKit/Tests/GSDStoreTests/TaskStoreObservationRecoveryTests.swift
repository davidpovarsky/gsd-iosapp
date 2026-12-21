import Foundation
import Observation
import Testing
import GSDModel
@testable import GSDStore

/// Exercises the shipped Store observation loop through controllable repository
/// streams. The other repositories and queue use the original in-memory GRDB store.
@MainActor
struct TaskStoreObservationRecoveryTests {
    private typealias ModelTask = GSDModel.Task

    private enum StreamStep: Sendable {
        case failure
        case end
        case snapshotThenFailure([ModelTask])
        case snapshotThenEnd([ModelTask])
        case open([ModelTask]?)
    }

    private final class ScriptedRepository: TaskRepository, @unchecked Sendable {
        private struct State {
            var attempts = 0
            var terminations = 0
            var active: [Int: AsyncThrowingStream<[ModelTask], Error>.Continuation] = [:]
            var events: [String] = []
        }
        private let lock = NSLock()
        private var state = State()
        private let steps: [StreamStep]
        private let base: GRDBTaskRepository
        struct StreamFailure: Error {}

        init(_ base: GRDBTaskRepository, steps: [StreamStep]) {
            self.base = base
            self.steps = steps
        }

        var attempts: Int { lock.withLock { state.attempts } }
        var terminations: Int { lock.withLock { state.terminations } }
        var activeCount: Int { lock.withLock { state.active.count } }
        var events: [String] { lock.withLock { state.events } }

        func observeAll() -> AsyncThrowingStream<[ModelTask], Error> {
            let (attempt, step): (Int, StreamStep) = lock.withLock {
                state.attempts += 1
                let attempt = state.attempts
                state.events.append("subscribe:\(attempt)")
                return (attempt, attempt <= steps.count ? steps[attempt - 1] : .open(nil))
            }
            return AsyncThrowingStream { continuation in
                lock.withLock { state.active[attempt] = continuation }
                continuation.onTermination = { [weak self] reason in
                    guard let self else { return }
                    self.lock.withLock {
                        self.state.active.removeValue(forKey: attempt)
                        self.state.terminations += 1
                        switch reason {
                        case .cancelled: self.state.events.append("cancel:\(attempt)")
                        case .finished: self.state.events.append("finish:\(attempt)")
                        @unknown default: self.state.events.append("termination:\(attempt)")
                        }
                    }
                }
                switch step {
                case .failure:
                    continuation.finish(throwing: StreamFailure())
                case .end:
                    continuation.finish()
                case .snapshotThenFailure(let tasks):
                    continuation.yield(tasks)
                    continuation.finish(throwing: StreamFailure())
                case .snapshotThenEnd(let tasks):
                    continuation.yield(tasks)
                    continuation.finish()
                case .open(let tasks):
                    if let tasks { continuation.yield(tasks) }
                }
            }
        }

        func close() {
            let continuations = lock.withLock { Array(state.active.values) }
            for continuation in continuations { continuation.finish() }
        }

        func upsert(_ task: ModelTask) async throws { try await base.upsert(task) }
        func fetchAll() async throws -> [ModelTask] { try await base.fetchAll() }
        func fetch(id: String) async throws -> ModelTask? { try await base.fetch(id: id) }
        func setNotifyBeforeIfNull(id: String, value: Int) async throws {
            try await base.setNotifyBeforeIfNull(id: id, value: value)
        }
        func replaceIfUnchanged(_ replacement: ModelTask, expected: ModelTask) async throws -> Bool {
            try await base.replaceIfUnchanged(replacement, expected: expected)
        }
        func restampIfUnchanged(id: String, from: Date, to: Date) async throws -> Bool {
            try await base.restampIfUnchanged(id: id, from: from, to: to)
        }
        func delete(id: String) async throws { try await base.delete(id: id) }
        func replaceAll(_ tasks: [ModelTask]) async throws { try await base.replaceAll(tasks) }
        func replaceAll(
            _ tasks: [ModelTask], queueing items: [SyncQueueItem], sparing spared: Set<String>,
            deletingLeftOut makeDelete: @Sendable (String) -> SyncQueueItem
        ) async throws {
            try await base.replaceAll(tasks, queueing: items, sparing: spared, deletingLeftOut: makeDelete)
        }
    }


    private final class AncillaryCalls: @unchecked Sendable {
        private let lock = NSLock()
        private var counts = (smartViews: 0, archives: 0)
        var smartViews: Int { lock.withLock { counts.smartViews } }
        var archives: Int { lock.withLock { counts.archives } }
        func smartViewSubscription() { lock.withLock { counts.smartViews += 1 } }
        func archiveSubscription() { lock.withLock { counts.archives += 1 } }
    }

    private final class CountingSmartViews: SmartViewRepository {
        private let base: GRDBSmartViewRepository
        private let calls: AncillaryCalls
        init(_ base: GRDBSmartViewRepository, calls: AncillaryCalls) {
            self.base = base; self.calls = calls
        }
        func upsert(_ view: SmartView, createdAt: Date, updatedAt: Date) async throws {
            try await base.upsert(view, createdAt: createdAt, updatedAt: updatedAt)
        }
        func fetchAll() async throws -> [SmartView] { try await base.fetchAll() }
        func fetchAllForBackup() async throws -> [SmartViewWire] { try await base.fetchAllForBackup() }
        func delete(id: String) async throws { try await base.delete(id: id) }
        func observeAll() -> AsyncThrowingStream<[SmartView], Error> {
            calls.smartViewSubscription()
            return base.observeAll()
        }
    }

    private final class CountingArchives: ArchiveRepository {
        private let base: GRDBArchiveRepository
        private let calls: AncillaryCalls
        init(_ base: GRDBArchiveRepository, calls: AncillaryCalls) {
            self.base = base; self.calls = calls
        }
        func archive(_ task: ModelTask) async throws { try await base.archive(task) }
        func archive(_ task: ModelTask, at archivedAt: Date) async throws {
            try await base.archive(task, at: archivedAt)
        }
        func archiveLiveTaskAndEnqueue(
            id: String, queue: any SyncQueueRepository,
            makeArchive: @Sendable (ModelTask, [SyncQueueItem]) throws
                -> (archivedAt: Date, item: SyncQueueItem)
        ) async throws -> ModelTask? {
            try await base.archiveLiveTaskAndEnqueue(id: id, queue: queue, makeArchive: makeArchive)
        }
        func restoreArchivedTaskAndEnqueue(
            id: String, queue: any SyncQueueRepository,
            transform: @Sendable (ModelTask) throws -> ModelTask,
            makeQueueItem: @Sendable (ModelTask, [SyncQueueItem]) throws -> SyncQueueItem
        ) async throws -> (task: ModelTask, enqueued: Bool)? {
            try await base.restoreArchivedTaskAndEnqueue(
                id: id, queue: queue, transform: transform, makeQueueItem: makeQueueItem)
        }
        func restore(id: String) async throws { try await base.restore(id: id) }
        func deletePermanently(id: String) async throws { try await base.deletePermanently(id: id) }
        func fetchAll() async throws -> [ModelTask] { try await base.fetchAll() }
        func fetchAllStamped() async throws -> [ArchivedTask] { try await base.fetchAllStamped() }
        func observeAll() -> AsyncThrowingStream<[ModelTask], Error> {
            calls.archiveSubscription()
            return base.observeAll()
        }
    }

    @MainActor
    private final class ObservationEvents {
        var notifications = 0
        var snapshotStates: [TaskObservationState] = []
    }

    private final class Effects {
        var snapshots: [[ModelTask]] = []
        var loadedAtCallback: [Bool] = []
        var mutations = 0
    }

    private struct Fixture {
        let store: TaskStore
        let repository: ScriptedRepository
        let queue: GRDBSyncQueueRepository
        let effects: Effects
        let defaults: UserDefaults
        let suiteName: String

        func close() {
            repository.close()
            defaults.removePersistentDomain(forName: suiteName)
        }
    }

    private func task(_ title: String) -> ModelTask {
        ModelTask(id: "observed-task", title: title, urgent: false, important: false,
                  createdAt: Date(timeIntervalSince1970: 0),
                  updatedAt: Date(timeIntervalSince1970: 0))
    }

    private func fixture(_ steps: [StreamStep], otherCalls: AncillaryCalls? = nil) throws -> Fixture {
        let db = try AppDatabase.inMemory()
        let repository = ScriptedRepository(GRDBTaskRepository(db), steps: steps)
        let queue = GRDBSyncQueueRepository(db)
        let suiteName = "task-observation-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let effects = Effects()
        let smartViews: any SmartViewRepository
        let archives: any ArchiveRepository
        if let otherCalls {
            smartViews = CountingSmartViews(GRDBSmartViewRepository(db), calls: otherCalls)
            archives = CountingArchives(GRDBArchiveRepository(db), calls: otherCalls)
        } else {
            smartViews = GRDBSmartViewRepository(db)
            archives = GRDBArchiveRepository(db)
        }
        let store = TaskStore(
            repository: repository,
            smartViewRepository: smartViews,
            archiveRepository: archives,
            trashRepository: GRDBTrashRepository(db),
            defaults: defaults, syncQueue: queue)
        store.onTasksChanged = { [weak store, effects] in
            guard let store else { return }
            effects.snapshots.append(store.tasks)
            effects.loadedAtCallback.append(store.hasLoadedTasks)
        }
        store.onMutation = { [effects] in effects.mutations += 1 }
        return Fixture(store: store, repository: repository, queue: queue,
                       effects: effects, defaults: defaults, suiteName: suiteName)
    }

    private func eventually(
        within timeout: Duration = .seconds(30), _ condition: () -> Bool
    ) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() && clock.now < deadline {
            try await _Concurrency.Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    // These original-interface cases are frozen before the production edit.
    // The 1.2 s settling period follows the fifth finished stream and exceeds
    // the original final one-second backoff; it does not shorten or change it.
    @Test(arguments: [false, true])
    func startCanRecoverAfterFiveConsecutiveFailedStreams(hadSnapshot: Bool) async throws {
        let before = task("before")
        let after = task("after")
        let first: StreamStep = hadSnapshot ? .snapshotThenFailure([before]) : .failure
        let f = try fixture([first, .failure, .failure, .failure, .failure, .open([after])])
        defer { f.close() }
        f.store.start()
        let reachedBound = try await eventually {
            f.repository.attempts == 5 && f.repository.terminations == 5
        }
        try #require(reachedBound)
        try await _Concurrency.Task.sleep(for: .milliseconds(1200))
        #expect(f.repository.attempts == 5)
        #expect(f.repository.activeCount == 0)
        #expect(f.store.hasLoadedTasks == hadSnapshot)
        #expect(f.store.tasks == (hadSnapshot ? [before] : []))
        #expect(f.effects.snapshots == (hadSnapshot ? [[before]] : []))
        print("OBSERVATION_EXHAUSTED hadSnapshot=\(hadSnapshot) events=\(f.repository.events)")

        f.store.start() // one explicit retry through the original public interface
        let recovered = try await eventually(within: .seconds(10)) {
            f.repository.attempts == 6 && f.store.tasks == [after]
        }
        #expect(recovered)
        #expect(f.repository.attempts == 6)
        #expect(f.repository.activeCount == 1)
        #expect(f.store.tasks == [after])
        #expect(f.store.hasLoadedTasks)
        #expect(f.effects.snapshots == (hadSnapshot ? [[before], [after]] : [[after]]))
        #expect(f.effects.loadedAtCallback.allSatisfy { $0 })
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
        print("OBSERVATION_RESTART hadSnapshot=\(hadSnapshot) events=\(f.repository.events)")
    }

    /// Clean-stream restart is a separately declared lifecycle policy. It is
    /// not counted as an original database-error counterexample.
    @Test(arguments: [false, true])
    func startCanRestartAfterCleanStreamTermination(hadSnapshot: Bool) async throws {
        let before = task("before")
        let after = task("after")
        let first: StreamStep = hadSnapshot ? .snapshotThenEnd([before]) : .end
        let f = try fixture([first, .open([after])])
        defer { f.close() }
        f.store.start()
        let firstEnded = try await eventually { f.repository.terminations == 1 }
        try #require(firstEnded)
        // The original task has no remaining await after this clean end.
        await _Concurrency.Task.yield()
        f.store.start()
        let recovered = try await eventually(within: .seconds(10)) {
            f.repository.attempts == 2 && f.store.tasks == [after]
        }
        #expect(recovered)
        #expect(f.repository.attempts == 2)
        #expect(f.repository.activeCount == 1)
        #expect(f.store.tasks == [after])
        #expect(f.store.hasLoadedTasks)
        #expect(f.effects.snapshots == (hadSnapshot ? [[before], [after]] : [[after]]))
        #expect(f.effects.loadedAtCallback.allSatisfy { $0 })
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }

    @Test func repeatedStartWhileObservingKeepsOneSubscriptionAndOneSnapshot() async throws {
        let observed = task("loaded")
        let f = try fixture([.open([observed])])
        defer { f.close() }
        f.store.start()
        let loaded = try await eventually { f.store.hasLoadedTasks }
        try #require(loaded)
        for _ in 0..<20 { f.store.start() }
        await _Concurrency.Task.yield()
        #expect(f.repository.attempts == 1)
        #expect(f.repository.activeCount == 1)
        #expect(f.effects.snapshots == [[observed]])
        #expect(f.effects.loadedAtCallback == [true])
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }

    // Candidate-only public contract controls. Original-interface cases above
    // remain byte-identical to the original RED fixture.
    @Test(arguments: [false, true])
    func publicRetryPublishesFailureAndRetainsTheLastSnapshot(hadSnapshot: Bool) async throws {
        let before = task("retained")
        let after = task("recovered")
        let first: StreamStep = hadSnapshot ? .snapshotThenFailure([before]) : .failure
        let f = try fixture([first, .failure, .failure, .failure, .failure, .open([after])])
        defer { f.close() }
        let store = f.store
        let events = ObservationEvents()
        let oldCallback = store.onTasksChanged
        store.onTasksChanged = { [weak store, events] in
            guard let store else { return }
            events.snapshotStates.append(store.taskObservationState)
            oldCallback?()
        }
        #expect(store.taskObservationState == .idle)
        #expect(!store.hasLoadedTasks)
        store.retryTaskObservation()
        #expect(store.taskObservationState == .observing)
        for _ in 0..<20 { store.retryTaskObservation() }

        let failed = try await eventually { store.taskObservationState == .failed }
        try #require(failed)
        #expect(f.repository.attempts == 5)
        #expect(f.repository.terminations == 5)
        #expect(f.repository.activeCount == 0)
        #expect(store.tasks == (hadSnapshot ? [before] : []))
        #expect(store.hasLoadedTasks == hadSnapshot)
        #expect(f.effects.snapshots == (hadSnapshot ? [[before]] : []))

        store.retryTaskObservation()
        #expect(store.taskObservationState == .observing)
        #expect(store.tasks == (hadSnapshot ? [before] : []))
        #expect(store.hasLoadedTasks == hadSnapshot)
        let recovered = try await eventually { store.tasks == [after] }
        try #require(recovered)
        #expect(f.repository.attempts == 6)
        #expect(f.repository.activeCount == 1)
        #expect(store.taskObservationState == .observing)
        #expect(store.hasLoadedTasks)
        #expect(f.effects.snapshots == (hadSnapshot ? [[before], [after]] : [[after]]))
        #expect(events.snapshotStates.allSatisfy { $0 == .observing })
        #expect(f.effects.loadedAtCallback.allSatisfy { $0 })
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }

    @Test(arguments: [false, true])
    func terminalObservationCallbackCanSynchronouslyInstallAReplacement(afterFailure: Bool) async throws {
        let before = task("before-terminal")
        let after = task("replacement")
        let steps: [StreamStep] = afterFailure
            ? [.failure, .failure, .failure, .failure, .failure, .open([after])]
            : [.open([before]), .open([after])]
        let f = try fixture(steps)
        defer { f.close() }
        let store = f.store
        let events = ObservationEvents()
        store.retryTaskObservation()
        withObservationTracking {
            _ = store.taskObservationState
        } onChange: { [weak store, events] in
            // Observation invokes this synchronously from the Store's
            // MainActor property mutation, before the terminal value is set.
            MainActor.assumeIsolated {
                events.notifications += 1
                store?.retryTaskObservation()
            }
        }
        if !afterFailure {
            let loaded = try await eventually { store.tasks == [before] }
            try #require(loaded)
            f.repository.close()
        }
        let replaced = try await eventually {
            events.notifications == 1 && store.tasks == [after]
        }
        try #require(replaced)
        let expectedAttempts = afterFailure ? 6 : 2
        #expect(f.repository.attempts == expectedAttempts)
        #expect(f.repository.terminations == expectedAttempts - 1)
        #expect(f.repository.activeCount == 1)
        #expect(store.taskObservationState == .observing)
        for _ in 0..<20 { store.retryTaskObservation() }
        await _Concurrency.Task.yield()
        #expect(f.repository.attempts == expectedAttempts)
        #expect(f.repository.activeCount == 1)

        // The old finishing task must neither clear this replacement's handle
        // nor overwrite its observing state. Its own clean end can still retry.
        f.repository.close()
        let stopped = try await eventually { store.taskObservationState == .stopped }
        try #require(stopped)
        #expect(f.repository.activeCount == 0)
        #expect(store.tasks == [after])
        store.retryTaskObservation()
        let restarted = try await eventually { f.repository.attempts == expectedAttempts + 1 }
        try #require(restarted)
        #expect(f.repository.activeCount == 1)
        #expect(store.taskObservationState == .observing)
        #expect(events.notifications == 1)
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }

    @Test func observingPublicationInstallsTheHandleBeforeSynchronousRetry() async throws {
        let observed = task("one-stream")
        let f = try fixture([.open([observed])])
        defer { f.close() }
        let store = f.store
        let events = ObservationEvents()
        withObservationTracking {
            _ = store.taskObservationState
        } onChange: { [weak store, events] in
            MainActor.assumeIsolated {
                events.notifications += 1
                store?.retryTaskObservation()
            }
        }
        store.retryTaskObservation()
        let loaded = try await eventually { store.hasLoadedTasks }
        try #require(loaded)
        #expect(events.notifications == 1)
        #expect(f.repository.attempts == 1)
        #expect(f.repository.activeCount == 1)
        #expect(store.taskObservationState == .observing)
        #expect(f.effects.snapshots == [[observed]])
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }

    @Test func taskOnlyRetryDoesNotStartTheOtherRepositoryObservers() async throws {
        let calls = AncillaryCalls()
        let f = try fixture([.open([])], otherCalls: calls)
        defer { f.close() }
        f.store.retryTaskObservation()
        let loaded = try await eventually { f.store.hasLoadedTasks }
        try #require(loaded)
        for _ in 0..<20 { f.store.retryTaskObservation() }
        #expect(f.repository.attempts == 1)
        #expect(calls.smartViews == 0)
        #expect(calls.archives == 0)
        #expect(f.store.taskObservationState == .observing)

        f.store.start()
        let otherObserversStarted = try await eventually {
            calls.smartViews == 1 && calls.archives == 1
        }
        try #require(otherObserversStarted)
        #expect(f.repository.attempts == 1)
        #expect(f.effects.snapshots == [[]])
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }

    @Test(arguments: [false, true])
    func deinitCancelsOpenStreamOrBackoffWithoutRetainingTheStore(inBackoff: Bool) async throws {
        var f: Fixture? = try fixture([inBackoff ? .failure : .open(nil)])
        let repository = try #require(f?.repository)
        let defaults = try #require(f?.defaults)
        let suiteName = try #require(f?.suiteName)
        let queue = try #require(f?.queue)
        let effects = try #require(f?.effects)
        defer {
            repository.close()
            defaults.removePersistentDomain(forName: suiteName)
        }
        weak var weakStore = f?.store
        f?.store.retryTaskObservation()
        let began = try await eventually {
            repository.attempts == 1 && (!inBackoff || repository.terminations == 1)
        }
        try #require(began)
        f = nil
        let released = try await eventually { weakStore == nil && repository.activeCount == 0 }
        try #require(released)
        // A cancelled original one-second sleep must not create another stream.
        try await _Concurrency.Task.sleep(for: .milliseconds(1200))
        #expect(weakStore == nil)
        #expect(repository.attempts == 1)
        #expect(repository.terminations == 1)
        #expect(repository.activeCount == 0)
        #expect(repository.events.contains(inBackoff ? "finish:1" : "cancel:1"))
        #expect(effects.snapshots.isEmpty)
        #expect(effects.mutations == 0)
        #expect(try await queue.all().isEmpty)
    }

    @Test func aSnapshotResetsTheOriginalConsecutiveFailureBudget() async throws {
        let before = task("budget-reset")
        let after = task("after-more-errors")
        let f = try fixture([
            .failure, .failure, .failure, .failure,
            .snapshotThenFailure([before]), .failure, .failure, .failure,
            .open([after])
        ])
        defer { f.close() }
        f.store.retryTaskObservation()
        let recovered = try await eventually(within: .seconds(40)) { f.store.tasks == [after] }
        try #require(recovered)
        #expect(f.repository.attempts == 9)
        #expect(f.repository.terminations == 8)
        #expect(f.repository.activeCount == 1)
        #expect(f.store.taskObservationState == .observing)
        #expect(f.store.hasLoadedTasks)
        #expect(f.effects.snapshots == [[before], [after]])
        #expect(f.effects.loadedAtCallback == [true, true])
        #expect(f.effects.mutations == 0)
        #expect(try await f.queue.all().isEmpty)
    }
}
