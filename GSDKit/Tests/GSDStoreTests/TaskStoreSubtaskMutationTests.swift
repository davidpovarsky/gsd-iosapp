import Testing
import Foundation
import GRDB
import Synchronization
import GSDModel
@testable import GSDStore

/// Actions can arrive from the same old task snapshot, including concurrent native AI tools.
/// Only the addressed child is changed; the transaction-current parent and siblings survive.
@MainActor
struct TaskStoreSubtaskMutationTests {
    enum Action: String, CaseIterable, Sendable {
        case add, toggle, delete
    }

    enum Mode: String, CaseIterable, Sendable {
        case oneStore, twoStoresOneWriter, twoStoresSeparatePools
    }

    private final class IDs: Sendable {
        private let value = Mutex(0)
        func next() -> String {
            value.withLock {
                $0 += 1
                return "new-child-\($0)"
            }
        }
        var count: Int { value.withLock { $0 } }
    }

    private struct Fixture {
        let databases: [AppDatabase]
        let stores: [TaskStore]
        let repository: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let ids: IDs
        let directory: URL?

        func close() {
            for database in databases { try? database.writer.close() }
            if let directory { try? FileManager.default.removeItem(at: directory) }
        }
    }

    private let opened = Date(timeIntervalSince1970: 1_700_000_000)
    private let changed = Date(timeIntervalSince1970: 1_700_000_060)
    private let written = Date(timeIntervalSince1970: 1_700_000_120)

