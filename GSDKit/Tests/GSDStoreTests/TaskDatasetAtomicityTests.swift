import Foundation
import GRDB
import Synchronization
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct TaskDatasetAtomicityTests {
    typealias F = PlannedDatePreservationFixture
    enum Table: String, CaseIterable, Sendable {
        case tasks, archivedTasks, deletedTasks, smartViews, syncQueue
    }
    enum Mode: CaseIterable, Sendable {
        case replace, merge
        var value: TaskStore.ImportMode { self == .replace ? .replace : .merge }
    }
    final class Calls { var count = 0 }
    final class IDs: Sendable {
        let value = Mutex(0)
        func next() -> String { value.withLock { $0 += 1; return "merged-\($0)" } }
    }
    actor Reminders: ReminderScheduling {
        let app: AppDatabase
        var events: [String] = []
        var emptyAtCancellation = false
        init(_ app: AppDatabase) { self.app = app }
        func schedule(_ task: GSDModel.Task) { events.append("schedule:" + task.id) }
        func cancel(taskID: String) { events.append("cancel:" + taskID) }
        func cancelAll() async {
            emptyAtCancellation = (try? await app.writer.read { db in
                try TaskRecord.fetchCount(db) == 0 && ArchivedTaskRecord.fetchCount(db) == 0
                    && DeletedTaskRecord.fetchCount(db) == 0 && SmartViewRecord.fetchCount(db) == 0
                    && SyncQueueRecord.fetchCount(db) == 0
            }) == true
            events.append("cancelAll")
        }
        func requestAuthorizationIfNeeded() -> Bool { false }
        func setBadge(_ count: Int) { events.append("badge:\(count)") }
    }
    struct Fixture {
        let app: AppDatabase
        let repo: GRDBTaskRepository
        let archive: GRDBArchiveRepository
        let trash: GRDBTrashRepository
        let views: GRDBSmartViewRepository
        let queue: GRDBSyncQueueRepository
        let store: TaskStore
        let defaults: UserDefaults
        let suite: String
        let calls: Calls
        let reminders: Reminders
    }

    private func fixture(database: AppDatabase? = nil, mismatched: Table? = nil, other: AppDatabase? = nil) async throws -> Fixture {
        let app = try database ?? AppDatabase.inMemory(), repo = GRDBTaskRepository(app)
        let archive = GRDBArchiveRepository(app), trash = GRDBTrashRepository(app)
        let views = GRDBSmartViewRepository(app), queue = GRDBSyncQueueRepository(app)
        let suite = "dataset-atomic-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let ids = IDs(), calls = Calls(), reminders = Reminders(app)
        let store = TaskStore(repository: repo,
            smartViewRepository: mismatched == .smartViews ? GRDBSmartViewRepository(other!) : views,
            archiveRepository: mismatched == .archivedTasks ? GRDBArchiveRepository(other!) : archive,
            trashRepository: mismatched == .deletedTasks ? GRDBTrashRepository(other!) : trash,
            defaults: defaults, feedbackDefaults: defaults,
            clock: { F.moveStamp }, newID: { ids.next() }, reminders: reminders,
            syncQueue: mismatched == .syncQueue ? GRDBSyncQueueRepository(other!) : queue)
        let old = F.task(.value, id: "old-live")
        try await repo.upsert(old)
        try await archive.archive(F.task(.clear, id: "old-archive"), at: F.stamp)
        try await trash.trash(F.task(.unread, id: "old-trash"), at: F.stamp)
        try await views.upsert(SmartView(id: "old-view", name: "Original view", icon: "star",
                                         criteria: FilterCriteria(), isBuiltIn: false),
                               createdAt: F.stamp, updatedAt: F.stamp)
        try await queue.enqueue(SyncQueueItem(id: "old-queue", taskId: old.id, operation: .update,
            timestamp: 1_700_000_000_125, retryCount: 2, payload: old, lastError: "retained",
            serverDatasetGeneration: "original-account-generation"))
        defaults.set("dark", forKey: "appTheme")
        defaults.set(true, forKey: "hasOnboarded")
        store.pin("old-view")
        store.onMutation = { calls.count += 1 }
        return Fixture(app: app, repo: repo, archive: archive, trash: trash, views: views,
                       queue: queue, store: store, defaults: defaults, suite: suite,
                       calls: calls, reminders: reminders)
    }

    private func backup(companions: Bool = true, empty: Bool = false) throws -> Data {
        let tasks = [F.task(.value, id: "import-a"), F.task(.clear, id: "import-b")]
        let archived = ["archive-a", "archive-b"].map {
            ArchivedTask(task: F.task(.value, id: $0), stampedAt: F.stamp)
        }
        let deleted = ["trash-a", "trash-b"].map {
            ArchivedTask(task: F.task(.unread, id: $0), stampedAt: F.stamp, stampKey: .deletedAt)
        }
        let views = ["view-a", "view-b"].map {
            SmartViewWire(id: $0, name: "Imported " + $0, criteria: FilterCriteria(),
                          createdAt: F.stamp, updatedAt: F.stamp)
        }
        return try TaskExport.encode(TaskExport(tasks: tasks, exportedAt: F.stamp,
            archivedTasks: companions ? (empty ? [] : archived) : nil,
            deletedTasks: companions ? (empty ? [] : deleted) : nil,
            smartViews: companions ? (empty ? [] : views) : nil,
            notificationSettings: NotificationSettingsWire(
                NotificationSettings(enabled: true, defaultReminder: 120, soundEnabled: false,
                                     quietHoursStart: "21:00", quietHoursEnd: "08:00", permissionAsked: true),
                updatedAt: F.stamp),
            archiveSettings: ArchiveSettingsWire(autoEnabled: true, afterDays: 90),
            appPreferences: AppPreferencesWire(pinnedSmartViewIds: ["view-a"], maxPinnedViews: 3)))
    }

    private func snapshot(_ app: AppDatabase) async throws -> [String: [Data]] {
        try await app.writer.read { db in
            var values: [String: [Data]] = [:]
            for table in ["tasks", "archivedTasks", "deletedTasks", "smartViews", "syncQueue", "cloudLibrarySync"] {
                values[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
                    .map { Data($0.description.utf8) }
            }
            return values
        }
    }

    private func refuse(_ table: Table, erasing: Bool, in app: AppDatabase) async throws {
        try await app.writer.write { db in
            let when: String
            if erasing { when = "" }
            else {
                switch table {
                case .tasks: when = "WHEN NEW.id = 'import-b'"
                case .archivedTasks: when = "WHEN NEW.id = 'archive-b'"
                case .deletedTasks: when = "WHEN NEW.id = 'trash-b'"
                case .smartViews: when = "WHEN NEW.id = 'view-b'"
                case .syncQueue: when = "WHEN NEW.taskId = 'import-b'"
                }
            }
            try db.execute(sql: """
                CREATE TRIGGER refuse_dataset BEFORE \(erasing ? "DELETE" : "INSERT") ON \(table.rawValue)
                \(when) BEGIN SELECT RAISE(ABORT, 'synthetic dataset write failure'); END
                """)
        }
    }

    @Test(arguments: Mode.allCases, Table.allCases)
    func importFailureRollsBackEveryStoreQueuePreferenceAndEffect(_ mode: Mode, _ table: Table) async throws {
        let f = try await fixture()
        let before = try await snapshot(f.app)
        let preferences = f.defaults.persistentDomain(forName: f.suite)! as NSDictionary
        try await refuse(table, erasing: false, in: f.app)
        await #expect(throws: DatabaseError.self) {
            _ = try await f.store.importTasks(backup(), mode: mode.value)
        }
        #expect(try await snapshot(f.app) == before)
        #expect(f.defaults.persistentDomain(forName: f.suite)! as NSDictionary == preferences)
        #expect(f.calls.count == 0)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: Table.allCases)
    func eraseFailureRollsBackEveryStoreQueuePreferenceAndReminder(_ table: Table) async throws {
        let f = try await fixture()
        let before = try await snapshot(f.app)
        let preferences = f.defaults.persistentDomain(forName: f.suite)! as NSDictionary
        try await refuse(table, erasing: true, in: f.app)
        await #expect(throws: DatabaseError.self) { try await f.store.eraseAllData() }
        #expect(try await snapshot(f.app) == before)
        #expect(f.defaults.persistentDomain(forName: f.suite)! as NSDictionary == preferences)
        #expect(await f.reminders.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func aFailedResetRetainsThePreviouslyCommittedUndoReceipt(_ erase: Bool) async throws {
        let f = try await fixture()
        let issued = try await f.store.performUndoable(.quadrant(.urgentImportant), taskID: "old-live")
        let receipt = try #require(issued)
        try await refuse(.tasks, erasing: erase, in: f.app)
        await #expect(throws: DatabaseError.self) {
            if erase { try await f.store.eraseAllData() }
            else { _ = try await f.store.importTasks(backup(), mode: .replace) }
        }
        try await f.app.writer.write { db in try db.execute(sql: "DROP TRIGGER refuse_dataset") }
        #expect(try await f.store.undo(receipt))
    }

    @Test(arguments: Mode.allCases)
    func successfulImportPreservesOriginalPayloadsAndRecoveryStamps(_ mode: Mode) async throws {
        let f = try await fixture()
        let data = try backup()
        let expected = try TaskImporter.replace(from: data)
        _ = try await f.store.importTasks(data, mode: mode.value)
        for incoming in expected.tasks {
            let task = try #require(try await f.repo.fetch(id: incoming.id))
            var stamped = incoming; stamped.updatedAt = F.moveStamp
            #expect(task == stamped)
            #expect(task.richContent.map { Data($0.utf8) } == incoming.richContent.map { Data($0.utf8) })
            #expect(task.timeEntries == incoming.timeEntries)
            let queued = try await f.queue.all().filter { $0.taskId == incoming.id }
            #expect(queued.count == 1 && queued[0].payload == task)
        }
        let archived = try await f.archive.fetchAllStamped(), deleted = try await f.trash.fetchAllStamped()
        for incoming in expected.archivedTasks! {
            #expect(archived.contains(incoming))
        }
        for incoming in expected.deletedTasks! {
            #expect(deleted.contains(incoming))
        }
        #expect(f.store.notificationSettings.defaultReminder == 120)
        #expect(f.store.pinnedSmartViewIds == ["view-a"])
        if mode == .replace {
            #expect(try await f.repo.fetch(id: "old-live") == nil)
            let removed = try await f.queue.all().filter { $0.taskId == "old-live" }
            #expect(removed.count == 1 && removed[0].operation == .delete)
            #expect(removed[0].serverDatasetGeneration == "original-account-generation")
        } else {
            #expect(try await f.repo.fetch(id: "old-live") != nil)
        }
    }

    @Test(arguments: [false, true])
    func replacementDistinguishesOmittedCompanionsFromExplicitEmpty(_ explicitEmpty: Bool) async throws {
        let f = try await fixture()
        _ = try await f.store.importTasks(backup(companions: explicitEmpty, empty: true), mode: .replace)
        #expect(try await f.archive.fetchAll().isEmpty == explicitEmpty)
        #expect(try await f.trash.fetchAll().isEmpty == explicitEmpty)
        #expect(try await f.views.fetchAll().isEmpty == explicitEmpty)
    }

    @Test func mergeRemapsCollisionsAcrossLiveArchiveTrashAndInternalReferences() async throws {
        let f = try await fixture()
        let oldLive = try await f.repo.fetchAll()
        let oldArchive = try await f.archive.fetchAllStamped(), oldTrash = try await f.trash.fetchAllStamped()
        var active = F.task(.value, id: "old-archive")
        active.dependencies = ["old-live"]
        active.parentTaskId = "old-trash"
        var archived = F.task(.value, id: "old-live")
        archived.dependencies = ["old-trash"]
        let trashed = F.task(.clear, id: "old-trash")
        let data = try TaskExport.encode(TaskExport(tasks: [active], exportedAt: F.stamp,
            archivedTasks: [ArchivedTask(task: archived, stampedAt: F.moveStamp)],
            deletedTasks: [ArchivedTask(task: trashed, stampedAt: F.moveStamp, stampKey: .deletedAt)]))
        let imported = try await f.store.importTasks(data, mode: .merge)
        let a = try #require(imported.tasks.first)
        let b = try #require(imported.archivedTasks?.first?.task)
        let c = try #require(imported.deletedTasks?.first?.task)
        #expect(Set([a.id, b.id, c.id]).isDisjoint(with: ["old-live", "old-archive", "old-trash"]))
        #expect(Set([a.id, b.id, c.id]).count == 3)
        #expect(a.dependencies == [b.id] && a.parentTaskId == c.id && b.dependencies == [c.id])
        #expect(try await f.repo.fetch(id: "old-live") == oldLive.first)
        #expect(try await f.archive.fetchAllStamped().contains(oldArchive[0]))
        #expect(try await f.trash.fetchAllStamped().contains(oldTrash[0]))
        #expect(try await f.repo.fetch(id: a.id) != nil)
        #expect(try await f.archive.fetchAll().contains { $0.id == b.id })
        #expect(try await f.trash.fetchAll().contains { $0.id == c.id })
        #expect(a.richContent.map { Data($0.utf8) } == active.richContent.map { Data($0.utf8) })
    }

    @Test(arguments: [Table.archivedTasks, .deletedTasks, .smartViews, .syncQueue])
    func mismatchedStoreWriterRefusesBeforeTouchingEitherDatabase(_ table: Table) async throws {
        let other = try AppDatabase.inMemory()
        let f = try await fixture(mismatched: table, other: other)
        let before = try await snapshot(f.app), otherBefore = try await snapshot(other)
        await #expect(throws: (any Error).self) {
            _ = try await f.store.importTasks(backup(), mode: .replace)
        }
        #expect(try await snapshot(f.app) == before)
        #expect(try await snapshot(other) == otherBefore)
        #expect(f.calls.count == 0)
    }

    @Test func cancellationAfterTheCommittedImportDoesNotLeaveCompanionsBehind() async throws {
        let f = try await fixture(), data = try backup()
        let store = f.store
        var running: _Concurrency.Task<ImportResult, any Error>?
        store.onMutation = { running?.cancel() }
        let operation = _Concurrency.Task { @MainActor in try await store.importTasks(data, mode: .replace) }
        running = operation
        let result = try await operation.value
        #expect(operation.isCancelled)
        #expect(result.tasks.count == 2)
        #expect(try await f.archive.fetchAll().count == 2)
        #expect(try await f.trash.fetchAll().count == 2)
        #expect(try await f.views.fetchAll().count == 2)
        #expect(f.store.pinnedSmartViewIds == ["view-a"])
    }

    @Test func eraseCommitsAllCanonicalTablesBeforeCancellingRemindersAndPreservesTheme() async throws {
        let f = try await fixture()
        try await f.store.eraseAllData()
        let result = try await snapshot(f.app)
        for table in ["tasks", "archivedTasks", "deletedTasks", "smartViews", "syncQueue"] {
            #expect(result[table]?.isEmpty == true)
        }
        #expect(await f.reminders.emptyAtCancellation)
        #expect(await f.reminders.events == ["cancelAll", "badge:0"])
        #expect(f.store.pinnedSmartViewIds.isEmpty)
        #expect(f.defaults.string(forKey: "appTheme") == "dark")
        #expect(f.defaults.bool(forKey: "hasOnboarded"))
    }
}

