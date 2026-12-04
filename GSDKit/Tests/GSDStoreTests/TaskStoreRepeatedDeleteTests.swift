import Foundation
import Testing
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreRepeatedDeleteTests {
    private let firstDeletion = Date(timeIntervalSince1970: 1_700_000_120)

    private func latestVersion(of stale: GSDModel.Task) -> GSDModel.Task {
        var latest = stale
        latest.title = "כותרת עדכנית לשחזור"
        latest.description = "Current recovery notes\nسطر محفوظ"
        latest.updatedAt = firstDeletion.addingTimeInterval(-10)
        latest.subtasks = [Subtask(id: "latest-child", title: "Preserved child", completed: true)]
        latest.tags = ["latest", "retain"]
        latest.dependencies = ["latest-prerequisite"]
        latest.savedAt = firstDeletion.addingTimeInterval(-60)
        latest.focusDate = "2023-11-14"
        latest.focusRank = 2
        latest.timeEntries = [
            TimeEntry(id: "latest-time", startedAt: firstDeletion.addingTimeInterval(-300),
                      endedAt: firstDeletion.addingTimeInterval(-120), notes: "זמן שנשמר")
        ]
        latest.richContent = "{\"state\":{\"answer\":\"תוכן עדכני\",\"checked\":true},\"text\":\"Preserve exactly\"}"
        return latest
    }

    private func rawTrash(_ fixture: SavedAtomicFixture, id: String) async throws -> String? {
        try await fixture.databases[0].writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM deletedTasks WHERE id = ?", arguments: [id])?.description
        }
    }

    @Test(arguments: SavedWriterMode.allCases)
    func repeatedStaleDeletePreservesTheRecoveryCopyAndRestore(_ mode: SavedWriterMode) async throws {
        let clock = SavedClockCounter()
        let first = firstDeletion
        let fixture = try SavedAtomicFixture.make(mode, clock: {
            first.addingTimeInterval(Double(clock.next() - 1) * 86_400)
        })
        defer { fixture.close() }
        let stale = SavedAtomicFixture.task()
        let latest = latestVersion(of: stale)
        try await fixture.repository.upsert(latest)
        let expected = try #require(try await fixture.repository.fetch(id: latest.id))
        try await fixture.queue.enqueue(SavedAtomicFixture.binding(latest))
        var callbacks = 0
        for store in fixture.stores { store.onMutation = { callbacks += 1 } }

        // Both UI callers held the old task. The first delete already preserves
        // the current live row; a later stale delete must not replace that recovery copy.
        try await fixture.stores[0].delete(stale)
        let firstTrash = try #require(try await fixture.stores[0].trashedTasks().first)
        let firstRaw = try #require(try await rawTrash(fixture, id: stale.id))
        #expect(firstTrash.task == expected)
        try await fixture.stores[1].delete(stale)

        let repeated = try #require(try await fixture.stores[1].trashedTasks().first)
        let rows = try await fixture.queue.all()
        print("TRASH repeat \(mode): title=\(repeated.task.title), retainedStamp=\(repeated.stampedAt == firstTrash.stampedAt)")
        #expect(try await rawTrash(fixture, id: stale.id) == firstRaw)
        #expect(repeated.task == expected)
        #expect(repeated.stampedAt == firstTrash.stampedAt)
        #expect(repeated.task.richContent?.utf8.elementsEqual(expected.richContent!.utf8) == true)
        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        // This patch preserves the original queue and postcommit behavior of
        // each acknowledged delete. It does not deduplicate tombstones.
        #expect(rows.count == 2 && rows.allSatisfy { $0.operation == .delete && $0.payload == nil })
        #expect(rows.allSatisfy { $0.serverDatasetGeneration == "saved-generation" })
        #expect(rows.map(\.timestamp).sorted() == [
            Int(first.timeIntervalSince1970 * 1000),
            Int(first.addingTimeInterval(86_400).timeIntervalSince1970 * 1000)
        ])
        #expect(clock.count == 2 && callbacks == 2)
        #expect(fixture.reminders.flatMap(\.scheduleCancelCalls) == [
            .cancel(stale.id), .cancel(stale.id)
        ])

        try await fixture.stores[1].restoreFromTrash(id: stale.id)
        let restored = try #require(try await fixture.repository.fetch(id: stale.id))
        #expect(restored == expected)
        #expect(restored.richContent?.utf8.elementsEqual(expected.richContent!.utf8) == true)
        #expect(try await fixture.stores[1].trashedTasks().isEmpty)
        let restoredQueue = try await fixture.queue.all()
        #expect(restoredQueue.count == 1 && restoredQueue.first?.operation == .create)
        #expect(restoredQueue.first?.payload == expected)
        #expect(restoredQueue.first?.serverDatasetGeneration == "saved-generation")
        #expect(callbacks == 3)
    }

    @Test func repeatedDeleteDoesNotRenewTheRetentionWindow() async throws {
        let clock = SavedClockCounter()
        let first = firstDeletion
        let fixture = try SavedAtomicFixture.make(clock: {
            let day = switch clock.next() { case 1: 0; case 2: 29; default: 31 }
            return first.addingTimeInterval(Double(day) * 86_400)
        })
        defer { fixture.close() }
        let task = SavedAtomicFixture.task()
        try await fixture.repository.upsert(task)
        try await fixture.stores[0].delete(task)
        try await fixture.stores[1].delete(task)

        let deletedAt = try #require(try await fixture.stores[0].trashedTasks().first).stampedAt
        let purged = try await fixture.stores[0].runTrashRetentionSweep()
        print("TRASH retention: deletedAt=\(deletedAt.timeIntervalSince1970), purged=\(purged)")
        #expect(deletedAt == first)
        #expect(purged == 1)
        #expect(try await fixture.stores[0].trashedTasks().isEmpty)
        #expect(clock.count == 3)
        #expect(try await fixture.queue.all().count == 2)
    }

    @Test func aLiveRowStillWinsOverAnExistingRecoveryCopy() async throws {
        let first = firstDeletion
        let fixture = try SavedAtomicFixture.make(clock: { first })
        defer { fixture.close() }
        let stale = SavedAtomicFixture.task()
        let latest = latestVersion(of: stale)
        try await GRDBTrashRepository(fixture.databases[0]).trash(stale, at: first.addingTimeInterval(-86_400))
        try await fixture.repository.upsert(latest)
        let expected = try #require(try await fixture.repository.fetch(id: latest.id))

        try await fixture.stores[0].delete(stale)

        let trashed = try #require(try await fixture.stores[0].trashedTasks().first)
        #expect(trashed.task == expected)
        #expect(trashed.stampedAt == first)
        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        #expect(try await fixture.queue.all().map(\.operation) == [.delete])
    }

    @Test func anAbsentLiveAndRecoveryRowKeepsTheOriginalCallerFallback() async throws {
        let first = firstDeletion
        let fixture = try SavedAtomicFixture.make(clock: { first })
        defer { fixture.close() }
        let caller = SavedAtomicFixture.task(saved: true)
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        try await fixture.stores[0].delete(caller)

        let trashed = try #require(try await fixture.stores[0].trashedTasks().first)
        #expect(trashed.task == caller)
        #expect(trashed.stampedAt == first)
        #expect(try await fixture.repository.fetch(id: caller.id) == nil)
        let rows = try await fixture.queue.all()
        #expect(rows.count == 1 && rows.first?.operation == .delete)
        #expect(rows.first?.serverDatasetGeneration == nil)
        #expect(callbacks == 1)
        #expect(fixture.reminders[0].scheduleCancelCalls == [.cancel(caller.id)])
    }

    enum RefusedWrite: String, CaseIterable, Sendable { case insert = "INSERT", clear = "DELETE" }

    @Test(arguments: RefusedWrite.allCases)
    func aFailedRepeatedDeleteKeepsRecoveryAndQueueWithoutPostcommitEffects(_ refused: RefusedWrite) async throws {
        let fixture = try SavedAtomicFixture.make()
        defer { fixture.close() }
        let stale = SavedAtomicFixture.task()
        let latest = latestVersion(of: stale)
        try await fixture.repository.upsert(latest)
        try await fixture.queue.enqueue(SavedAtomicFixture.binding(latest))
        try await fixture.stores[0].delete(stale)
        // A queued write makes the original clear-writes branch reach the DELETE trigger.
        try await fixture.queue.enqueue(SavedAtomicFixture.binding(latest, id: "late-write"))
        let beforeRow = try await rawTrash(fixture, id: stale.id)
        let beforeQueue = try await fixture.queue.all()
        let beforeReminders = fixture.reminders[0].scheduleCancelCalls
        try await fixture.databases[0].writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_repeated_delete BEFORE \(refused.rawValue) ON syncQueue BEGIN SELECT RAISE(ABORT, 'synthetic repeat delete failure'); END")
        }
        var callbacks = 0
        fixture.stores[0].onMutation = { callbacks += 1 }

        await #expect(throws: TaskStoreError.deleteNotRecorded) {
            try await fixture.stores[0].delete(stale)
        }

        #expect(try await rawTrash(fixture, id: stale.id) == beforeRow)
        #expect(try await fixture.queue.all() == beforeQueue)
        #expect(try await fixture.repository.fetch(id: stale.id) == nil)
        #expect(callbacks == 0)
        #expect(fixture.reminders[0].scheduleCancelCalls == beforeReminders)
    }
}
