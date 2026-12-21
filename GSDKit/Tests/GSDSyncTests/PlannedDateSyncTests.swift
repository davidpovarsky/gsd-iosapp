import Foundation
import Testing
import GSDModel
import GSDStore
@testable import GSDSync
@testable import GSDWire

/// Real client codecs, cursor, queue and SQLite stores with synthetic RequestExecuting responses.
/// No live PocketBase service is contacted; the original guarded request shapes are retained.
private actor PlannedBackfillServer: RequestExecuting {
    private var taskRecord: [String: Any]?
    private var libraryItems: [CloudLibraryItem]
    private(set) var taskWrites = 0
    private(set) var taskDeletes = 0
    private(set) var deleteVersions: [String] = []
    private(set) var libraryWrites = 0
    private(set) var detailReads = 0
    private(set) var detailHookRuns = 0
    private(set) var lastTaskWrite: Data?
    private var detailHook: (@Sendable () async throws -> Void)?
    private var detailOwner: String?
    private var detailVersion: String?

    init(task: Task? = nil, planning: String? = "2026-11-03T15:30:00.125Z", library: [CloudLibraryItem] = []) throws {
        libraryItems = library
        if let task {
            let wire = TaskWireMapper.toWire(task, owner: "u1", deviceId: "web",
                                            recordId: "record000000001", defaultReminder: 0)
            taskRecord = try JSONSerialization.jsonObject(with: JSONEncoder().encode(wire)) as? [String: Any]
            // A missing field represents a genuinely older server/client record.
            if task.richContent == nil { taskRecord?.removeValue(forKey: "rich_content") }
            taskRecord?.removeValue(forKey: "planned_date")
            if let planning { taskRecord?["planned_date"] = planning }
            taskRecord?["updated"] = "2026-11-01 10:00:01.000Z"
        }
    }

    func remotePlanning() -> String? { taskRecord?["planned_date"] as? String }
    func beforeNextDetail(_ action: @escaping @Sendable () async throws -> Void) { detailHook = action }
    func overrideDetailOwner(_ value: String) { detailOwner = value }
    func overrideDetailVersion(_ value: String) { detailVersion = value }
    func libraryTask() throws -> Task? {
        guard let item = libraryItems.first, !item.deleted else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(Task.self, from: Data(item.payload.utf8))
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
            return (Data(#"{"token":"fresh","record":{"id":"u1","email":"u1@example.invalid"}}"#.utf8), response(url, 200))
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
            if let action = detailHook {
                detailHook = nil; detailHookRuns += 1
                try await action()
            }
            guard var taskRecord else { return (Data(), response(url, 404)) }
            if let detailOwner { taskRecord["owner"] = detailOwner }
            if let detailVersion { taskRecord["client_updated_at"] = detailVersion }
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
            lastTaskWrite = request.httpBody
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
            lastTaskWrite = request.httpBody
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
struct PlannedDateSyncTests {
    nonisolated private static let token = "eyJhbGciOiJIUzI1NiJ9.eyJpZCI6InUxIiwiZXhwIjo5OTk5OTk5OTk5fQ.x"
    nonisolated private static let now = WireDate.parse("2026-11-07T12:00:00.000Z")!
    private let stamp = WireDate.parse("2026-11-01T10:00:00.000Z")!
    private let planned = WireDate.parse("2026-11-03T15:30:00.125Z")!
    private let opaque = "{\"schemaVersion\":99,\"source\":\"שלום\\nFuture table\",\"unknown\":[1,2]}"

    private struct Stack {
        let db: AppDatabase
        let repo: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        let archive: GRDBArchiveRepository
        let trash: GRDBTrashRepository
        let library: GRDBCloudLibraryRepository
        let cursor: SyncCursor
        let engine: SyncEngine
        let defaults: UserDefaults
        let suite: String
        func clearDefaults() { defaults.removePersistentDomain(forName: suite) }
    }

    private func makeStack(_ server: PlannedBackfillServer, version: Int = 6, libraryEnabled: Bool = false) throws -> Stack {
        let db = try AppDatabase.inMemory()
        let repo = GRDBTaskRepository(db), queue = GRDBSyncQueueRepository(db)
        let archive = GRDBArchiveRepository(db), trash = GRDBTrashRepository(db)
        let library = GRDBCloudLibraryRepository(db)
        let suite = "planned-sync-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set("2026-11-03 00:00:00.000Z", forKey: "gsd.sync.lastServerUpdated")
        defaults.set(version, forKey: "gsd.sync.contractVersion")
        let cursor = SyncCursor(defaults: defaults)
        let engine = SyncEngine(client: PocketBaseClient(baseURL: "https://planned-sync.test", executor: server),
            tasks: repo, queue: queue, tombstones: GRDBTombstoneRepository(db), cursor: cursor, deviceId: "ios",
            tokenProvider: { Self.token }, rawToken: { Self.token }, now: { Self.now }, throttleMs: 0,
            library: libraryEnabled ? library : nil, accountAccepted: { _ in true })
        return Stack(db: db, repo: repo, queue: queue, archive: archive, trash: trash, library: library,
                     cursor: cursor, engine: engine, defaults: defaults, suite: suite)
    }

    private func task(newer: Bool = false, content: String? = "", notes: String = "Readable") -> Task {
        Task(id: "planned", title: newer ? "Local title" : "Plan", description: notes,
             urgent: false, important: true, createdAt: stamp,
             updatedAt: newer ? stamp.addingTimeInterval(60) : stamp,
             dueDate: stamp.addingTimeInterval(3600), tags: ["kept"],
             notifyBefore: 30, richContent: content)
    }

    private func enqueue(_ task: Task, in stack: Stack, operation: SyncQueueItem.Operation = .update) async throws {
        try await stack.queue.enqueue(SyncQueueItem(id: "queued-planned", taskId: task.id, operation: operation,
            timestamp: Int(Self.now.timeIntervalSince1970 * 1000), payload: task))
    }

    private func libraryItem(_ task: Task, kind: String) throws -> CloudLibraryItem {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return CloudLibraryItem(kind: kind, entityId: task.id,
            payload: String(decoding: try encoder.encode(task), as: UTF8.self),
            clientUpdatedAt: WireDate.format(stamp), deleted: false, owner: "u1")
    }

    @Test func contractFiveRepullsSameVersionPlanningOnceWithoutAWrite() async throws {
        let local = task(content: opaque)
        let server = try PlannedBackfillServer(task: local)
        let stack = try makeStack(server, version: 5)
        defer { stack.clearDefaults() }
        try await stack.repo.upsert(local)
        let first = await stack.engine.sync(trigger: .launch)
        #expect(first.error == nil && first.pulled == 1)
        let stored = try #require(try await stack.repo.fetch(id: local.id))
        var expected = local; expected.plannedDate = planned
        #expect(stored == expected)
        #expect(stack.cursor.storedVersion() == 6)
        #expect(try await stack.queue.all().isEmpty)
        #expect(await server.taskWrites == 0)
        let second = await stack.engine.sync(trigger: .periodic)
        #expect(second.error == nil && second.pulled == 0)
        #expect(await server.taskWrites == 0)
    }

    @Test(arguments: ["value", "clear"])
    func unreadCurrentContractRowRepairsFromExactRemoteBodyBeforePush(_ intent: String) async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque), planning: intent == "clear" ? "" : WireDate.format(planned))
        let stack = try makeStack(server)
        defer { stack.clearDefaults() }
        let local = task(newer: true, content: opaque)
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = try await stack.engine.push(token: Self.token, owner: "u1")
        #expect(result.pushed == 1 && result.failed == 0)
        let stored = try #require(try await stack.repo.fetch(id: local.id))
        var expected = local; expected.plannedDate = intent == "clear" ? nil : planned
        #expect(stored == expected)
        #expect(await server.remotePlanning() == (intent == "clear" ? "" : WireDate.format(planned)))
        #expect(await server.detailReads == 1)
        #expect(await server.taskWrites == 1)
        #expect(try await stack.queue.all().isEmpty)
    }

    @Test(arguments: ["clear", "value"])
    func representedCurrentIntentWinsOverRemoteAndStaleQueuedPayload(_ intent: String) async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        defer { stack.clearDefaults() }
        var local = task(newer: true, content: opaque)
        local.plannedDate = intent == "clear" ? nil : planned.addingTimeInterval(86_400)
        var stale = local; stale.plannedDate = planned.addingTimeInterval(-86_400)
        try await stack.repo.upsert(local); try await enqueue(stale, in: stack)
        let result = try await stack.engine.push(token: Self.token, owner: "u1")
        #expect(result.pushed == 1 && result.failed == 0)
        #expect(try await stack.repo.fetch(id: local.id) == local)
        #expect(await server.remotePlanning() == WireDate.format(local.plannedDate))
        #expect(await server.detailReads == 0)
        #expect(await server.remoteContent() == opaque)
        #expect(try await stack.queue.all().isEmpty)
    }

    @Test func aKnownClearAcknowledgedDuringTheBodyReadSurvivesCASRecheck() async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        defer { stack.clearDefaults() }
        let local = task(newer: true, content: opaque)
        var edit = local; edit.plannedDate = nil
        let acknowledged = edit, repository = stack.repo
        try await repository.upsert(local); try await enqueue(local, in: stack)
        await server.beforeNextDetail { try await repository.upsert(acknowledged) }
        let result = try await stack.engine.push(token: Self.token, owner: "u1")
        #expect(result.pushed == 1 && result.failed == 0)
        #expect(await server.detailHookRuns == 1)
        #expect(try await repository.fetch(id: local.id) == acknowledged)
        #expect(await server.remotePlanning() == "")
        #expect(try await stack.queue.all().isEmpty)
    }

    @Test(arguments: ["invalid-date", "wrong-owner", "changed-version"])
    func unverifiedPlanningCannotWriteOrConsumeTheQueuedIntent(_ fault: String) async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque),
            planning: fault == "invalid-date" ? "not-a-date" : WireDate.format(planned))
        if fault == "wrong-owner" { await server.overrideDetailOwner("other-owner") }
        if fault == "changed-version" { await server.overrideDetailVersion(WireDate.format(stamp.addingTimeInterval(1))) }
        let stack = try makeStack(server)
        defer { stack.clearDefaults() }
        let local = task(newer: true, content: opaque)
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        if fault == "wrong-owner" {
            var refused = false
            do { _ = try await stack.engine.push(token: Self.token, owner: "u1") }
            catch is SyncIdentityMismatch { refused = true }
            #expect(refused)
        } else {
            let result = try await stack.engine.push(token: Self.token, owner: "u1")
            #expect(result.pushed == 0)
            #expect(result.failed == (fault == "changed-version" ? 0 : 1))
        }
        #expect(try await stack.repo.fetch(id: local.id) == local)
        #expect(await server.taskWrites == 0)
        #expect(await server.taskDeletes == 0)
        let queued = try #require(try await stack.queue.all().first)
        #expect(queued.payload == local && queued.id == "queued-planned")
        #expect(queued.retryCount == (fault == "invalid-date" ? 1 : 0))
    }

    @Test(arguments: ["archive", "trash"])
    func sameVersionLibraryPlanningIsRepairedWithoutQueueOrPlacementChange(_ kind: String) async throws {
        let local = task(content: opaque)
        var remote = local; remote.plannedDate = planned
        let server = try PlannedBackfillServer(library: [libraryItem(remote, kind: kind)])
        let stack = try makeStack(server, version: 5, libraryEnabled: true)
        defer { stack.clearDefaults() }
        try await stack.library.apply(libraryItem(local, kind: kind), owner: "u1", stampedAt: stamp)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil)
        let rows = kind == "archive" ? try await stack.archive.fetchAll() : try await stack.trash.fetchAll()
        #expect(rows == [remote])
        #expect(try await stack.repo.fetchAll().isEmpty)
        #expect(try await stack.queue.all().isEmpty)
        #expect(await server.libraryWrites == 0)
        #expect(await server.taskWrites == 0)
        let changes = try await stack.library.capture(owner: "u1", now: Self.now)
        let change = try #require(changes.first)
        #expect(!change.pending && change.item.kind == kind && change.item.clientUpdatedAt == WireDate.format(stamp))
        #expect(stack.cursor.storedVersion() == 6)
    }

    @Test(arguments: ["archive", "trash"])
    func activeBodyRepairsRichAndPlanningInThePendingLibrarySnapshot(_ kind: String) async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server, libraryEnabled: true)
        defer { stack.clearDefaults() }
        let local = task(content: nil), buriedAt = stamp.addingTimeInterval(60)
        if kind == "archive" { try await stack.archive.archive(local, at: buriedAt) }
        else { try await stack.trash.trash(local, at: buriedAt) }
        try await stack.queue.enqueue(SyncQueueItem(id: "buried-delete", taskId: local.id, operation: .delete,
            timestamp: Int(buriedAt.timeIntervalSince1970 * 1000), payload: kind == "archive" ? local : nil))
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil)
        var expected = local; expected.richContent = opaque; expected.plannedDate = planned
        let rows = kind == "archive" ? try await stack.archive.fetchAll() : try await stack.trash.fetchAll()
        #expect(rows == [expected])
        #expect(try await server.libraryTask() == expected)
        #expect(await server.libraryWrites == 1)
        #expect(await server.detailReads == 1)
        #expect(try await stack.queue.all().isEmpty)
        let changes = try await stack.library.capture(owner: "u1", now: Self.now)
        let allAcknowledged = changes.allSatisfy { !$0.pending }
        #expect(allAcknowledged)
    }

    @Test func aLateArchiveDeleteRepairsPlanningBeforeRemovingTheActiveBody() async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server, libraryEnabled: true)
        defer { stack.clearDefaults() }
        let local = task(content: opaque), buriedAt = stamp.addingTimeInterval(60)
        try await stack.archive.archive(local, at: buriedAt)
        try await stack.queue.enqueue(SyncQueueItem(id: "late-delete", taskId: local.id, operation: .delete,
            timestamp: Int(buriedAt.timeIntervalSince1970 * 1000), payload: local))
        let result = try await stack.engine.push(token: Self.token, owner: "u1")
        #expect(result.pushed == 1 && result.failed == 0)
        var expected = local; expected.plannedDate = planned
        #expect(try await stack.archive.fetchAll() == [expected])
        #expect(await server.taskDeletes == 1)
        #expect(await server.detailReads == 1)
        #expect(try await stack.queue.all().isEmpty)
        let change = try #require(try await stack.library.capture(owner: "u1", now: Self.now).first)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        #expect(try decoder.decode(Task.self, from: Data(change.item.payload.utf8)) == expected)
        #expect(change.pending)
    }

    @Test func restoreRepairsPlanningBeforeItsLibraryTombstoneAndCreate() async throws {
        var remote = task(content: opaque); remote.plannedDate = planned
        let server = try PlannedBackfillServer(library: [libraryItem(remote, kind: "archive")])
        let stack = try makeStack(server, libraryEnabled: true)
        defer { stack.clearDefaults() }
        let local = task(newer: true, content: opaque)
        try await stack.library.apply(libraryItem(local, kind: "archive"), owner: "u1", stampedAt: stamp)
        try await stack.archive.restore(id: local.id)
        try await enqueue(local, in: stack, operation: .create)
        let result = await stack.engine.sync(trigger: .launch)
        #expect(result.error == nil && result.pushed == 1)
        var expected = local; expected.plannedDate = planned
        #expect(try await stack.repo.fetch(id: local.id) == expected)
        #expect(await server.remotePlanning() == WireDate.format(planned))
        #expect(await server.remoteContent() == opaque)
        #expect(try await stack.queue.all().isEmpty)
    }

    @Test func richConflictStillRefusesBeforeAnyPlanningRepair() async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque))
        let stack = try makeStack(server)
        defer { stack.clearDefaults() }
        let local = task(newer: true, content: nil, notes: "Different local notes")
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        var refused = false
        do { _ = try await stack.engine.push(token: Self.token, owner: "u1") }
        catch is RichContentBackfillConflict { refused = true }
        #expect(refused)
        #expect(try await stack.repo.fetch(id: local.id) == local)
        #expect(await server.taskWrites == 0)
        #expect(await server.remotePlanning() == WireDate.format(planned))
        let queued = try #require(try await stack.queue.all().first)
        #expect(queued.payload == local)
    }

    @Test func absentRemotePlanningLeavesAnUnreadRowAndOmitsThePatchKey() async throws {
        let server = try PlannedBackfillServer(task: task(content: opaque), planning: nil)
        let stack = try makeStack(server)
        defer { stack.clearDefaults() }
        let local = task(newer: true, content: opaque)
        try await stack.repo.upsert(local); try await enqueue(local, in: stack)
        let result = try await stack.engine.push(token: Self.token, owner: "u1")
        #expect(result.pushed == 1 && result.failed == 0)
        #expect(try await stack.repo.fetch(id: local.id) == local)
        let bytes = try #require(await server.lastTaskWrite)
        let body = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let fields = try #require(body["data"] as? [String: Any])
        #expect(fields["planned_date"] == nil)
        #expect(try await stack.queue.all().isEmpty)
    }
}
