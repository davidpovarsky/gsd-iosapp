import Testing
import Foundation
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreAtomicDependencyTests {
    enum Mode: String, CaseIterable, Sendable {
        case oneStore
        case twoStoresOneWriter
        case twoStoresSeparatePools
    }

    private struct Fixture: Sendable {
        let databases: [AppDatabase]
        let stores: [TaskStore]
        let repository: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let barrier: DependencyReadBarrier
        let directory: URL?

        func close() {
            for database in databases { try? database.writer.close() }
            if let directory { try? FileManager.default.removeItem(at: directory) }
        }
    }

    private struct Attempt: Sendable {
        let outcome: String
        let busyRetries: Int
        let rawBusyResults: [Int32]
    }

    private func task(_ id: String) -> GSDModel.Task {
        GSDModel.Task(id: id, title: id, urgent: false, important: true,
                      createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func fixture(_ mode: Mode) throws -> Fixture {
        let databases: [AppDatabase]
        let directory: URL?
        if mode == .twoStoresSeparatePools {
            let owned = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-atomic-dependency-\(UUID().uuidString)")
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
        let barrier = DependencyReadBarrier()
        let repository = GRDBTaskRepository(databases[0])
        let queue = GRDBSyncQueueRepository(databases[0])
        func store(_ database: AppDatabase) -> TaskStore {
            TaskStore(
                repository: DependencyReadBarrierRepository(
                    base: GRDBTaskRepository(database), barrier: barrier),
                smartViewRepository: GRDBSmartViewRepository(database),
                archiveRepository: GRDBArchiveRepository(database),
                trashRepository: GRDBTrashRepository(database),
                defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
                clock: { Date(timeIntervalSince1970: 1_700_000_120) },
                syncQueue: GRDBSyncQueueRepository(database)
            )
        }
        let first = store(databases[0])
        let second = mode == .oneStore ? first : store(databases.last!)
        return Fixture(databases: databases, stores: [first, second], repository: repository,
                       queue: queue, barrier: barrier, directory: directory)
    }

    /// Test-client retry is explicit and records every SQLite contention response.
    /// It is not an assertion that the application UI has automatic retry.
    private func attempt(_ store: TaskStore, dependent: GSDModel.Task, prerequisite: String,
                         barrier: DependencyReadBarrier) async -> Attempt {
        var busyResults: [Int32] = []
        while true {
            do {
                try await store.addDependency(prerequisite, to: dependent)
                await barrier.operationFinished()
                return Attempt(outcome: "success", busyRetries: busyResults.count,
                               rawBusyResults: busyResults)
            } catch let error as DatabaseError
                where (error.resultCode == .SQLITE_BUSY || error.resultCode == .SQLITE_LOCKED)
                    && busyResults.count < 8 {
                busyResults.append(error.extendedResultCode.rawValue)
                do { try await _Concurrency.Task.sleep(for: .milliseconds(5)) }
                catch {
                    await barrier.operationFinished()
                    return Attempt(outcome: "cancelled", busyRetries: busyResults.count,
                                   rawBusyResults: busyResults)
                }
            } catch {
                await barrier.operationFinished()
                return Attempt(outcome: (error as? DependencyError) == .cycle ? "cycle" : String(describing: error),
                               busyRetries: busyResults.count, rawBusyResults: busyResults)
            }
        }
    }

    @Test(arguments: Mode.allCases)
    func disjointAddsNeverLoseAnAcknowledgedEdge(mode: Mode) async throws {
        let fixture = try fixture(mode)
        defer { fixture.close() }
        for row in [task("A"), task("B"), task("C")] { try await fixture.repository.upsert(row) }
        async let first = attempt(fixture.stores[0], dependent: task("A"), prerequisite: "B",
                                  barrier: fixture.barrier)
        async let second = attempt(fixture.stores[1], dependent: task("A"), prerequisite: "C",
                                   barrier: fixture.barrier)
        let pair = await (first, second)
        let results = [pair.0, pair.1]
        let current = try #require(try await fixture.repository.fetch(id: "A"))
        let pending = try await fixture.queue.pending()
        print("DEPENDENCY disjoint \(mode.rawValue): \(results.map(\.outcome)); busy=\(results.map(\.rawBusyResults)); edges=\(current.dependencies)")
        #expect(results.allSatisfy { $0.outcome == "success" })
        #expect(Set(current.dependencies) == Set(["B", "C"]))
        #expect(pending.count == 2)
        #expect(pending.contains { $0.payload?.dependencies.count == 2 })
    }

    @Test(arguments: Mode.allCases)
    func reciprocalAddsNeverCommitACycle(mode: Mode) async throws {
        let fixture = try fixture(mode)
        defer { fixture.close() }
        for row in [task("A"), task("B")] { try await fixture.repository.upsert(row) }
        async let first = attempt(fixture.stores[0], dependent: task("A"), prerequisite: "B",
                                  barrier: fixture.barrier)
        async let second = attempt(fixture.stores[1], dependent: task("B"), prerequisite: "A",
                                   barrier: fixture.barrier)
        let pair = await (first, second)
        let results = [pair.0, pair.1]
        let a = try #require(try await fixture.repository.fetch(id: "A"))
        let b = try #require(try await fixture.repository.fetch(id: "B"))
        let pending = try await fixture.queue.pending()
        print("DEPENDENCY reciprocal \(mode.rawValue): \(results.map(\.outcome)); busy=\(results.map(\.rawBusyResults)); A=\(a.dependencies), B=\(b.dependencies)")
        #expect(results.filter { $0.outcome == "success" }.count == 1)
        #expect(results.filter { $0.outcome == "cycle" }.count == 1)
        #expect(!(a.dependencies.contains("B") && b.dependencies.contains("A")))
        #expect(pending.count == 1)
    }
}
