import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

struct RichContentPersistenceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let document = "{\"schemaVersion\":1,\"source\":\"שלום\",\"state\":{\"checked\":true}}"
    private func task(_ id: String = "rich-store") -> Task {
        Task(id: id, title: "Plan", description: "Readable reminder", urgent: false, important: true,
             createdAt: now, updatedAt: now, dueDate: now.addingTimeInterval(3600),
             notifyBefore: 30, notificationEnabled: true, richContent: document)
    }

    @Test func migrationPreservesExistingTaskNotesAndAddsAllThreeNullableColumns() async throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v10-dataset-generation")
        try await queue.write { db in
            try db.execute(sql: "INSERT INTO tasks (id,title,description,urgent,important,quadrant,createdAt,updatedAt) VALUES ('legacy','Keep me','Old notes',0,1,'not-urgent-important',100,100)")
        }
        let db = try AppDatabase(queue)
        let legacy = try #require(try await GRDBTaskRepository(db).fetch(id: "legacy"))
        #expect(legacy.description == "Old notes" && legacy.richContent == nil)
        let columns = try await queue.read { db in
            try ["tasks", "archivedTasks", "deletedTasks"].map { table in
                try db.columns(in: table).contains { $0.name == "richContent" }
            }
        }
        #expect(columns == [true, true, true])
    }

    @Test func exactContentSurvivesDiskReopenAndExplicitClear() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("gsd-rich-\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        do {
            let db = try AppDatabase(DatabaseQueue(path: url.path))
            try await GRDBTaskRepository(db).upsert(task())
        }
        let reopened = try AppDatabase(DatabaseQueue(path: url.path))
        let repo = GRDBTaskRepository(reopened)
        let restored = try #require(try await repo.fetch(id: "rich-store"))
        #expect(restored == task())
        var cleared = restored; cleared.richContent = ""
        try await repo.upsert(cleared)
        #expect(try await repo.fetch(id: restored.id)?.richContent == "")
    }

    @Test func trashRestoreAndArchiveRestorePreserveContent() async throws {
        let db = try AppDatabase.inMemory()
        let repo = GRDBTaskRepository(db), trash = GRDBTrashRepository(db), archive = GRDBArchiveRepository(db)
        let original = task()
        try await repo.upsert(original)
        try await trash.trash(original)
        #expect(try await trash.fetchAll().first?.richContent == document)
        let restored = try #require(try await trash.restore(id: original.id, queueing: {
            SyncQueueItem(id: "rich-restore", taskId: $0.id, operation: .create, timestamp: 0, payload: $0)
        }))
        try await archive.archive(restored)
        #expect(try await archive.fetchAll().first?.richContent == document)
        try await archive.restore(id: original.id)
        #expect(try await repo.fetch(id: original.id)?.richContent == document)
    }

    @Test func unreadRepairDoesNotReplaceAConcurrentClearOrResurrectRemovedRow() async throws {
        let db = try AppDatabase.inMemory(), repo = GRDBTaskRepository(db)
        var original = task(); original.richContent = nil
        try await repo.upsert(original)
        let expected = try #require(try await repo.fetch(id: original.id))
        var replacement = expected; replacement.richContent = document
        var cleared = expected; cleared.richContent = ""
        try await repo.upsert(cleared)
        #expect(try await repo.replaceIfUnchanged(replacement, expected: expected) == false)
        #expect(try await repo.fetch(id: original.id)?.richContent == "")
        try await repo.delete(id: original.id)
        #expect(try await repo.replaceIfUnchanged(replacement, expected: expected) == false)
        #expect(try await repo.fetch(id: original.id) == nil)
    }

    @Test func conditionalRepairComparesOpaqueDocumentBytesAsWellAsTaskEquality() async throws {
        let db = try AppDatabase.inMemory(), repo = GRDBTaskRepository(db)
        var original = task(); original.richContent = "{\"unknown\":\"é\"}"
        try await repo.upsert(original)
        let expected = try #require(try await repo.fetch(id: original.id))
        var concurrent = expected; concurrent.richContent = "{\"unknown\":\"e\u{301}\"}"
        #expect(expected == concurrent) // Swift strings compare canonical Unicode equivalence.
        try await repo.upsert(concurrent)
        var replacement = expected; replacement.focusRank = 1; replacement.focusDate = "2026-11-29"
        #expect(try await repo.replaceIfUnchanged(replacement, expected: expected) == false)
        let kept = try #require(try await repo.fetch(id: original.id)?.richContent)
        #expect(Array(kept.utf8) == Array(concurrent.richContent!.utf8))
    }

    @Test func libraryRepairKeepsPendingMetadataAndRejectsAConcurrentClear() async throws {
        let db = try AppDatabase.inMemory(), archive = GRDBArchiveRepository(db)
        let library = GRDBCloudLibraryRepository(db)
        var unread = task(); unread.richContent = nil
        try await archive.archive(unread, at: now)
        let captured = try #require(try await library.capture(owner: "owner", now: now).first)
        var clear = unread; clear.richContent = ""
        try await archive.archive(clear, at: now)
        #expect(try await library.backfillRichContent(document, expected: captured, owner: "owner") == nil)
        #expect(try await archive.fetchAll().first?.richContent == "")
        let refreshed = try #require(try await library.capture(owner: "owner", now: now).first)
        #expect(refreshed.pending)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        #expect(try decoder.decode(Task.self, from: Data(refreshed.item.payload.utf8)).richContent == "")
    }

    @Test @MainActor func saveQueuesTheMergedContentAndReschedulesItsCanonicalReminder() async throws {
        let db = try AppDatabase.inMemory(), reminders = RichContentReminderRecorder()
        let repo = GRDBTaskRepository(db), queue = GRDBSyncQueueRepository(db)
        let stamp = now.addingTimeInterval(60)
        let store = TaskStore(repository: repo, smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db), trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "rich-content-\(UUID().uuidString)")!, clock: { stamp },
            reminders: reminders, syncQueue: queue)
        let original = task()
        var concurrent = original; concurrent.urgent = true
        try await repo.upsert(concurrent)
        var edited = original
        edited.richContent = document + " "; edited.description = "Changed readable reminder"
        #expect(try await store.saveEdits(edited, openedAs: original))
        let stored = try #require(try await repo.fetch(id: original.id))
        #expect(stored.urgent && stored.richContent == edited.richContent)
        #expect(stored.dueDate == original.dueDate && stored.notifyBefore == original.notifyBefore)
        #expect(stored.updatedAt == stamp)
        #expect(try await queue.pending().last?.payload == stored)
        #expect(await reminders.last == stored)
    }
}

private actor RichContentReminderRecorder: ReminderScheduling {
    var last: GSDModel.Task?
    func schedule(_ task: GSDModel.Task) async { last = task }
    func cancel(taskID: String) async {}
    func cancelAll() async {}
    func requestAuthorizationIfNeeded() async -> Bool { true }
    func setBadge(_ count: Int) async {}
}
