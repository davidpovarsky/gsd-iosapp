import Foundation
import Testing
import GSDModel
import GSDStore
@testable import GSDSync
@testable import GSDWire

/// Real cursor, queue, wire codecs and SQLite stores against a deterministic PocketBase account.
/// The remote document deliberately uses an unknown version: migration must preserve opaque bytes.
private actor RichBackfillServer: RequestExecuting {
    private var taskRecord: [String: Any]?
    private var libraryItems: [CloudLibraryItem]
    private(set) var taskWrites = 0
    private(set) var taskDeletes = 0
    private(set) var deleteVersions: [String] = []
    private(set) var libraryWrites = 0
    private(set) var detailReads = 0

    init(task: Task? = nil, library: [CloudLibraryItem] = []) throws {
        libraryItems = library
        if let task {
            let wire = TaskWireMapper.toWire(task, owner: "u1", deviceId: "web",
                                            recordId: "record000000001", defaultReminder: 0)
            taskRecord = try JSONSerialization.jsonObject(with: JSONEncoder().encode(wire)) as? [String: Any]
            // A missing field represents a genuinely older server/client record.
            if task.richContent == nil { taskRecord?.removeValue(forKey: "rich_content") }
            taskRecord?["updated"] = "2026-11-01 10:00:01.000Z"
        }
    }

    func remoteContent() -> String? { taskRecord?["rich_content"] as? String }
    func remoteDescription() -> String? { taskRecord?["description"] as? String }
    func omitTaskVersion() { taskRecord?.removeValue(forKey: "client_updated_at") }
    func libraryContent() throws -> String? {
        guard let item = libraryItems.first, !item.deleted else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(Task.self, from: Data(item.payload.utf8)).richContent
    }

    func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        let method = request.httpMethod ?? "GET"
        if url.path.hasSuffix("/auth-refresh") {
            return (Data(#"{"token":"fresh","record":{"id":"u1","email":"u1@example.com"}}"#.utf8), response(url, 200))
        }
        if url.path == "/api/collections/gsd_library/records" {
            let items = try libraryItems.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }
            return try page(items, url: url)
        }
        if method == "PUT", url.path.hasPrefix("/api/gsd/library/") {
            let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            if !libraryItems.contains(where: { $0.entityId == url.lastPathComponent }) {
                guard body["expected_version"] as? String == "" else { return (Data(), response(url, 412)) }
                libraryItems.append(CloudLibraryItem(kind: url.pathComponents.dropLast().last!,
                    entityId: url.lastPathComponent, payload: "", clientUpdatedAt: "", deleted: false, owner: "u1"))
            }
            let index = try #require(libraryItems.firstIndex(where: { $0.entityId == url.lastPathComponent }))
            guard body["expected_version"] as? String == libraryItems[index].clientUpdatedAt else {
                return (Data(), response(url, 412))
            }
            libraryItems[index].payload = try #require(body["payload"] as? String)
            libraryItems[index].clientUpdatedAt = try #require(body["client_updated_at"] as? String)
            libraryItems[index].deleted = body["deleted"] as? Bool ?? false
            if !libraryItems[index].deleted, taskRecord?["task_id"] as? String == libraryItems[index].entityId {
                taskRecord = nil // The real route moves the active task into the account library.
            }
            libraryWrites += 1
            return (Data(), response(url, 204))
        }
        if method == "GET", url.path == "/api/collections/tasks/records/record000000001" {
            detailReads += 1
            guard let taskRecord else { return (Data(), response(url, 404)) }
            return (try JSONSerialization.data(withJSONObject: taskRecord), response(url, 200))
        }
        if method == "GET" {
            var items = taskRecord.map { [$0] } ?? []
            if let filter = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "filter" })?.value {
                let quoted = filter.split(separator: "\"")
                if quoted.count >= 2, let since = WireDate.parse(String(quoted[1])),
                   let updated = WireDate.parse(taskRecord?["updated"] as? String ?? ""), updated < since { items = [] }
            }
            return try page(items, url: url)
        }
        if method == "PATCH", url.path.hasPrefix("/api/gsd/tasks/") {
            let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            guard body["expected_version"] as? String == taskRecord?["client_updated_at"] as? String else {
                return (Data(), response(url, 412))
            }
            let fields = try #require(body["data"] as? [String: Any])
            taskRecord?.merge(fields) { _, new in new }
            taskRecord?["updated"] = "2026-11-07 12:00:00.000Z"
            taskWrites += 1
            return (Data(), response(url, 204))
        }
        if method == "POST", url.path == "/api/collections/tasks/records" {
            var body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            body["id"] = "record000000001"; body["updated"] = "2026-11-07 12:00:00.000Z"
            taskRecord = body; taskWrites += 1
            return (try JSONSerialization.data(withJSONObject: body), response(url, 200))
        }
        if method == "DELETE", url.path.hasPrefix("/api/gsd/tasks/") {
            let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            let version = try #require(body["expected_version"] as? String)
            deleteVersions.append(version)
            guard version == (taskRecord?["client_updated_at"] as? String ?? "") else {
                return (Data(), response(url, 412))
            }
            taskRecord = nil; taskDeletes += 1
            return (Data(), response(url, 204))
        }
        throw PocketBaseError.network("Unexpected request: \(method) \(url.path)")
    }

    private func page(_ items: [Any], url: URL) throws -> (Data, HTTPURLResponse) {
        let body: [String: Any] = ["page": 1, "perPage": 200, "totalPages": 1, "totalItems": items.count, "items": items]
        return (try JSONSerialization.data(withJSONObject: body), response(url, 200))
    }
    private func response(_ url: URL, _ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
    }
}

