import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

struct TaskPlannedDatePreservationTests {
    typealias F = PlannedDatePreservationFixture

    @Test(arguments: F.known)
    func unreadLiveUpsertRetainsKnownPlanning(presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence)
        let repo = GRDBTaskRepository(app)
        try await repo.upsert(current)
        var incoming = try F.unread(current)
        incoming.title = "Legacy title"
        try await repo.upsert(incoming)
        try F.expect(try await repo.fetch(id: current.id), incoming: incoming, planning: current)
    }

    @Test(arguments: F.known)
    func unreadCASReplacementRetainsKnownPlanning(presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence)
        let repo = GRDBTaskRepository(app)
        try await repo.upsert(current)
        let fetched = try await repo.fetch(id: current.id)
        let expected = try #require(fetched)
        var incoming = try F.unread(expected)
        incoming.title = "CAS title"
        #expect(try await repo.replaceIfUnchanged(incoming, expected: expected))
        try F.expect(try await repo.fetch(id: current.id), incoming: incoming, planning: expected)
    }

    @Test(arguments: F.Atomic.allCases, F.known)
    func unreadAtomicParentAndOutboxRetainPlanning(kind: F.Atomic, presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence)
        let repo = GRDBTaskRepository(app), queue = GRDBSyncQueueRepository(app)
        try await repo.upsert(current)
        let incoming = try F.unread(current)
        let result: GSDModel.Task?
        switch kind {
        case .single:
            result = try await repo.mutateTaskAndEnqueue(
                id: current.id, includingTaskGraph: false, queue: queue,
                transform: { _, _ in incoming },
                makeQueueItem: { task, _ in F.item(task) }
            )?.task
        case .successor:
            let successor = F.task(.unread, id: "new-successor", title: "Successor")
            result = try await repo.mutateTaskAndInsertSuccessor(
                id: current.id, queue: queue,
                transform: { _ in (task: incoming, successor: successor) },
                makeQueueItem: { task, operation, _ in F.item(task, operation: operation, id: "q-" + task.id) }
            )?.task
            try F.expect(try await repo.fetch(id: successor.id), incoming: successor, planning: successor)
        }
        try F.expect(result, incoming: incoming, planning: current)
        try F.expect(try await repo.fetch(id: current.id), incoming: incoming, planning: current)
        let items = try await queue.all()
        let payload = items.first { $0.taskId == current.id }?.payload
        try F.expect(payload, incoming: incoming, planning: current)
        let generationsMatch = items.allSatisfy { $0.serverDatasetGeneration == "generation-planning" }
        #expect(generationsMatch)
    }

    @Test(arguments: F.Move.allCases, F.known)
    func unreadExplicitMoveRetainsCurrentLivePlanning(kind: F.Move, presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence)
        try await F.seed(current, at: .live, in: app)
        var incoming = try F.unread(current)
        incoming.title = "Old snapshot moved"
        switch kind {
        case .archive: try await GRDBArchiveRepository(app).archive(incoming, at: F.moveStamp)
        case .trash: try await GRDBTrashRepository(app).trash(incoming, at: F.moveStamp)
        }
        let place: F.Place = kind == .archive ? .archive : .trash
        try F.expect(try await F.fetch(place, in: app), incoming: incoming, planning: current)
        #expect(try await F.fetch(.live, in: app) == nil)
    }

    @Test(arguments: F.Move.allCases, F.known)
    func unreadMoveRetainsExistingDestinationPlanning(kind: F.Move, presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence)
        let place: F.Place = kind == .archive ? .archive : .trash
        try await F.seed(current, at: place, in: app)
        var incoming = try F.unread(current)
        incoming.title = "Repeated legacy import"
        switch kind {
        case .archive: try await GRDBArchiveRepository(app).archive(incoming, at: F.moveStamp)
        case .trash: try await GRDBTrashRepository(app).trash(incoming, at: F.moveStamp)
        }
        try F.expect(try await F.fetch(place, in: app), incoming: incoming, planning: current)
    }

    @Test(arguments: F.Move.allCases, F.known)
    func unreadRecoveryDoesNotEraseKnownLivePlanning(kind: F.Move, presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence, title: "Live planning")
        let source = F.task(.unread, title: "Recovery payload")
        try await F.seed(source, at: kind == .archive ? .archive : .trash, in: app)
        try await F.seed(current, at: .live, in: app)
        switch kind {
        case .archive:
            try await GRDBArchiveRepository(app).restore(id: source.id)
        case .trash:
            let restored = try await GRDBTrashRepository(app).restore(id: source.id, queueing: { F.item($0, operation: .create) })
            try F.expect(restored, incoming: source, planning: current)
            let items = try await GRDBSyncQueueRepository(app).all()
            try F.expect(items.first?.payload, incoming: source, planning: current)
        }
        try F.expect(try await F.fetch(.live, in: app), incoming: source, planning: current)
        #expect(try await F.fetch(kind == .archive ? .archive : .trash, in: app) == nil)
    }

    @Test(arguments: F.Place.allCases)
    func unreadResurrectionRetainsCurrentPlanning(source: F.Place) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: source, in: app)
        var incoming = try F.unread(current)
        incoming.title = "Remote legacy title"
        try await GRDBTombstoneRepository(app).resurrect(incoming)
        try F.expect(try await F.fetch(.live, in: app), incoming: incoming, planning: current)
        #expect(try await F.fetch(.archive, in: app) == nil)
        #expect(try await F.fetch(.trash, in: app) == nil)
    }

    @Test(arguments: F.known)
    func guardedResurrectionCarriesCurrentPlanningIntoOutbox(presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(presence)
        try await F.seed(current, at: .trash, in: app)
        var incoming = try F.unread(current)
        incoming.title = "Guarded legacy title"
        #expect(try await GRDBTombstoneRepository(app).resurrectFromTrash(incoming, queueing: F.item(incoming)))
        try F.expect(try await F.fetch(.live, in: app), incoming: incoming, planning: current)
        let items = try await GRDBSyncQueueRepository(app).all()
        try F.expect(items.first?.payload, incoming: incoming, planning: current)
        #expect(items.first?.timestamp == F.item(incoming).timestamp)
        #expect(items.first?.serverDatasetGeneration == "generation-planning")
    }

    @Test(arguments: F.known)
    func representedUpsertRemainsAuthoritative(presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        var previous = F.task(.value)
        previous.plannedDate = F.planned.addingTimeInterval(900)
        try await repo.upsert(previous)
        let incoming = F.task(presence, title: "Represented write")
        try await repo.upsert(incoming)
        try F.expect(try await repo.fetch(id: incoming.id), incoming: incoming, planning: incoming)
    }

    @Test(arguments: [false, true])
    func newUnreadAndExplicitWholeDatasetReplaceRemainUnread(queued: Bool) async throws {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let incoming = F.task(.unread)
        try await repo.upsert(incoming)
        try F.expect(try await repo.fetch(id: incoming.id), incoming: incoming, planning: incoming)
        try await repo.upsert(F.task(.value))
        if queued {
            try await repo.replaceAll([incoming], queueing: [F.item(incoming)], sparing: [], deletingLeftOut: { id in
                SyncQueueItem(id: "delete-" + id, taskId: id, operation: .delete, timestamp: 99)
            })
        } else {
            try await repo.replaceAll([incoming])
        }
        try F.expect(try await repo.fetch(id: incoming.id), incoming: incoming, planning: incoming)
    }

    @Test(arguments: F.Move.allCases)
    func representedRecoveryRoundTripRetainsAllFields(kind: F.Move) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: .live, in: app)
        switch kind {
        case .archive:
            let archive = GRDBArchiveRepository(app)
            let queue = GRDBSyncQueueRepository(app)
            _ = try await archive.archiveLiveTaskAndEnqueue(
                id: current.id, queue: queue,
                makeArchive: { task, _ in (archivedAt: F.moveStamp, item: F.item(task, operation: .delete)) })
            _ = try await archive.restoreArchivedTaskAndEnqueue(
                id: current.id, queue: queue, transform: { $0 },
                makeQueueItem: { task, _ in F.item(task, id: "restored-planning") })
        case .trash:
            let trash = GRDBTrashRepository(app)
            let deleted = SyncQueueItem(id: "deleted", taskId: current.id, operation: .delete, timestamp: 99)
            try await trash.trash(current, at: F.moveStamp, queueing: deleted)
            _ = try await trash.restore(id: current.id, queueing: { F.item($0, operation: .create) })
        }
        try F.expect(try await F.fetch(.live, in: app), incoming: current, planning: current)
    }
}

