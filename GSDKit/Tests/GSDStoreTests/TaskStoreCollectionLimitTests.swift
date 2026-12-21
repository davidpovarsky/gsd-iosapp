import Testing
import Foundation
import GRDB
import Synchronization
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreCollectionLimitTests {
    enum Collection: String, CaseIterable, Sendable { case subtasks, dependencies }
    enum Mode: String, CaseIterable, Sendable { case oneStore, twoStoresOneWriter, twoStoresSeparatePools }
    enum InvalidEdge: CaseIterable, Sendable { case selfReference, missing, cycle }

    private final class IDs: Sendable {
        private let value = Mutex(0)
        func next() -> String {
            value.withLock {
                $0 += 1
                return "new-child-\($0)"
            }
        }
    }

    private struct Fixture {
        let databases: [AppDatabase]
        let stores: [TaskStore]
        let repository: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let directory: URL?

        func close() {
            for database in databases { try? database.writer.close() }
            if let directory { try? FileManager.default.removeItem(at: directory) }
        }
    }

    private let opened = Date(timeIntervalSince1970: 1_700_000_000)

    private func fixture(_ mode: Mode = .oneStore) throws -> Fixture {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-collection-limits-\(UUID().uuidString)")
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
                       queue: GRDBSyncQueueRepository(databases[0]), directory: directory)
    }

    private func task(_ id: String) -> GSDModel.Task {
        GSDModel.Task(id: id, title: id, description: "Current notes",
                      urgent: false, important: true, createdAt: opened, updatedAt: opened)
    }

    private func seeded(_ fixture: Fixture, collection: Collection, count: Int) async throws -> GSDModel.Task {
        var parent = task("parent")
        parent.richContent = "{\"document\":\"keep exactly\"}"
        if collection == .subtasks {
            parent.subtasks = (0..<count).map { Subtask(id: "child-\($0)", title: "Child \($0)") }
        } else {
            parent.dependencies = (0..<count).map { "dependency-\($0)" }
            for id in parent.dependencies { try await fixture.repository.upsert(task(id)) }
            try await fixture.repository.upsert(task("addition-a"))
            try await fixture.repository.upsert(task("addition-b"))
        }
        try await fixture.repository.upsert(parent)
        return parent
    }

    private func limit(_ collection: Collection) -> Int {
        collection == .subtasks ? FieldLimits.maxSubtasks : FieldLimits.maxDependencies
    }

    private func limitError(_ collection: Collection) -> GSDModel.ValidationError {
        collection == .subtasks ? .tooManySubtasks : .tooManyDependencies
    }

    private func count(_ task: GSDModel.Task, _ collection: Collection) -> Int {
        collection == .subtasks ? task.subtasks.count : task.dependencies.count
    }

    private func add(_ collection: Collection, store: TaskStore, snapshot: GSDModel.Task,
                     id: String = "addition-a") async throws {
        if collection == .subtasks { try await store.addSubtask(to: snapshot, title: id) }
        else { try await store.addDependency(id, to: snapshot) }
    }

    private func addOnce(_ collection: Collection, store: TaskStore,
                         snapshot: GSDModel.Task, id: String) async -> String {
        do {
            try await add(collection, store: store, snapshot: snapshot, id: id)
            return "success"
        } catch {
            return String(describing: error)
        }
    }

    @Test(arguments: Collection.allCases)
    func currentFullCollectionRejectsAnotherItem(collection: Collection) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: collection, count: limit(collection))
        // The caller's old copy had room, but the database has reached the authoritative cap.
        var stale = current
        if collection == .subtasks { stale.subtasks.removeLast() }
        else { stale.dependencies.removeLast() }
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: limitError(collection)) {
            try await add(collection, store: fixture.stores[0], snapshot: stale)
        }

        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: Collection.allCases)
    func staleFullSnapshotDoesNotBlockAValidCurrentAddition(collection: Collection) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: collection, count: limit(collection) - 1)
        var stale = current
        if collection == .subtasks { stale.subtasks.append(Subtask(id: "removed-child", title: "Removed")) }
        else { stale.dependencies.append("removed-dependency") }

        try await add(collection, store: fixture.stores[0], snapshot: stale)

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(count(stored, collection) == limit(collection))
        #expect(stored.richContent == current.richContent)
        #expect(!stored.subtasks.contains { $0.id == "removed-child" })
        #expect(!stored.dependencies.contains("removed-dependency"))
        #expect(try await fixture.queue.pending().count == 1)
    }

    @Test(arguments: Collection.allCases, Mode.allCases)
    func competingWritersCannotTakeTheLastSlotTwice(collection: Collection, mode: Mode) async throws {
        let fixture = try fixture(mode)
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: collection, count: limit(collection) - 1)
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }

        async let first = addOnce(collection, store: fixture.stores[0], snapshot: current, id: "addition-a")
        async let second = addOnce(collection, store: fixture.stores[1], snapshot: current, id: "addition-b")
        let pair = await (first, second)
        let outcomes = [pair.0, pair.1]
        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        let pending = try await fixture.queue.pending()
        print("COLLECTION_LIMIT \(collection.rawValue) \(mode.rawValue): \(outcomes); clientRetry=false; count=\(count(stored, collection))")
        #expect(outcomes.filter { $0 == "success" }.count == 1)
        #expect(outcomes.filter { $0 == String(describing: limitError(collection)) }.count == 1)
        #expect(count(stored, collection) == limit(collection))
        #expect(stored.richContent == current.richContent)
        #expect(pending.count == 1)
        #expect(pending.first?.payload == stored)
        #expect(callbacks == 1)
    }

    @Test func duplicateDependencyAtTheLimitRemainsANoop() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: .dependencies, count: FieldLimits.maxDependencies)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await fixture.stores[0].addDependency("dependency-0", to: current)

        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: InvalidEdge.allCases)
    func originalGraphErrorsRetainPriorityAtTheLimit(edge: InvalidEdge) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: .dependencies, count: FieldLimits.maxDependencies)
        var cyclic = task("cycle-candidate")
        cyclic.dependencies = [current.id]
        try await fixture.repository.upsert(cyclic)
        let id: String
        let expected: DependencyError
        switch edge {
        case .selfReference: id = current.id; expected = .selfReference
        case .missing: id = "missing"; expected = .missingTask
        case .cycle: id = cyclic.id; expected = .cycle
        }

        await #expect(throws: expected) {
            try await fixture.stores[0].addDependency(id, to: current)
        }

        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.pending().isEmpty)
    }

    @Test(arguments: ["", String(repeating: "ש\u{05C1}", count: 101)])
    func invalidChildTitleLeavesRowAndOutboxUnchanged(title: String) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: .subtasks, count: 0)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: GSDModel.ValidationError.subtaskTitleLength) {
            try await fixture.stores[0].addSubtask(to: current, title: title)
        }

        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: [String(repeating: "ש\u{05C1}", count: 100),
                      String(repeating: "👩🏽‍💻", count: 100), "  שלום  "])
    func validUnicodeChildTitleIsStoredExactly(title: String) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = try await seeded(fixture, collection: .subtasks, count: 0)

        try await fixture.stores[0].addSubtask(to: current, title: title)

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(stored.subtasks.count == 1)
        #expect(stored.subtasks.first?.title.utf8.elementsEqual(title.utf8) == true)
        #expect(try await fixture.queue.pending().count == 1)
    }

    @Test(arguments: Collection.allCases)
    func missingParentStillReturnsBeforeValidation(collection: Collection) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let stale = task("removed-parent")
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        if collection == .subtasks {
            try await fixture.stores[0].addSubtask(to: stale, title: "")
        } else {
            try await fixture.stores[0].addDependency("missing-dependency", to: stale)
        }

        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        #expect(try await fixture.queue.pending().isEmpty)
        #expect(callbacks == 0)
    }
}
