import Foundation
import XCTest
import GRDB
import GSDModel
import GSDStore
@testable import GSDHanlinAgent

@MainActor
final class GSDWorkspaceReceiptTests: XCTestCase {
    private func fixture() throws -> (TaskStore, GRDBTaskRepository, GRDBSyncQueueRepository) {
        let database = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(database)
        let queue = GRDBSyncQueueRepository(database)
        let store = TaskStore(repository: repository,
                              smartViewRepository: GRDBSmartViewRepository(database),
                              archiveRepository: GRDBArchiveRepository(database),
                              trashRepository: GRDBTrashRepository(database),
                              syncQueue: queue)
        return (store, repository, queue)
    }

    private func storedTask(_ id: String, in repository: GRDBTaskRepository) async throws -> GSDModel.Task {
        let value = try await repository.fetch(id: id)
        return try XCTUnwrap(value)
    }

    func testPlannedDateAdapterReturnsCommittedReceiptAndUndoKeepsUnrelatedEdit() async throws {
        let (store, repository, queue) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var original = GSDModel.Task(id: "planned-original", title: "תכנון מקורי",
            urgent: false, important: true, createdAt: now, updatedAt: now)
        original.description = "Original document context"
        original.dueDate = now.addingTimeInterval(86_400)
        try await store.create(original)
        let commands = GSDTaskWorkspaceMutations(store: store)
        let planned = now.addingTimeInterval(3_600)
        let result = try await commands.setPlannedDate(id: original.id, date: planned)
        let receipt = try XCTUnwrap(result)
        XCTAssertEqual(receipt.taskID, original.id)
        XCTAssertNil(receipt.before.plannedDate)
        XCTAssertEqual(receipt.after.plannedDate, planned)
        XCTAssertEqual(receipt.after.dueDate, original.dueDate)
        XCTAssertEqual(receipt.changedFields, [.plannedDate])
        let writes = try await queue.pending()
        XCTAssertTrue(writes.contains { $0.taskId == original.id && $0.payload?.plannedDate == planned })

        var edited = try await storedTask(original.id, in: repository)
        edited.description = "שינוי מקביל שנשמר"
        try await repository.upsert(edited)
        let restored = try await store.undo(receipt)
        XCTAssertTrue(restored)
        let persisted = try await storedTask(original.id, in: repository)
        XCTAssertNil(persisted.plannedDate)
        XCTAssertEqual(persisted.description, edited.description)
        XCTAssertEqual(persisted.dueDate, original.dueDate)
        let beforeNoop = try await queue.pending()
        let noop = try await commands.setPlannedDate(id: original.id, date: nil)
        XCTAssertNil(noop)
        let afterNoop = try await queue.pending()
        XCTAssertEqual(afterNoop.count, beforeNoop.count)
    }

    func testDueClearAdapterReturnsNotificationChangeInTheSameReceipt() async throws {
        let (store, repository, _) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var original = GSDModel.Task(id: "due-original", title: "Reminder",
            urgent: false, important: true, createdAt: now, updatedAt: now)
        original.dueDate = now.addingTimeInterval(86_400)
        original.notificationEnabled = true
        try await store.create(original)
        let commands = GSDTaskWorkspaceMutations(store: store)
        let result = try await commands.setDueDate(id: original.id, date: nil)
        let receipt = try XCTUnwrap(result)
        XCTAssertNil(receipt.after.dueDate)
        XCTAssertFalse(receipt.after.notificationEnabled)
        XCTAssertTrue(receipt.changedFields.contains(.dueDate))
        XCTAssertTrue(receipt.changedFields.contains(.notificationEnabled))
        let restored = try await store.undo(receipt)
        XCTAssertTrue(restored)
        let persisted = try await storedTask(original.id, in: repository)
        XCTAssertEqual(persisted.dueDate, original.dueDate)
        XCTAssertTrue(persisted.notificationEnabled)
    }
}