extension TaskDatasetAtomicityTests {
    @Test(arguments: F.Place.allCases, F.Presence.allCases)
    func replacementKeepsUnreadPlanningAndHonorsExplicitPresence(_ place: F.Place, _ presence: F.Presence) async throws {
        let f = try await fixture()
        let original = F.task(.value, id: "same-identity")
        try await F.seed(original, at: place, in: f.app)
        let incoming = F.task(presence, id: original.id, title: "Backup title é")
        let data = try TaskExport.encode(TaskExport(
            tasks: place == .live ? [incoming] : [], exportedAt: F.stamp,
            archivedTasks: place == .archive ? [ArchivedTask(task: incoming, stampedAt: F.moveStamp)] : [],
            deletedTasks: place == .trash ? [ArchivedTask(task: incoming, stampedAt: F.moveStamp, stampKey: .deletedAt)] : []))
        _ = try await f.store.importTasks(data, mode: .replace)
        let actual = try await F.fetch(place, in: f.app, id: original.id)
        var expected = incoming
        if place == .live { expected.updatedAt = F.moveStamp }
        try F.expect(actual, incoming: expected, planning: presence == .unread ? original : incoming)
        if place == .live {
            let payload = try await f.queue.all().first { $0.taskId == original.id && $0.operation == .update }?.payload
            #expect(payload == actual)
        }
    }

