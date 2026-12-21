import Foundation
import GSDModel
@testable import GSDStore

/// Holds two already-read real GRDB snapshots, then lets one entire action finish
/// before returning the second snapshot. This deterministically exposes stale reads.
actor DependencyReadBarrier {
    private var reads = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var closed = false

    func afterSnapshotRead() async {
        guard !closed else { return }
        reads += 1
        guard reads <= 2 else { return }
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 2 {
                waiting.removeFirst().resume()
            }
        }
    }

    func operationFinished() {
        closed = true
        let pending = waiting
        waiting.removeAll()
        for continuation in pending { continuation.resume() }
    }
}

/// Scheduling adapter only: every read and write delegates to the real GRDB repository.
final class DependencyReadBarrierRepository: TaskRepository {
    let base: GRDBTaskRepository
    let barrier: DependencyReadBarrier

    init(base: GRDBTaskRepository, barrier: DependencyReadBarrier) {
        self.base = base
        self.barrier = barrier
    }

    func upsert(_ task: GSDModel.Task) async throws { try await base.upsert(task) }
    func fetchAll() async throws -> [GSDModel.Task] {
        let snapshot = try await base.fetchAll()
        await barrier.afterSnapshotRead()
        return snapshot
    }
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

    func observeAll() -> AsyncThrowingStream<[GSDModel.Task], Error> { base.observeAll() }
}