import Dispatch

extension TaskPlannedDatePreservationTests {
    @Test(arguments: F.Move.allCases)
    func knownLiveClearStopsMoveFallbackToRecoveryDate(kind: F.Move) async throws {
        let app = try AppDatabase.inMemory(), live = F.task(.clear)
        let recovery = F.task(.value, title: "Recovery")
        try await F.seed(live, at: .live, in: app)
        try await F.seed(recovery, at: kind == .archive ? .archive : .trash, in: app)
        let incoming = F.task(.unread, title: "Legacy move")
        switch kind {
        case .archive: try await GRDBArchiveRepository(app).archive(incoming, at: F.moveStamp)
        case .trash: try await GRDBTrashRepository(app).trash(incoming, at: F.moveStamp)
        }
        try F.expect(try await F.fetch(kind == .archive ? .archive : .trash, in: app),
                     incoming: incoming, planning: live)
        let stamps = kind == .archive
            ? try await GRDBArchiveRepository(app).fetchAllStamped()
            : try await GRDBTrashRepository(app).fetchAllStamped()
        #expect(stamps.first?.stampedAt == F.moveStamp)
    }

    @Test(arguments: [0, 1, 2])
    func resurrectionUsesLiveThenTrashThenArchiveWithoutSkippingClear(mode: Int) async throws {
        let app = try AppDatabase.inMemory()
        let clear = F.task(.clear), value = F.task(.value), unread = F.task(.unread)
        if mode == 0 { try await F.seed(clear, at: .live, in: app) }
        try await F.seed(mode == 1 ? clear : (mode == 0 ? value : unread), at: .trash, in: app)
        try await F.seed(value, at: .archive, in: app)
        let incoming = F.task(.unread, title: "Resurrected")
        try await GRDBTombstoneRepository(app).resurrect(incoming)
        try F.expect(try await F.fetch(.live, in: app), incoming: incoming,
                     planning: mode == 2 ? value : clear)
    }