    /// A task the backup lists but this build can't read isn't left out of the backup, so Replace
    /// keeps this device's copy in its own table, queues no delete for it, and drops a backup row
    /// that would put the same id in a second table.
    @Test(arguments: F.Place.allCases)
    func replaceKeepsTheLocalCopyOfAnUnreadableTask(_ place: F.Place) async throws {
        let f = try await fixture()
        let kept = F.task(.value, id: "unreadable")
        try await F.seed(kept, at: place, in: f.app)
        let incoming = F.task(.value, id: "readable")
        let data = try TaskExport.encode(TaskExport(tasks: [incoming], exportedAt: F.stamp,
            archivedTasks: [ArchivedTask(task: kept, stampedAt: F.moveStamp)], deletedTasks: []))
        var root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var rows = try #require(root["tasks"] as? [[String: Any]])
        rows.append(["id": kept.id, "title": 7])
        root["tasks"] = rows
        let result = try await f.store.importTasks(JSONSerialization.data(withJSONObject: root), mode: .replace)
        #expect(result.skippedTaskIDs == [kept.id])
        for table in F.Place.allCases {
            let ids = try await F.fetch(table, in: f.app, id: kept.id).map(\.id)
            #expect(ids == (table == place ? kept.id : nil))
        }
        #expect(try await F.fetch(.live, in: f.app, id: incoming.id) != nil)
        #expect(try await f.queue.all().contains { $0.taskId == kept.id && $0.operation == .delete } == false)
    }

