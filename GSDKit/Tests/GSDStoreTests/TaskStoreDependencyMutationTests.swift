import Testing
import Foundation
import GSDModel
@testable import GSDStore

/// Dependency actions may arrive from an older window or an asynchronously lagging UI snapshot.
/// They must change the current row and queue that row, without reviving a deleted task.
@MainActor
struct TaskStoreDependencyMutationTests {
    private let opened = Date(timeIntervalSince1970: 1_700_000_000)
    private let changed = Date(timeIntervalSince1970: 1_700_000_060)

    private func makeStore() throws -> (TaskStore, GRDBTaskRepository, GRDBSyncQueueRepository) {
        let db = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(db)
        let queue = GRDBSyncQueueRepository(db)
        let store = TaskStore(
            repository: repository,
            smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db),
            trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            clock: { Date(timeIntervalSince1970: 1_700_000_120) },
            syncQueue: queue
        )
        return (store, repository, queue)
    }

    private func task(_ id: String, dependencies: [String] = []) -> Task {
        Task(id: id, title: id, urgent: false, important: true,
             createdAt: opened, updatedAt: opened, dependencies: dependencies)
    }

    @Test func addingFromStaleSnapshotPreservesCurrentTaskAndQueuedPayload() async throws {
        let (store, repository, queue) = try makeStore()
        let stale = task("A", dependencies: ["B"])
        var current = stale
        current.title = "Updated in another window"
        current.description = "Current notes"
        current.richContent = "{\"document\":\"current\"}"
        current.completed = true
        current.completedAt = changed
        current.dependencies = ["B", "C"]
        current.updatedAt = changed
        for row in [current, task("B"), task("C"), task("D")] {
            try await repository.upsert(row)
        }

        try await store.addDependency("D", to: stale)

        let stored = try #require(try await repository.fetch(id: "A"))
        #expect(stored.title == current.title)
        #expect(stored.description == current.description)
        #expect(stored.richContent == current.richContent)
        #expect(stored.completed && stored.completedAt == current.completedAt)
        #expect(stored.dependencies == ["B", "C", "D"])
        let pending = try await queue.pending()
        #expect(pending.count == 1)
        #expect(pending.first?.payload == stored)
    }

    @Test func removingFromStaleSnapshotPreservesCurrentTaskAndQueuedPayload() async throws {
        let (store, repository, queue) = try makeStore()
        let stale = task("A", dependencies: ["B"])
        var current = stale
        current.title = "Updated in another window"
        current.description = "Current notes"
        current.richContent = "{\"document\":\"current\"}"
        current.completed = true
        current.completedAt = changed
        current.dependencies = ["B", "C"]
        current.updatedAt = changed
        try await repository.upsert(current)

        try await store.removeDependency("B", from: stale)

        let stored = try #require(try await repository.fetch(id: "A"))
        #expect(stored.title == current.title)
        #expect(stored.description == current.description)
        #expect(stored.richContent == current.richContent)
        #expect(stored.completed && stored.completedAt == current.completedAt)
        #expect(stored.dependencies == ["C"])
        let pending = try await queue.pending()
        #expect(pending.count == 1)
        #expect(pending.first?.payload == stored)
    }

    @Test func alreadyAddedDependencyDoesNotQueueAgain() async throws {
        let (store, repository, queue) = try makeStore()
        let stale = task("A")
        var current = stale
        current.dependencies = ["B"]
        current.updatedAt = changed
        try await repository.upsert(current)
        try await repository.upsert(task("B"))

        try await store.addDependency("B", to: stale)

        #expect(try await repository.fetch(id: "A") == current)
        #expect(try await queue.pending().isEmpty)
    }

    @Test func alreadyRemovedDependencyDoesNotQueueAgain() async throws {
        let (store, repository, queue) = try makeStore()
        let stale = task("A", dependencies: ["B"])
        var current = stale
        current.dependencies = []
        current.updatedAt = changed
        try await repository.upsert(current)

        try await store.removeDependency("B", from: stale)

        #expect(try await repository.fetch(id: "A") == current)
        #expect(try await queue.pending().isEmpty)
    }

    @Test func addingToDeletedTaskDoesNotResurrectIt() async throws {
        let (store, repository, queue) = try makeStore()
        let stale = task("A")
        try await repository.upsert(stale)
        try await repository.upsert(task("B"))
        try await repository.delete(id: "A")

        try await store.addDependency("B", to: stale)

        #expect(try await repository.fetch(id: "A") == nil)
        #expect(try await queue.pending().isEmpty)
    }

    @Test func removingFromDeletedTaskDoesNotResurrectIt() async throws {
        let (store, repository, queue) = try makeStore()
        let stale = task("A", dependencies: ["B"])
        try await repository.upsert(stale)
        try await repository.delete(id: "A")

        try await store.removeDependency("B", from: stale)

        #expect(try await repository.fetch(id: "A") == nil)
        #expect(try await queue.pending().isEmpty)
    }
}
