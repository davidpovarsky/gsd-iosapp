import Testing
import Foundation
import GRDB
import GSDModel
@testable import GSDStore

/// An id lives in one lifecycle table: live, archive, or trash (web ADR 0013 and 0015). A backup is
/// older than the device restoring it, so where the two disagree about an id, the live copy wins
/// first and the device's own archive or trash row wins next. The rules are the web's
/// `applyTasks`, `applyArchivedTasks`, and `applyTrashedTasks` (`lib/tasks/import-export.ts`).
@MainActor
struct ImportLifecycleTests {
    private struct Rig {
        let store: TaskStore
        let tasks: GRDBTaskRepository
        let archive: GRDBArchiveRepository
        let trash: GRDBTrashRepository
    }

    private func rig() throws -> Rig {
        let db = try AppDatabase.inMemory()
        let tasks = GRDBTaskRepository(db)
        let archive = GRDBArchiveRepository(db)
        let trash = GRDBTrashRepository(db)
        let store = TaskStore(repository: tasks,
                              smartViewRepository: GRDBSmartViewRepository(db),
                              archiveRepository: archive,
                              trashRepository: trash,
                              defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
                              clock: { Date(timeIntervalSince1970: 1000) },
                              newID: { "regen" })
        return Rig(store: store, tasks: tasks, archive: archive, trash: trash)
    }