@MainActor
struct RichContentBackfillTests {
    nonisolated private static let token = "eyJhbGciOiJIUzI1NiJ9.eyJpZCI6InUxIiwiZXhwIjo5OTk5OTk5OTk5fQ.x"
    nonisolated private static let now = WireDate.parse("2026-11-07T12:00:00.000Z")!
    private let opaque = "{\"schemaVersion\":99,\"source\":\"שלום\\nFuture table\",\"unknown\":[1,2]}"
    private let stamp = WireDate.parse("2026-11-01T10:00:00.000Z")!

    private struct Stack {
        let db: AppDatabase
        let repo: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let archive: GRDBArchiveRepository
        let trash: GRDBTrashRepository
        let library: GRDBCloudLibraryRepository
        let cursor: SyncCursor
        let engine: SyncEngine
    }
    private func makeStack(_ server: RichBackfillServer, version: Int = 4, withLibrary: Bool = false) throws -> Stack {
        let db = try AppDatabase.inMemory()
        let repo = GRDBTaskRepository(db), queue = GRDBSyncQueueRepository(db)
        let archive = GRDBArchiveRepository(db), trash = GRDBTrashRepository(db)
        let library = GRDBCloudLibraryRepository(db)
        let defaults = UserDefaults(suiteName: "rich-backfill-\(UUID().uuidString)")!
        defaults.set("2026-11-03 00:00:00.000Z", forKey: "gsd.sync.lastServerUpdated")
        defaults.set(version, forKey: "gsd.sync.contractVersion")
        let cursor = SyncCursor(defaults: defaults)
        let engine = SyncEngine(client: PocketBaseClient(baseURL: "https://rich-backfill.test", executor: server),
            tasks: repo, queue: queue, tombstones: GRDBTombstoneRepository(db), cursor: cursor, deviceId: "ios",
            tokenProvider: { Self.token }, rawToken: { Self.token }, now: { Self.now }, throttleMs: 0,
            library: withLibrary ? library : nil, accountAccepted: { _ in true })
        return Stack(db: db, repo: repo, queue: queue, archive: archive, trash: trash, library: library,
                     cursor: cursor, engine: engine)
    }
    private func task(content: String? = nil, newer: Bool = false, notes: String = "Readable") -> Task {
        Task(id: "rich", title: newer ? "Local title" : "Plan", description: notes, urgent: false, important: true,
             createdAt: stamp, updatedAt: newer ? stamp.addingTimeInterval(60) : stamp, richContent: content)
    }
    private func enqueue(_ task: Task, in stack: Stack) async throws {
        try await stack.queue.enqueue(SyncQueueItem(id: "queued-rich", taskId: task.id, operation: .update,
            timestamp: Int(Self.now.timeIntervalSince1970 * 1000), payload: task))
    }
    private func libraryItem(_ task: Task, kind: String) throws -> CloudLibraryItem {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return CloudLibraryItem(kind: kind, entityId: task.id, payload: String(decoding: try encoder.encode(task), as: UTF8.self),
            clientUpdatedAt: WireDate.format(stamp), deleted: false, owner: "u1")
    }