    @Test func conflictingImportedPlacementRefusesWithoutDeletingExistingData() async throws {
        let f = try await fixture()
        let shared = F.task(.value, id: "contradictory")
        let data = try TaskExport.encode(TaskExport(tasks: [shared], exportedAt: F.stamp,
            archivedTasks: [ArchivedTask(task: shared, stampedAt: F.stamp)]))
        let before = try await snapshot(f.app)
        await #expect(throws: TaskDatasetMutationError.conflictingPlacement) {
            _ = try await f.store.importTasks(data, mode: .replace)
        }
        #expect(try await snapshot(f.app) == before)
    }

    @Test(arguments: [0, 1, 2])
    func failedDatasetWriteSurvivesOpeningTheOriginalSQLiteAgain(_ operation: Int) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gsd-dataset-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("original.sqlite").path
        let app = try AppDatabase(try DatabaseQueue(path: path))
        defer {
            try? app.writer.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let f = try await fixture(database: app)
        let before = try await snapshot(app)
        try await refuse(.smartViews, erasing: operation == 2, in: app)
        await #expect(throws: DatabaseError.self) {
            if operation == 2 { try await f.store.eraseAllData() }
            else { _ = try await f.store.importTasks(backup(), mode: operation == 0 ? .replace : .merge) }
        }
        let reopened = try AppDatabase(try DatabaseQueue(path: path))
        defer { try? reopened.writer.close() }
        #expect(try await snapshot(reopened) == before)
    }
}