    private func task(_ id: String, _ title: String = "backup") -> Task {
        Task(id: id, title: title, urgent: true, important: true,
             createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0))
    }

    private static let backupStamp = Date(timeIntervalSince1970: 99)

    /// nil means the backup says nothing about that store.
    private func backup(live: [Task] = [], archived: [Task]? = nil, trashed: [Task]? = nil) throws -> Data {
        try TaskExport.encode(TaskExport(
            tasks: live, exportedAt: Date(timeIntervalSince1970: 0),
            archivedTasks: archived?.map { ArchivedTask(task: $0, stampedAt: Self.backupStamp, stampKey: .archivedAt) },
            deletedTasks: trashed?.map { ArchivedTask(task: $0, stampedAt: Self.backupStamp, stampKey: .deletedAt) }))
    }

    private func liveTitles(_ rig: Rig) async throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try await rig.tasks.fetchAll().map { ($0.id, $0.title) })
    }

    // MARK: Merge: this device's copy is untouched, and the backup's copy gets a new id

    /// This fork's merge treats live, archive, and trash as one id space and remaps a colliding
    /// backup row (`mergeRemapsCollisionsAcrossLiveArchiveTrashAndInternalReferences`). Upstream
    /// drops that row instead. Either way the device's row keeps its table, content, and clock.
    private enum Place: CaseIterable { case live, archive, trash }

    @Test(arguments: Place.allCases, [Place.archive, .trash])
    private func aMergeKeepsTheLocalCopyAndAddsTheBackupsUnderANewID(_ local: Place, _ incoming: Place) async throws {
        let rig = try rig()
        let stamp = Date(timeIntervalSince1970: 10)
        switch local {
        case .live: try await rig.tasks.upsert(task("a", "local"))
        case .archive: try await rig.archive.archive(task("a", "local"), at: stamp)
        case .trash: try await rig.trash.trash(task("a", "local"), at: stamp)
        }
        let rows = [task("a")]
        try await rig.store.importTasks(
            try backup(archived: incoming == .archive ? rows : nil, trashed: incoming == .trash ? rows : nil),
            mode: .merge)
        #expect(try await liveTitles(rig) == (local == .live ? ["a": "local"] : [:]))
        let archived = try await rig.archive.fetchAllStamped(), trashed = try await rig.trash.fetchAllStamped()
        for (place, stored) in [(Place.archive, archived), (.trash, trashed)] {
            let kept = stored.filter { $0.task.id == "a" }, added = stored.filter { $0.task.id == "regen" }
            #expect(kept.map(\.task.title) == (local == place ? ["local"] : []))
            #expect(kept.map(\.stampedAt) == (local == place ? [stamp] : []))
            #expect(added.map(\.task.title) == (incoming == place ? ["backup"] : []))
            #expect(stored.count == kept.count + added.count)
        }
    }

    @Test func aMergeStillAddsRowsTheDeviceDoesntHave() async throws {
        let rig = try rig()
        try await rig.store.importTasks(try backup(archived: [task("a")], trashed: [task("t")]), mode: .merge)
        #expect(try await rig.archive.fetchAll().map(\.id) == ["a"])
        #expect(try await rig.trash.fetchAll().map(\.id) == ["t"])
    }

    // MARK: Merge: an archived or trashed id is taken

    @Test func aMergedTaskWhoseIdIsInTheArchiveGetsANewId() async throws {
        let rig = try rig()
        try await rig.archive.archive(task("a", "local"), at: Date(timeIntervalSince1970: 10))
        try await rig.store.importTasks(try backup(live: [task("a")]), mode: .merge)
        #expect(try await rig.tasks.fetchAll().map(\.id) == ["regen"])
        #expect(try await rig.archive.fetchAll().map(\.id) == ["a"])
    }

    @Test func aMergedTaskWhoseIdIsInTheTrashGetsANewId() async throws {
        let rig = try rig()
        try await rig.trash.trash(task("t", "local"), at: Date(timeIntervalSince1970: 20))
        try await rig.store.importTasks(try backup(live: [task("t")]), mode: .merge)
        #expect(try await rig.tasks.fetchAll().map(\.id) == ["regen"])
        #expect(try await rig.trash.fetchAll().map(\.id) == ["t"])
    }

    // MARK: Replace

    // This fork refuses a backup that puts one id in two tables rather than picking a copy
    // (`conflictingImportedPlacementRefusesWithoutDeletingExistingData`). Upstream picks one.
    @Test(arguments: [(true, true, false), (true, false, true), (false, true, true)])
    func aReplaceRefusesABackupThatListsOneIdInTwoTables(_ live: Bool, _ archived: Bool, _ trashed: Bool) async throws {
        let rig = try rig()
        try await rig.tasks.upsert(task("here", "local"))
        let data = try backup(live: live ? [task("x")] : [], archived: archived ? [task("x")] : nil,
                              trashed: trashed ? [task("x")] : nil)
        await #expect(throws: TaskDatasetMutationError.conflictingPlacement) {
            try await rig.store.importTasks(data, mode: .replace)
        }
        #expect(try await liveTitles(rig) == ["here": "local"])
        #expect(try await rig.archive.fetchAll().isEmpty)
        #expect(try await rig.trash.fetchAll().isEmpty)
    }

    // A backup from before archive and trash travelled says nothing about them. Its live task
    // still can't share an id with a row left in either store.
    @Test func aReplaceClearsAnOlderArchiveOrTrashRowForARestoredId() async throws {
        let rig = try rig()
        try await rig.archive.archive(task("a", "local"), at: Date(timeIntervalSince1970: 10))
        try await rig.trash.trash(task("b", "local"), at: Date(timeIntervalSince1970: 20))
        try await rig.archive.archive(task("other", "local"), at: Date(timeIntervalSince1970: 10))
        try await rig.store.importTasks(try backup(live: [task("a"), task("b")]), mode: .replace)
        #expect(try await rig.tasks.fetchAll().map(\.id).sorted() == ["a", "b"])
        #expect(try await rig.archive.fetchAll().map(\.id) == ["other"])
        #expect(try await rig.trash.fetchAll().isEmpty)
    }

    // The backup archives `x` and says nothing about the trash, so the trash as a whole stays.
    // The device's Trash row for `x` still goes: one id lives in one lifecycle table.
    @Test func aReplaceThatArchivesAnIdClearsItsOlderTrashRow() async throws {
        let rig = try rig()
        try await rig.trash.trash(task("x", "local"), at: Date(timeIntervalSince1970: 20))
        try await rig.trash.trash(task("other", "local"), at: Date(timeIntervalSince1970: 20))
        try await rig.store.importTasks(try backup(archived: [task("x")]), mode: .replace)
        #expect(try await rig.archive.fetchAll().map(\.id) == ["x"])
        #expect(try await rig.trash.fetchAll().map(\.id) == ["other"])
    }

    // MARK: Replace: a task the backup lists but skips keeps this device's copy, in any table

    private static let overLimit = String(repeating: "x", count: FieldLimits.titleRange.upperBound + 1)

    // The archive is local only, and archiving deleted the server record, so the archived copy can
    // be the only one anywhere. Replace cleared it with the rest of the archive.
    @Test func aReplaceKeepsASkippedTasksArchivedCopy() async throws {
        let rig = try rig()
        try await rig.archive.archive(task("long", "archived here"), at: Date(timeIntervalSince1970: 20))
        try await rig.archive.archive(task("other", "local"), at: Date(timeIntervalSince1970: 20))
        try await rig.store.importTasks(
            try backup(live: [task("long", Self.overLimit), task("keep")], archived: []), mode: .replace)
        #expect(try await rig.archive.fetchAll().map(\.id) == ["long"])   // the rest is still cleared
        #expect(try await liveTitles(rig) == ["keep": "backup"])
    }

    @Test func aReplaceKeepsASkippedTasksTrashCopy() async throws {
        let rig = try rig()
        try await rig.trash.trash(task("long", "trashed here"), at: Date(timeIntervalSince1970: 20))
        try await rig.trash.trash(task("other", "local"), at: Date(timeIntervalSince1970: 20))
        try await rig.store.importTasks(
            try backup(live: [task("long", Self.overLimit), task("keep")], trashed: []), mode: .replace)
        #expect(try await rig.trash.fetchAll().map(\.id) == ["long"])
    }

    // An archived or trashed row the import skips names its task too. Unreported, Replace deleted
    // this device's live copy everywhere and archived nothing.
    @Test func aReplaceKeepsATaskTheBackupListsOnlyAsAnArchivedRowItSkips() async throws {
        let rig = try rig()
        try await rig.tasks.upsert(task("live", "live here"))
        try await rig.archive.archive(task("old", "archived here"), at: Date(timeIntervalSince1970: 20))
        try await rig.store.importTasks(
            try backup(live: [task("keep")], archived: [task("live", Self.overLimit), task("old", Self.overLimit)]),
            mode: .replace)
        #expect(try await liveTitles(rig) == ["live": "live here", "keep": "backup"])
        #expect(try await rig.archive.fetchAll().map(\.id) == ["old"])
    }

    // The file lists `x` twice: a live row that can't be read, and a readable archived row. The
    // live copy here is kept, so the archived row has nowhere to land and nothing is imported.
    // Replace used to go on and delete every other task (decision D12).
    @Test func aReplaceIsRefusedWhenItsOnlyReadableRowNamesASkippedTask() async throws {
        let rig = try rig()
        try await rig.tasks.upsert(task("x", "live here"))
        try await rig.tasks.upsert(task("other", "live here"))
        var json = try #require(JSONSerialization.jsonObject(with: try backup(live: [task("x")], archived: [task("x")])) as? [String: Any])
        var rows = try #require(json["tasks"] as? [[String: Any]])
        rows[0]["urgent"] = "yes"   // the wrong type, so the live row doesn't decode
        json["tasks"] = rows
        let file = try JSONSerialization.data(withJSONObject: json)
        await #expect(throws: ImportError.self) { try await rig.store.importTasks(file, mode: .replace) }
        #expect(try await liveTitles(rig) == ["x": "live here", "other": "live here"])
        #expect(try await rig.archive.fetchAll().isEmpty)
    }

    @Test func aReplaceKeepsATaskTheBackupListsOnlyAsATrashRowItSkips() async throws {
        let rig = try rig()
        try await rig.tasks.upsert(task("live", "live here"))
        try await rig.trash.trash(task("old", "trashed here"), at: Date(timeIntervalSince1970: 20))
        try await rig.store.importTasks(
            try backup(live: [task("keep")], trashed: [task("live", Self.overLimit), task("old", Self.overLimit)]),
            mode: .replace)
        #expect(try await liveTitles(rig) == ["live": "live here", "keep": "backup"])
        #expect(try await rig.trash.fetchAll().map(\.id) == ["old"])
    }
}