    @Test func oldAdvancedCursorRepullsOpaqueDocumentExactlyOnce() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        try await stack.repo.upsert(task())
        let first = await stack.engine.sync(trigger: .launch)
        #expect(first.error == nil && first.pulled == 1)
        #expect(try await stack.repo.fetch(id: "rich")?.richContent == opaque)
        #expect(stack.cursor.storedVersion() == SyncCursor.contractVersion)
        #expect(try await stack.queue.all().isEmpty)
        let second = await stack.engine.sync(trigger: .periodic)
        #expect(second.error == nil && second.pulled == 0)
        #expect(await server.taskWrites == 0)
    }

    @Test func oldQueuedWinningRowPushesRepairedCurrentDocument() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        let local = task(newer: true)
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil && result.pushed == 1)
        #expect(try await stack.repo.fetch(id: "rich")?.title == "Local title")
        #expect(try await stack.repo.fetch(id: "rich")?.richContent == opaque)
        #expect(await server.remoteContent() == opaque)
        #expect(try await stack.queue.all().isEmpty)
    }

    @Test(arguments: ["", "new locally authored document"])
    func knownLocalBodySurvivesFirstBackfill(_ content: String) async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        let local = task(content: content, newer: true)
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil && result.pushed == 1)
        #expect(try await stack.repo.fetch(id: "rich")?.richContent == content)
        #expect(await server.remoteContent() == content)
    }

    @Test func equalVersionExplicitClearIsNotResurrectedByFullPull() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        let local = task(content: "")
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil)
        #expect(try await stack.repo.fetch(id: "rich")?.richContent == "")
        #expect(await server.remoteContent() == "")
    }

    @Test func differingUnreadNotesKeepBothVersionsAndQueueUntilExplicitChoice() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        let local = task(newer: true, notes: "Newer handwritten notes")
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error != nil && result.pushed == 0)
        #expect(try await stack.repo.fetch(id: "rich") == local)
        #expect(await server.remoteContent() == opaque)
        #expect(await server.remoteDescription() == "Readable")
        #expect(try await stack.queue.all().count == 1)
        #expect(stack.cursor.storedVersion() == 4)

        var chosen = local; chosen.richContent = ""
        try await stack.repo.upsert(chosen)
        let resolved = await stack.engine.sync(trigger: .manual)
        #expect(resolved.error == nil && resolved.pushed == 1)
        #expect(await server.remoteContent() == "")
        #expect(await server.remoteDescription() == local.description)
    }

    @Test func unreadImportAfterContractFiveGetsRemoteBodyBeforePush() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        // This is an import after the current contract, not the legacy-5 upgrade.
        let stack = try makeStack(server, version: SyncCursor.contractVersion)
        let local = task(newer: true)
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = await stack.engine.sync(trigger: .manual)
        #expect(result.error == nil && result.pushed == 1)
        #expect(await server.detailReads == 1)
        #expect(try await stack.repo.fetch(id: "rich")?.richContent == opaque)
        #expect(await server.remoteContent() == opaque)
    }

    @Test(arguments: ["archive", "trash"])
    func sameVersionLibraryBodyIsRepairedWithoutMovingOrQueueing(_ kind: String) async throws {
        let server = try RichBackfillServer(library: [libraryItem(task(content: opaque), kind: kind)])
        let stack = try makeStack(server, withLibrary: true)
        try await stack.library.apply(libraryItem(task(), kind: kind), owner: "u1", stampedAt: stamp)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil)
        let rows = kind == "archive" ? try await stack.archive.fetchAll() : try await stack.trash.fetchAll()
        #expect(rows.first?.richContent == opaque)
        #expect(try await stack.repo.fetchAll().isEmpty)
        #expect(try await stack.queue.all().isEmpty)
        #expect(await server.libraryWrites == 0)
        #expect(stack.cursor.storedVersion() == SyncCursor.contractVersion)
        if kind == "archive" {
            try await stack.archive.restore(id: "rich")
            #expect(try await stack.repo.fetch(id: "rich")?.richContent == opaque)
        }
    }

    @Test func pendingLibraryPayloadIsRepairedBeforeItIsPublished() async throws {
        let server = try RichBackfillServer(library: [libraryItem(task(content: opaque), kind: "archive")])
        let stack = try makeStack(server, withLibrary: true)
        try await stack.library.apply(libraryItem(task(), kind: "archive"), owner: "u1", stampedAt: stamp)
        try await stack.archive.archive(task(newer: true), at: stamp.addingTimeInterval(60))
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil)
        #expect(try await stack.archive.fetchAll().first?.richContent == opaque)
        #expect(try await server.libraryContent() == opaque)
        #expect(await server.libraryWrites == 1)
        #expect(try await stack.library.capture(owner: "u1", now: Self.now).allSatisfy { !$0.pending })
    }

    @Test func wireDistinguishesUnreadOmissionFromExplicitClear() throws {
        let unread = TaskWireMapper.toWire(task(), owner: "u1", deviceId: "ios", defaultReminder: 0)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(unread)) as? [String: Any])
        #expect(object["rich_content"] == nil)
        let clear = TaskWireMapper.toWire(task(content: ""), owner: "u1", deviceId: "ios", defaultReminder: 0)
        #expect(clear.richContent == "")
        #expect(TaskWireMapper.toDomain(clear, mergingInto: task(content: opaque)).richContent == "")
    }

    @Test(arguments: ["archive", "trash"])
    func unreadBuriedRowKeepsTheActiveRemoteBodyBeforePublication(_ kind: String) async throws {
        for version in [4, SyncCursor.contractVersion] {
            let server = try RichBackfillServer(task: task(content: opaque))
            let stack = try makeStack(server, version: version, withLibrary: true)
            let local = task(), buriedAt = stamp.addingTimeInterval(60)
            if kind == "archive" { try await stack.archive.archive(local, at: buriedAt) }
            else { try await stack.trash.trash(local, at: buriedAt) }
            try await stack.queue.enqueue(SyncQueueItem(id: "buried-delete", taskId: local.id, operation: .delete,
                timestamp: Int(buriedAt.timeIntervalSince1970 * 1000), payload: kind == "archive" ? local : nil))
            let result = await stack.engine.sync(trigger: .launch)
            #expect(result.error == nil)
            let rows = kind == "archive" ? try await stack.archive.fetchAll() : try await stack.trash.fetchAll()
            #expect(rows.first?.richContent == opaque)
            #expect(try await server.libraryContent() == opaque)
            #expect(try await stack.queue.all().isEmpty)
            if version == SyncCursor.contractVersion { #expect(await server.detailReads == 1) }
        }
    }

    @Test func differingBuriedNotesCannotDeleteTheStillActiveRemoteDocument() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server, withLibrary: true)
        let local = task(newer: true, notes: "Local archive notes"), archivedAt = stamp.addingTimeInterval(120)
        try await stack.archive.archive(local, at: archivedAt)
        try await stack.queue.enqueue(SyncQueueItem(id: "archive-delete", taskId: local.id, operation: .delete,
            timestamp: Int(archivedAt.timeIntervalSince1970 * 1000), payload: local))
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error != nil)
        #expect(await server.taskDeletes == 0)
        #expect(await server.libraryWrites == 0)
        #expect(await server.remoteContent() == opaque)
        #expect(try await stack.archive.fetchAll().first == local)
        #expect(try await stack.queue.all().count == 1)
        #expect(stack.cursor.storedVersion() == 4)
    }

    @Test func restoredUnreadBodyIsRepairedBeforePublishingItsLibraryTombstone() async throws {
        let server = try RichBackfillServer(library: [libraryItem(task(content: opaque), kind: "archive")])
        let stack = try makeStack(server, withLibrary: true)
        let local = task(newer: true)
        try await stack.library.apply(libraryItem(local, kind: "archive"), owner: "u1", stampedAt: stamp)
        try await stack.archive.restore(id: local.id)
        try await stack.queue.enqueue(SyncQueueItem(id: "restored-create", taskId: local.id, operation: .create,
            timestamp: Int(Self.now.timeIntervalSince1970 * 1000), payload: local))
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil && result.pushed == 1)
        #expect(try await stack.repo.fetch(id: local.id)?.richContent == opaque)
        #expect(await server.remoteContent() == opaque)
    }

    @Test func restoringConflictingUnreadNotesStillRequiresAnExplicitBodyChoice() async throws {
        let server = try RichBackfillServer(library: [libraryItem(task(content: opaque), kind: "archive")])
        let stack = try makeStack(server, withLibrary: true)
        let local = task(newer: true, notes: "Local archive notes")
        try await stack.library.apply(libraryItem(local, kind: "archive"), owner: "u1", stampedAt: stamp)
        try await stack.archive.restore(id: local.id)
        try await stack.queue.enqueue(SyncQueueItem(id: "restored-create", taskId: local.id, operation: .create,
            timestamp: Int(Self.now.timeIntervalSince1970 * 1000), payload: local))
        let blocked = await stack.engine.sync(trigger: .launch)
        #expect(blocked.error != nil)
        #expect(await server.taskWrites == 0)
        #expect(await server.libraryWrites == 0)
        #expect(try await server.libraryContent() == opaque)
        #expect(try await stack.repo.fetch(id: local.id) == local)
        #expect(try await stack.queue.all().count == 1)
        #expect(stack.cursor.storedVersion() == 4)
        var chosen = local; chosen.richContent = ""
        try await stack.repo.upsert(chosen)
        let resolved = await stack.engine.sync(trigger: .manual)
        #expect(resolved.error == nil && resolved.pushed == 1)
        #expect(await server.remoteContent() == "")
        #expect(await server.remoteDescription() == local.description)
    }

    @Test func newerLiveRowAlsoKeepsACloudArchiveBodyWithoutLocalLibraryMetadata() async throws {
        let server = try RichBackfillServer(library: [libraryItem(task(content: opaque), kind: "archive")])
        let stack = try makeStack(server, withLibrary: true)
        let local = task(newer: true)
        try await stack.repo.upsert(local)
        try await stack.queue.enqueue(SyncQueueItem(id: "restored-create", taskId: local.id, operation: .create,
            timestamp: Int(Self.now.timeIntervalSince1970 * 1000), payload: local))
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil && result.pushed == 1)
        #expect(try await stack.repo.fetch(id: local.id)?.richContent == opaque)
        #expect(await server.remoteContent() == opaque)
    }

    @Test func unreadBuriedBodyKeepsR15DeleteWithAnAbsentRemoteVersion() async throws {
        let server = try RichBackfillServer(task: task(content: opaque))
        await server.omitTaskVersion()
        let stack = try makeStack(server, version: 5, withLibrary: true)
        let local = task(), archivedAt = stamp.addingTimeInterval(60)
        try await stack.archive.archive(local, at: archivedAt)
        try await stack.queue.enqueue(SyncQueueItem(id: "late-archive", taskId: local.id, operation: .delete,
            timestamp: Int(archivedAt.timeIntervalSince1970 * 1000), payload: local))
        // Simulate an archive arriving after this run's library capture, so push owns the recheck.
        let result = try await stack.engine.push(token: Self.token, owner: "u1")
        #expect(result.pushed == 1 && result.failed == 0)
        #expect(await server.deleteVersions == [""])
        #expect(try await stack.archive.fetchAll().first?.richContent == opaque)
        #expect(try await stack.queue.all().isEmpty)
        let pending = try #require(try await stack.library.capture(owner: "u1", now: Self.now).first)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        #expect(try decoder.decode(Task.self, from: Data(pending.item.payload.utf8)).richContent == opaque)
        #expect(pending.pending)
    }
}