    private func fixture(_ mode: Mode = .oneStore) throws -> Fixture {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-subtask-mutation-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: owned, withIntermediateDirectories: true)
            let path = owned.appendingPathComponent("tasks.sqlite").path
            databases = [
                try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration())),
                try AppDatabase(DatabasePool(path: path, configuration: AppDatabase.makeConfiguration()))
            ]
            directory = owned
        } else {
            databases = [try AppDatabase.inMemory()]
            directory = nil
        }
        let ids = IDs()
        func store(_ database: AppDatabase) -> TaskStore {
            TaskStore(
                repository: GRDBTaskRepository(database),
                smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database),
                trashRepository: GRDBTrashRepository(database),
                defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
                clock: { Date(timeIntervalSince1970: 1_700_000_120) },
                newID: { ids.next() },
                syncQueue: GRDBSyncQueueRepository(database)
            )
        }
        let first = store(databases[0])
        let second = mode == .oneStore ? first : store(databases.last!)
        return Fixture(databases: databases, stores: [first, second],
                       repository: GRDBTaskRepository(databases[0]),
                       queue: GRDBSyncQueueRepository(databases[0]),
                       ids: ids, directory: directory)
    }

    private func task() -> GSDModel.Task {
        GSDModel.Task(
            id: "parent", title: "Original", urgent: false, important: true,
            createdAt: opened, updatedAt: opened,
            subtasks: [Subtask(id: "child-a", title: "A"),
                       Subtask(id: "child-b", title: "B")])
    }

    private func edited(_ original: GSDModel.Task) -> GSDModel.Task {
        var current = original
        current.title = "כותרת עדכנית מחלון אחר"
        current.description = "Current notes — שלום"
        current.richContent = "{\"document\":\"current\",\"state\":{\"checked\":true}}"
        current.completed = true
        current.completedAt = changed
        current.dependencies = ["latest-dependency"]
        current.savedAt = changed
        current.updatedAt = changed
        current.subtasks = [
            Subtask(id: "child-b", title: "B changed"),
            Subtask(id: "child-a", title: "A changed", completed: true),
            Subtask(id: "child-c", title: "C added elsewhere")
        ]
        return current
    }

    private func apply(_ action: Action, store: TaskStore, snapshot: GSDModel.Task,
                       childID: String) async throws {
        switch action {
        case .add:
            try await store.addSubtask(to: snapshot, title: "Added \(childID)")
        case .toggle:
            try await store.toggleSubtask(in: snapshot, subtaskID: childID)
        case .delete:
            try await store.deleteSubtask(in: snapshot, subtaskID: childID)
        }
    }

    private func applyOnce(_ action: Action, store: TaskStore,
                           snapshot: GSDModel.Task, childID: String) async -> String {
        do {
            try await apply(action, store: store, snapshot: snapshot, childID: childID)
            return "success"
        } catch {
            return String(describing: error)
        }
    }

    @Test(arguments: Action.allCases)
    func staleChildActionPreservesCurrentParentAndSiblings(action: Action) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task()
        let current = edited(stale)
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await apply(action, store: fixture.stores[0], snapshot: stale, childID: "child-a")

        var expected = current
        expected.updatedAt = written
        switch action {
        case .add:
            expected.subtasks.append(Subtask(id: "new-child-1", title: "Added child-a"))
        case .toggle:
            expected.subtasks[1].completed = false
        case .delete:
            expected.subtasks.removeAll { $0.id == "child-a" }
        }
        let stored = try #require(try await fixture.repository.fetch(id: stale.id))
        let pending = try await fixture.queue.pending()
        #expect(stored == expected)
        #expect(stored.richContent.map { Array($0.utf8) } == current.richContent.map { Array($0.utf8) })
        #expect(pending.count == 1)
        #expect(pending.first?.payload == stored)
        #expect(pending.first?.payload?.richContent == current.richContent)
        #expect(callbacks == 1)
        #expect(fixture.ids.count == (action == .add ? 1 : 0))
    }

    @Test(arguments: Action.allCases)
    func childActionDoesNotResurrectDeletedParent(action: Action) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task()
        try await fixture.repository.upsert(stale)
        try await fixture.repository.delete(id: stale.id)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await apply(action, store: fixture.stores[0], snapshot: stale, childID: "child-a")

        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: [Action.toggle, .delete])
    func removedChildIsANoopEvenWhenTheCallerStillContainsIt(action: Action) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task()
        var current = edited(stale)
        current.subtasks.removeAll { $0.id == "child-a" }
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await apply(action, store: fixture.stores[0], snapshot: stale, childID: "child-a")

        let stored = try #require(try await fixture.repository.fetch(id: stale.id))
        #expect(stored == current)
        #expect(stored.richContent == current.richContent)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: Action.allCases, Mode.allCases)
    func concurrentChildActionsKeepBothAcknowledgedChanges(action: Action, mode: Mode) async throws {
        let fixture = try fixture(mode)
        defer { fixture.close() }
        let stale = task()
        try await fixture.repository.upsert(stale)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }

        async let first = applyOnce(action, store: fixture.stores[0], snapshot: stale, childID: "child-a")
        async let second = applyOnce(action, store: fixture.stores[1], snapshot: stale, childID: "child-b")
        let pair = await (first, second)
        let stored = try #require(try await fixture.repository.fetch(id: stale.id))
        let pending = try await fixture.queue.pending()
        print("SUBTASK \(action.rawValue) \(mode.rawValue): \([pair.0, pair.1]); clientRetry=false; children=\(stored.subtasks.map(\.id))")
        #expect(pair.0 == "success" && pair.1 == "success")
        switch action {
        case .add:
            #expect(Set(stored.subtasks.map(\.id)) == Set(["child-a", "child-b", "new-child-1", "new-child-2"]))
            #expect(Set(stored.subtasks.map(\.title)) == Set(["A", "B", "Added child-a", "Added child-b"]))
            #expect(fixture.ids.count == 2)
        case .toggle:
            #expect(stored.subtasks.count == 2 && stored.subtasks.allSatisfy(\.completed))
        case .delete:
            #expect(stored.subtasks.isEmpty)
        }
        #expect(stored.title == stale.title)
        #expect(pending.count == 2)
        #expect(pending.contains { $0.payload == stored })
        #expect(callbacks == 2)
    }
}
