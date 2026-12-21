import Foundation
import GRDB
import Synchronization
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct TaskDatasetExportTests {
    typealias F = PlannedDatePreservationFixture
    final class Calls { var mutations = 0 }
    struct Fixture {
        let app: AppDatabase
        let repo: GRDBTaskRepository
        let archive: GRDBArchiveRepository
        let trash: GRDBTrashRepository
        let views: GRDBSmartViewRepository
        let queue: GRDBSyncQueueRepository
        let store: TaskStore
        let defaults: UserDefaults
        let calls: Calls
    }

    func fixture(_ database: AppDatabase? = nil) throws -> Fixture {
        let app = try database ?? AppDatabase.inMemory()
        let repo = GRDBTaskRepository(app), archive = GRDBArchiveRepository(app)
        let trash = GRDBTrashRepository(app), views = GRDBSmartViewRepository(app)
        let queue = GRDBSyncQueueRepository(app)
        let defaults = try #require(UserDefaults(suiteName: "export-\(UUID().uuidString)"))
        let store = TaskStore(repository: repo, smartViewRepository: views,
                              archiveRepository: archive, trashRepository: trash,
                              defaults: defaults, feedbackDefaults: defaults,
                              clock: { F.moveStamp }, syncQueue: queue)
        let calls = Calls()
        store.onMutation = { calls.mutations += 1 }
        return Fixture(app: app, repo: repo, archive: archive, trash: trash,
                       views: views, queue: queue, store: store, defaults: defaults, calls: calls)
    }

    func rows(_ app: AppDatabase) async throws -> [String: [Data]] {
        try await app.writer.read { db in
            var result: [String: [Data]] = [:]
            for table in ["tasks", "archivedTasks", "deletedTasks", "smartViews", "syncQueue", "cloudLibrarySync"] {
                result[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
                    .map { Data($0.description.utf8) }
            }
            return result
        }
    }

    @Test(arguments: F.Presence.allCases, [false, true])
    func immediateCommittedWriteIsExportedWithoutWaitingForObservation(
        _ presence: F.Presence, _ throughStore: Bool
    ) async throws {
        let f = try fixture()
        var task = F.task(presence)
        task.dependencies = []
        if throughStore { try await f.store.create(task) }
        else { try await GRDBTaskRepository(f.app).upsert(task) }
        #expect(f.store.tasks.isEmpty)
        let current = try #require(try await f.repo.fetch(id: task.id))
        let before = try await rows(f.app), callbacks = f.calls.mutations
        let exported = try TaskExport.decode(try await f.store.exportJSON())
        let copied = try #require(exported.tasks.first)
        #expect(try TaskMutationIdentity.sameTask(copied, current))
        #expect(try await rows(f.app) == before)
        #expect(f.calls.mutations == callbacks)
        #expect(f.store.tasks.isEmpty)
    }

    @Test(arguments: F.Presence.allCases)
    func exportPreservesAllOriginalStoresPayloadsAndRecoveryStamps(_ presence: F.Presence) async throws {
        let f = try fixture()
        let live = F.task(presence, id: "live")
        var archive = F.task(presence, id: "archive")
        archive.savedAt = F.stamp
        let trash = F.task(presence, id: "trash")
        try await f.repo.upsert(live)
        try await f.archive.archive(archive, at: F.stamp)
        try await f.trash.trash(trash, at: F.moveStamp)
        let view = SmartView(id: "custom", name: "Work العربية", icon: "star",
                             criteria: FilterCriteria(tags: ["é"]), isBuiltIn: false)
        try await f.views.upsert(view, createdAt: F.stamp, updatedAt: F.moveStamp)
        f.store.pin(view.id)
        let before = try await rows(f.app), callbacks = f.calls.mutations
        let exported = try TaskExport.decode(try await f.store.exportJSON())
        let active = try #require(exported.tasks.first)
        let archived = try #require(exported.archivedTasks?.first)
        let trashed = try #require(exported.deletedTasks?.first)
        #expect(try TaskMutationIdentity.sameTask(active, live))
        #expect(try TaskMutationIdentity.sameTask(archived.task, archive))
        #expect(try TaskMutationIdentity.sameTask(trashed.task, trash))
        #expect(archived.stampedAt == F.stamp && archived.stampKey == .archivedAt)
        #expect(trashed.stampedAt == F.moveStamp && trashed.stampKey == .deletedAt)
        #expect(exported.smartViews == (try await f.views.fetchAllForBackup()))
        #expect(exported.appPreferences?.pinnedSmartViewIds == [view.id])
        #expect(try await rows(f.app) == before)
        #expect(f.calls.mutations == callbacks)
    }

    @Test(arguments: ["archive", "trash", "views", "queue"])
    func mixedDatabaseComponentsRefuseExportWithoutReadingAnotherAccountsRows(_ component: String) async throws {
        let f = try fixture(), foreign = try fixture()
        try await f.repo.upsert(F.task(.value))
        try await foreign.archive.archive(F.task(.value, id: "foreign"), at: F.stamp)
        let store = TaskStore(
            repository: f.repo,
            smartViewRepository: component == "views" ? foreign.views : f.views,
            archiveRepository: component == "archive" ? foreign.archive : f.archive,
            trashRepository: component == "trash" ? foreign.trash : f.trash,
            defaults: f.defaults, clock: { F.moveStamp },
            syncQueue: component == "queue" ? foreign.queue : f.queue)
        let ownBefore = try await rows(f.app), foreignBefore = try await rows(foreign.app)
        await #expect(throws: TaskDatasetMutationError.mismatchedWriter) {
            _ = try await store.exportJSON()
        }
        #expect(try await rows(f.app) == ownBefore)
        #expect(try await rows(foreign.app) == foreignBefore)
    }

    @Test func exportingDoesNotInvalidateCommittedUndoOrMutateOriginalRows() async throws {
        let f = try fixture()
        try await f.repo.upsert(F.task(.value))
        let receipt = try #require(try await f.store.performUndoable(.urgent(true), taskID: "planning-row"))
        let before = try await rows(f.app), callbacks = f.calls.mutations
        let exported = try TaskExport.decode(try await f.store.exportJSON())
        #expect(exported.tasks.first == receipt.after)
        #expect(try await rows(f.app) == before)
        #expect(f.calls.mutations == callbacks)
        #expect(try await f.store.undo(receipt))
        #expect(try await f.repo.fetch(id: receipt.taskID)?.urgent == false)
    }
}