extension TaskDatasetAtomicityTests {
    @Test func legacyNullTimerBackupRetainsTheOriginalDecoderResultInAllStores() async throws {
        let f = try await fixture()
        var object = try #require(JSONSerialization.jsonObject(with: backup()) as? [String: Any])
        for key in ["tasks", "archivedTasks", "deletedTasks"] {
            var rows = try #require(object[key] as? [[String: Any]])
            for i in rows.indices {
                var entries = try #require(rows[i]["timeEntries"] as? [[String: Any]])
                entries[0]["endedAt"] = NSNull()
                rows[i]["timeEntries"] = entries
            }
            object[key] = rows
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        let expected = try TaskImporter.replace(from: data)
        #expect(expected.skipped == 0)
        _ = try await f.store.importTasks(data, mode: .replace)
        let actual = try await f.repo.fetchAll() + f.archive.fetchAll() + f.trash.fetchAll()
        let originals = expected.tasks + expected.archivedTasks!.map(\.task) + expected.deletedTasks!.map(\.task)
        for task in originals {
            let restored = try #require(actual.first { $0.id == task.id })
            #expect(try GSDJSON.encoder.encode(restored.timeEntries) == GSDJSON.encoder.encode(task.timeEntries))
            #expect(restored.timeSpent == task.timeSpent)
            #expect(restored.richContent.map { Data($0.utf8) } == task.richContent.map { Data($0.utf8) })
        }
    }
}