    @Test(arguments: F.Place.allCases)
    func nonnullLegacyColumnRemainsKnownWhenItsFlagIsFalse(source: F.Place) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: source, in: app)
        try await app.writer.write { db in
            try db.execute(sql: "UPDATE \(source.rawValue) SET plannedDateKnown = 0 WHERE id = ?",
                           arguments: [current.id])
        }
        let incoming = F.task(.unread)
        try await GRDBTombstoneRepository(app).resurrect(incoming)
        try F.expect(try await F.fetch(.live, in: app), incoming: incoming, planning: current)
    }

    @Test func upsertPreservationUsesExactSQLIDInsteadOfCanonicalStringEquality() async throws {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let current = F.task(.value, id: "caf\u{e9}")
        let incoming = F.task(.unread, id: "cafe\u{301}")
        #expect(current.id == incoming.id)
        #expect(!current.id.utf8.elementsEqual(incoming.id.utf8))
        try await repo.upsert(current)
        try await repo.upsert(incoming)
        #expect(try await repo.fetchAll().count == 2)
        try F.expect(try await repo.fetch(id: incoming.id), incoming: incoming, planning: incoming)
        try F.expect(try await repo.fetch(id: current.id), incoming: current, planning: current)
    }

    @Test func planningLookupDoesNotDecodeTheReplacedRowsEmbeddedCollections() async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: .live, in: app)
        try await app.writer.write { db in
            try db.execute(sql: "UPDATE tasks SET tags = 'not-json', timeEntries = 'not-json' WHERE id = ?",
                           arguments: [current.id])
        }
        let incoming = F.task(.unread, title: "Valid replacement")
        try await GRDBTaskRepository(app).upsert(incoming)
        try F.expect(try await F.fetch(.live, in: app), incoming: incoming, planning: current)
    }

    @Test func staleCASCannotOverrideAnAcknowledgedKnownClear() async throws {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let original = F.task(.value)
        try await repo.upsert(original)
        let captured = try await repo.fetch(id: original.id)
        let expected = try #require(captured)
        let clear = F.task(.clear, title: "Acknowledged edit")
        try await repo.upsert(clear)
        let before = try await F.snapshot(app)
        let incoming = try F.unread(expected)
        #expect(try await !repo.replaceIfUnchanged(incoming, expected: expected))
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: F.known)
    func queuedTrashPreservesPlanningAndDoesNotRenewRepeatedRecovery(presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), trash = GRDBTrashRepository(app)
        let live = F.task(.unread, title: "Current live fields")
        let recovery = F.task(presence, title: "Older recovery fields")
        try await F.seed(live, at: .live, in: app)
        try await F.seed(recovery, at: .trash, in: app)
        try await trash.trash(live, at: F.moveStamp, queueing: F.item(live, operation: .delete, id: "delete-first"))
        try F.expect(try await F.fetch(.trash, in: app), incoming: live, planning: recovery)
        let before = try await F.recoveryBytes(.trash, in: app)
        try await trash.trash(F.task(.value), at: F.moveStamp.addingTimeInterval(900),
                              queueing: F.item(live, operation: .delete, id: "delete-second"))
        #expect(try await F.recoveryBytes(.trash, in: app) == before)
    }

    @Test(arguments: F.Atomic.allCases, [false, true])
    func boundAtomicQueueOrParentFailureRollsBackResolvedPlanning(kind: F.Atomic, failQueue: Bool) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        let repo = GRDBTaskRepository(app), queue = GRDBSyncQueueRepository(app)
        try await repo.upsert(current)
        try await queue.enqueue(F.item(F.task(.clear, id: "unrelated"), id: "retained-other"))
        try await app.writer.write { db in
            let statement = failQueue
                ? "BEFORE INSERT ON syncQueue WHEN NEW.taskId = 'planning-row'"
                : "BEFORE UPDATE ON tasks WHEN NEW.id = 'planning-row'"
            try db.execute(sql: "CREATE TRIGGER reject_planning \(statement) BEGIN SELECT RAISE(ABORT, 'planned rollback'); END")
        }
        let before = try await F.snapshot(app), incoming = F.task(.unread, title: "Must roll back")
        await #expect(throws: DatabaseError.self) {
            switch kind {
            case .single:
                _ = try await repo.mutateTaskAndEnqueue(id: current.id, includingTaskGraph: false,
                    queue: queue, transform: { _, _ in incoming }, makeQueueItem: { task, _ in F.item(task) })
            case .successor:
                _ = try await repo.mutateTaskAndInsertSuccessor(id: current.id, queue: queue,
                    transform: { _ in (incoming, F.task(.unread, id: "child-new")) },
                    makeQueueItem: { task, operation, _ in F.item(task, operation: operation, id: "q-" + task.id) })
            }
        }
        #expect(try await F.snapshot(app) == before)
    }

    @Test func successorCollisionRollsBackResolvedParentAndBothOutboxes() async throws {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let current = F.task(.value), child = F.task(.clear, id: "existing-child")
        try await repo.upsert(current)
        try await repo.upsert(child)
        let before = try await F.snapshot(app), queue = GRDBSyncQueueRepository(app)
        await #expect(throws: DatabaseError.self) {
            _ = try await repo.mutateTaskAndInsertSuccessor(id: current.id, queue: queue,
                transform: { _ in (F.task(.unread), child) },
                makeQueueItem: { task, operation, _ in F.item(task, operation: operation, id: "q-" + task.id) })
        }
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: F.Move.allCases)
    func failedExplicitMoveRollsBackPreservedPlanningAndPlacement(kind: F.Move) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: .live, in: app)
        try await app.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER reject_move BEFORE DELETE ON tasks
                BEGIN SELECT RAISE(ABORT, 'planned move rollback'); END
                """)
        }
        let before = try await F.snapshot(app), incoming = F.task(.unread)
        await #expect(throws: DatabaseError.self) {
            switch kind {
            case .archive: try await GRDBArchiveRepository(app).archive(incoming, at: F.moveStamp)
            case .trash: try await GRDBTrashRepository(app).trash(incoming, at: F.moveStamp)
            }
        }
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: [false, true])
    func guardedResurrectionStillRefusesChangedStampOrPendingDelete(pendingDelete: Bool) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: .trash, in: app)
        var incoming = F.task(.unread)
        if pendingDelete {
            try await GRDBSyncQueueRepository(app).enqueue(F.item(current, operation: .delete))
        } else {
            incoming.updatedAt = current.updatedAt.addingTimeInterval(1)
        }
        let before = try await F.snapshot(app)
        #expect(try await !GRDBTombstoneRepository(app).resurrectFromTrash(incoming, queueing: F.item(incoming, id: "new-queue")))
        #expect(try await F.snapshot(app) == before)
    }

    @Test func guardedRepairPreservesEveryOriginalQueueEnvelopeField() async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.clear)
        try await F.seed(current, at: .trash, in: app)
        let incoming = F.task(.unread)
        let item = SyncQueueItem(id: "retained-envelope", taskId: current.id, operation: .create,
            timestamp: 123, retryCount: 4, payload: incoming, status: .failed,
            lastError: "Original e\u{301}", lastAttemptAt: 456, failedAt: 789,
            serverDatasetGeneration: "opaque-generation")
        #expect(try await GRDBTombstoneRepository(app).resurrectFromTrash(incoming, queueing: item))
        var expected = item
        var payload = incoming
        payload.plannedDate = nil
        expected.payload = payload
        let items = try await GRDBSyncQueueRepository(app).all()
        #expect(items == [expected])
    }

    @Test func unreadWriteAfterAcknowledgedCompetingEditKeepsItsPlanning() async throws {
        let app = try AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let original = F.task(.value), clear = F.task(.clear, title: "Competing current edit")
        try await repo.upsert(original)
        let incoming = F.task(.unread, title: "Legacy caller")
        let entered = AsyncStream<Void>.makeStream(), started = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal(); entered.continuation.finish(); started.continuation.finish() }
        let competing = _Concurrency.Task {
            try await app.writer.write { db in
                try TaskRecord(clear).update(db)
                entered.continuation.yield(())
                guard release.wait(timeout: .now() + 2) == .success else { throw F.GateFailure.timeout }
            }
        }
        var ready = entered.stream.makeAsyncIterator()
        let enteredValue = await ready.next()
        #expect(enteredValue != nil)
        let legacy = _Concurrency.Task {
            started.continuation.yield(())
            try await repo.upsert(incoming)
        }
        var admitted = started.stream.makeAsyncIterator()
        let startedValue = await admitted.next()
        #expect(startedValue != nil)
        release.signal()
        try await competing.value
        try await legacy.value
        try F.expect(try await repo.fetch(id: original.id), incoming: incoming, planning: clear)
    }
}