extension TaskDatasetExportTests {
    final class SnapshotGate: Sendable {
        let calls = Mutex(0)
        let valid = Mutex(true)
        let entered = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)

        func isCurrent() -> Bool {
            let pause = calls.withLock { $0 += 1; return $0 == 2 }
            if pause {
                entered.continuation.yield(())
                guard release.wait(timeout: .now() + 10) == .success else { return false }
            }
            return valid.withLock { $0 }
        }
    }

    func awaitEntered(_ stream: AsyncStream<Void>) async throws {
        let arrived = try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                var iterator = stream.makeAsyncIterator()
                return await iterator.next() != nil
            }
            group.addTask {
                try await _Concurrency.Task<Never, Never>.sleep(for: .seconds(10))
                return false
            }
            let first = try await group.next() ?? false
            group.cancelAll()
            return first
        }
        try #require(arrived, "Original repository did not reach the controlled read boundary")
    }

    func stores(_ f: Fixture) -> TaskDatasetStores {
        TaskDatasetStores(archive: f.archive, trash: f.trash, smartViews: f.views, queue: f.queue)
    }

    @Test(arguments: F.Move.allCases)
    func originalReadSnapshotCannotMixAConcurrentPlacementTransition(_ move: F.Move) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "gsd-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appending(path: "original.sqlite").path
        let app = try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration()))
        let other = try AppDatabase(DatabaseQueue(path: path, configuration: AppDatabase.makeConfiguration()))
        defer {
            try? other.writer.close()
            try? app.writer.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let f = try fixture(app), gate = SnapshotGate()
        let original = F.task(.value)
        try await f.repo.upsert(original)
        let repositories = stores(f), repo = f.repo
        let reading = _Concurrency.Task {
            try await repo.readDataset(stores: repositories, isCurrent: { gate.isCurrent() })
        }
        defer { gate.release.signal() }
        try await awaitEntered(gate.entered.stream)
        // The live SELECT has established the WAL read snapshot. A different
        // original connection now commits its complete live->recovery transition.
        switch move {
        case .archive: try await GRDBArchiveRepository(other).archive(original, at: F.moveStamp)
        case .trash: try await GRDBTrashRepository(other).trash(original, at: F.moveStamp)
        }
        gate.release.signal()
        let snapshot = try await reading.value
        #expect(snapshot.tasks == [original])
        #expect(snapshot.archivedTasks.isEmpty && snapshot.deletedTasks.isEmpty)
        let next = try await f.repo.readDataset(stores: repositories, isCurrent: { true })
        #expect(next.tasks.isEmpty)
        let moved = move == .archive ? next.archivedTasks : next.deletedTasks
        #expect(moved.count == 1 && moved.first?.task == original)
        #expect(moved.first?.stampedAt == F.moveStamp)
        #expect(try await f.queue.all().isEmpty)
    }

    @Test func invalidatedContextDuringOriginalSnapshotRefusesEveryRow() async throws {
        let f = try fixture(), gate = SnapshotGate()
        try await f.repo.upsert(F.task(.value))
        let before = try await rows(f.app), repositories = stores(f), repo = f.repo
        let reading = _Concurrency.Task {
            try await repo.readDataset(stores: repositories, isCurrent: { gate.isCurrent() })
        }
        defer { gate.release.signal() }
        try await awaitEntered(gate.entered.stream)
        gate.valid.withLock { $0 = false }
        gate.release.signal()
        await #expect(throws: TaskDatasetMutationError.contextChanged) { _ = try await reading.value }
        #expect(try await rows(f.app) == before)
    }

    final class DeliveryGate: Sendable {
        let entered = AsyncStream<Void>.makeStream()
        private let state = Mutex<(released: Bool, continuation: CheckedContinuation<Void, Never>?)>((false, nil))
        func hold() async {
            await withCheckedContinuation { continuation in
                let wait = state.withLock { state in
                    if state.released { return false }
                    state.continuation = continuation
                    return true
                }
                if wait { entered.continuation.yield(()) }
                else { continuation.resume() }
            }
        }
        func release() {
            let continuation = state.withLock { state in
                state.released = true
                defer { state.continuation = nil }
                return state.continuation
            }
            continuation?.resume()
        }
    }

    /// A delivery barrier around one complete original read, never synthetic rows.
    final class DeliveryRepository: TaskRepository {
        let base: GRDBTaskRepository
        let gate: DeliveryGate
        init(base: GRDBTaskRepository, gate: DeliveryGate) { self.base = base; self.gate = gate }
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
        func readDataset(stores: TaskDatasetStores, isCurrent: @Sendable () -> Bool) async throws -> TaskDatasetSnapshot {
            let snapshot = try await base.readDataset(stores: stores, isCurrent: isCurrent)
            await gate.hold()
            return snapshot
        }
        func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
    }

    @Test func accountChangeAfterTheReadRefusesDeliveryOfThePreviousAccountsBackup() async throws {
        let f = try fixture(), gate = DeliveryGate()
        try await f.repo.upsert(F.task(.value))
        let store = TaskStore(repository: DeliveryRepository(base: f.repo, gate: gate),
                              smartViewRepository: f.views, archiveRepository: f.archive,
                              trashRepository: f.trash, defaults: f.defaults,
                              clock: { F.moveStamp }, syncQueue: f.queue)
        let before = try await rows(f.app)
        let exporting = _Concurrency.Task { @MainActor in try await store.exportJSON() }
        defer { gate.release() }
        try await awaitEntered(gate.entered.stream)
        store.invalidateUndoReceipts()
        gate.release()
        await #expect(throws: TaskDatasetMutationError.contextChanged) { _ = try await exporting.value }
        #expect(try await rows(f.app) == before)
    }

    @Test func queuedExportCannotAdoptAReplacementAccountContext() async throws {
        let f = try fixture()
        try await f.repo.upsert(F.task(.value))
        let gate = TaskMutationUndoTests.AdmissionClock()
        let store = TaskStore(repository: f.repo, smartViewRepository: f.views,
                              archiveRepository: f.archive, trashRepository: f.trash,
                              defaults: f.defaults, clock: { gate.now() }, syncQueue: f.queue)
        let before = try await rows(f.app)
        let mutation = _Concurrency.Task { @MainActor in
            try await store.performUndoable(.urgent(true), taskID: "planning-row")
        }
        defer { gate.release.signal() }
        try await awaitEntered(gate.entered.stream)
        let started = AsyncStream<Void>.makeStream()
        let exporting = _Concurrency.Task { @MainActor in
            started.continuation.yield(())
            return try await store.exportJSON()
        }
        try await awaitEntered(started.stream)
        store.invalidateUndoReceipts()
        gate.release.signal()
        #expect(try await mutation.value == nil)
        await #expect(throws: TaskDatasetMutationError.contextChanged) { _ = try await exporting.value }
        #expect(try await rows(f.app) == before)
    }

    @Test func cancelledExportBeforeAdmissionReturnsNoBackupAndChangesNothing() async throws {
        let f = try fixture()
        try await f.repo.upsert(F.task(.value))
        let before = try await rows(f.app), store = f.store
        let exporting = _Concurrency.Task { @MainActor in try await store.exportJSON() }
        exporting.cancel()
        await #expect(throws: CancellationError.self) { _ = try await exporting.value }
        #expect(try await rows(f.app) == before)
        #expect(f.calls.mutations == 0)
    }

    @Test(arguments: F.Place.allCases)
    func legacyNullTimerKeepsItsOriginalDecoderResultAndPersistedBytes(_ place: F.Place) async throws {
        let f = try fixture(), task = F.task(.value)
        var entries = try #require(JSONSerialization.jsonObject(with: GSDJSON.encoder.encode(task.timeEntries)) as? [[String: Any]])
        entries[0]["endedAt"] = NSNull()
        let raw = String(decoding: try JSONSerialization.data(withJSONObject: entries, options: [.sortedKeys]), as: UTF8.self)
        try await f.app.writer.write { db in
            switch place {
            case .live:
                var record = try TaskRecord(task); record.timeEntries = raw; try record.insert(db)
            case .archive:
                var record = try ArchivedTaskRecord(task, archivedAt: F.stamp); record.timeEntries = raw; try record.insert(db)
            case .trash:
                var record = try DeletedTaskRecord(task, deletedAt: F.moveStamp); record.timeEntries = raw; try record.insert(db)
            }
        }
        let expected = try #require(try await F.fetch(place, in: f.app))
        let before = try await rows(f.app)
        let exported = try TaskExport.decode(try await f.store.exportJSON())
        let candidates: [GSDModel.Task]
        switch place {
        case .live: candidates = exported.tasks
        case .archive: candidates = (exported.archivedTasks ?? []).map(\.task)
        case .trash: candidates = (exported.deletedTasks ?? []).map(\.task)
        }
        let actual = try #require(candidates.first)
        #expect(actual.timeEntries.first?.endedAt == nil)
        #expect(try TaskMutationIdentity.sameTask(actual, expected))
        #expect(try await rows(f.app) == before)
    }
}
