import Foundation
import Testing
import GSDModel
import GSDStore
import HanlinHostContracts
@testable import GSDHanlinAgent

@MainActor
struct GSDPlannedDateToolTests {
    private func fixture(authorizer: @escaping GSDHanlinHost.WriteAuthorizer = { _ in true }) throws
        -> (TaskStore, GSDHanlinHost, GRDBSyncQueueRepository) {
        let db = try AppDatabase.inMemory()
        let queue = GRDBSyncQueueRepository(db)
        let store = TaskStore(repository: GRDBTaskRepository(db),
            smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db), trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "planned-tool-\(UUID().uuidString)")!,
            syncQueue: queue)
        let namespace = try HanlinConversationNamespace(app: "gsd", account: "planning-tests",
            workspace: "local", space: "tasks")
        let context = HanlinHostContext(namespace: namespace, sceneID: UUID(), generation: UUID())
        return (store, GSDHanlinHost(store: store, context: context, writeAuthorizer: authorizer), queue)
    }

    private func call(_ host: GSDHanlinHost, _ tool: String, _ args: [String: Any],
                      id: String = UUID().uuidString) async throws -> GSDHanlinRemoteToolResult {
        await host.invokeRemoteTool(name: tool,
            argumentsJSON: try JSONSerialization.data(withJSONObject: args), remoteRequestID: id)
    }

    private func object(_ result: GSDHanlinRemoteToolResult) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(result.text.utf8)) as? [String: Any])
    }

    private func queueBytes(_ queue: GRDBSyncQueueRepository) async throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(try await queue.all())
    }

    private func date(_ raw: String) throws -> Date {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return try #require(iso.date(from: raw))
    }

    private func seed(_ store: TaskStore) async throws -> GSDModel.Task {
        let now = try date("2026-12-05T12:00:00.000Z")
        var task = GSDModel.Task(id: "planned-original", title: "Original", urgent: false, important: true,
            createdAt: now, updatedAt: now, dueDate: now.addingTimeInterval(7200), notifyBefore: 15)
        task.plannedDate = now.addingTimeInterval(3600.125)
        task.richContent = #"{"schemaVersion":99,"keep":"original future document"}"#
        try await store.create(task)
        return try #require(try await store.fetchTask(id: task.id))
    }

    @Test func catalogExposesOptionalPlanningAndExplicitClear() throws {
        for name in ["create_task", "update_task"] {
            let spec = try #require(GSDHanlinToolCatalog.specs.first { $0.alias == name })
            let schema = try #require(try JSONSerialization.jsonObject(with: spec.schemaJSON()) as? [String: Any])
            let fields = try #require(schema["properties"] as? [String: Any])
            #expect(fields["planned_at"] != nil)
            #expect((schema["required"] as? [String])?.contains("planned_at") == false)
            #expect((fields["clear_planned"] != nil) == (name == "update_task"))
        }
    }

    @Test func approvedCreateStoresOriginalIDRichContentAndIndependentMillisecondPlanning() async throws {
        let (store, host, queue) = try fixture()
        let result = try await call(host, "create_task", [
            "title": "Plan the document", "planned_at": "2026-12-07T10:11:12.125Z",
            "due_at": "2026-12-08T10:11:12Z", "rich_source": "# Plan\nBring the document",
            "rich_plain_text": "Plan. Bring the document"
        ])
        #expect(!result.isError)
        let reply = try object(result)
        let id = try #require(reply["id"] as? String)
        let saved = try #require(try await store.fetchTask(id: id))
        #expect(try await store.fetchAllTasks().count == 1)
        #expect(saved.plannedDate == (try date("2026-12-07T10:11:12.125Z")))
        #expect(saved.dueDate == (try date("2026-12-08T10:11:12.000Z")))
        #expect(saved.richContent?.isEmpty == false)
        #expect(reply["plannedDate"] as? String == "2026-12-07T10:11:12.125Z")
        #expect(reply["dueDate"] as? String == "2026-12-08T10:11:12Z")
        #expect(try await queue.all().map(\.taskId) == [id])
        let get = try await call(host, "get_task", ["id": id])
        #expect(try object(get)["plannedDate"] as? String == "2026-12-07T10:11:12.125Z")
        let list = try await call(host, "list_tasks", [:])
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(list.text.utf8)) as? [[String: Any]])
        #expect(rows.first?["plannedDate"] as? String == "2026-12-07T10:11:12.125Z")
        #expect(rows.first?["hasRichContent"] as? Bool == true)
        #expect(rows.first?["richContent"] == nil)
    }

    @Test func updateAndOmissionPreserveRichDocumentDueDateAndOriginalIdentity() async throws {
        let (store, host, queue) = try fixture()
        let before = try await seed(store)
        let changed = try await call(host, "update_task", [
            "id": before.id, "planned_at": "2026-12-09T14:15:16.375+02:00"
        ])
        #expect(!changed.isError)
        let saved = try #require(try await store.fetchTask(id: before.id))
        #expect(saved.plannedDate == (try date("2026-12-09T12:15:16.375Z")))
        #expect(saved.richContent == before.richContent)
        #expect(saved.dueDate == before.dueDate && saved.notifyBefore == before.notifyBefore)
        let unrelated = try await call(host, "update_task", ["id": before.id, "title": "Renamed"])
        #expect(!unrelated.isError)
        let renamed = try #require(try await store.fetchTask(id: before.id))
        #expect(renamed.plannedDate == saved.plannedDate && renamed.richContent == before.richContent)
        #expect(try await store.fetchAllTasks().map(\.id) == [before.id])
        #expect(try await queue.all().allSatisfy { $0.taskId == before.id })
    }

    @Test func explicitClearIsDistinctFromOmissionAndDueClear() async throws {
        let (store, host, _) = try fixture()
        let before = try await seed(store)
        let clearDue = try await call(host, "update_task", ["id": before.id, "clear_due": true])
        #expect(!clearDue.isError)
        let noDue = try #require(try await store.fetchTask(id: before.id))
        #expect(noDue.dueDate == nil && noDue.plannedDate == before.plannedDate)
        let restoreDue = try await call(host, "update_task", [
            "id": before.id, "due_at": "2026-12-10T09:00:00Z", "clear_planned": false
        ])
        #expect(!restoreDue.isError)
        #expect(try await store.fetchTask(id: before.id)?.plannedDate == before.plannedDate)
        let clearPlan = try await call(host, "update_task", ["id": before.id, "clear_planned": true])
        #expect(!clearPlan.isError)
        #expect(try object(clearPlan)["plannedDate"] is NSNull)
        let saved = try #require(try await store.fetchTask(id: before.id))
        #expect(saved.plannedDate == nil && saved.hasReadPlannedDate)
        #expect(saved.dueDate == (try date("2026-12-10T09:00:00.000Z")))
        #expect(saved.richContent == before.richContent)
    }

    @Test(arguments: [
        "", "2026-12-07", "2026-12-07T12:00:00", "2026-02-30T12:00:00Z",
        "2025-02-29T12:00:00Z", "2026-13-01T12:00:00Z", "2026-12-00T12:00:00Z",
        "2026-12-07T24:00:00Z", "2026-12-07T12:60:00Z", "2026-12-07T12:00:60Z",
        "2026-12-07T12:00:00+24:00", "2026-12-07T12:00:00+01:60",
        "0001-01-01T00:00:00.000Z", "0001-01-01T01:00:00.000+01:00",
        "+010000-01-01T00:00:00Z", "2026-12-07T12:00:00Z\n"
    ])
    func invalidPlanningRefusesWholeMutationWithoutChangingTaskOrOutbox(_ raw: String) async throws {
        let (store, host, queue) = try fixture()
        let before = try await seed(store)
        let beforeQueue = try await queueBytes(queue)
        let edit = try await call(host, "update_task", [
            "id": before.id, "title": "Must not commit", "planned_at": raw
        ])
        #expect(edit.isError)
        #expect(try await store.fetchTask(id: before.id) == before)
        #expect(try await queueBytes(queue) == beforeQueue)
        let create = try await call(host, "create_task", ["title": "Must not exist", "planned_at": raw])
        #expect(create.isError)
        #expect(try await store.fetchAllTasks().map(\.id) == [before.id])
        #expect(try await queueBytes(queue) == beforeQueue)
    }

    @Test func ambiguousOrWrongTypedPlanningNeverChangesAnyField() async throws {
        let (store, host, queue) = try fixture()
        let before = try await seed(store)
        let beforeQueue = try await queueBytes(queue)
        let invalid: [[String: Any]] = [
            ["planned_at": "2026-12-07T12:00:00Z", "clear_planned": true],
            ["planned_at": NSNull()], ["planned_at": 1_800_000_000],
            ["planned_at": true], ["clear_planned": "true"]
        ]
        for var fields in invalid {
            fields["id"] = before.id; fields["title"] = "Must not commit"
            let result = try await call(host, "update_task", fields)
            #expect(result.isError)
            #expect(try await store.fetchTask(id: before.id) == before)
            #expect(try await queueBytes(queue) == beforeQueue)
        }
    }

    @Test func validLeapDateAndSentinelNeighborKeepOriginalCodecPrecision() async throws {
        let (store, host, _) = try fixture()
        for raw in ["2028-02-29T12:00:00.375Z", "0001-01-01T00:00:00.001Z"] {
            let result = try await call(host, "create_task", ["title": "Representable", "planned_at": raw])
            #expect(!result.isError)
            let reply = try object(result)
            #expect(reply["plannedDate"] as? String == raw)
            let task = try #require(try await store.fetchTask(id: #require(reply["id"] as? String)))
            #expect(task.plannedDate == (try date(raw)))
        }
    }

    @Test func declinedPlanningNeverChangesStorageOrOutbox() async throws {
        let (store, host, queue) = try fixture(authorizer: { _ in false })
        let before = try await seed(store)
        let beforeQueue = try await queueBytes(queue)
        let result = try await call(host, "update_task", [
            "id": before.id, "planned_at": "2026-12-07T12:00:00.125Z"
        ])
        #expect(result.isError)
        #expect(try await store.fetchTask(id: before.id) == before)
        #expect(try await queueBytes(queue) == beforeQueue)
    }

    @Test func replayReturnsOriginalReceiptWithoutSecondTaskOrQueueWrite() async throws {
        let (store, host, queue) = try fixture()
        let args: [String: Any] = ["title": "Once", "planned_at": "2026-12-07T12:00:00.125Z"]
        let result = try await call(host, "create_task", args, id: "planning-create-replay")
        #expect(!result.isError)
        let beforeQueue = try await queueBytes(queue)
        let replay = try await call(host, "create_task", args, id: "planning-create-replay")
        #expect(!replay.isError && replay.text == result.text)
        #expect(try await store.fetchAllTasks().count == 1)
        #expect(try await queueBytes(queue) == beforeQueue)
    }

    @Test func trashAndItsSummaryKeepPlanningPrecisionAndOriginalRichBytes() async throws {
        let (store, host, queue) = try fixture()
        let before = try await seed(store)
        let removed = try await call(host, "delete_task", ["id": before.id])
        #expect(!removed.isError)
        #expect(try await store.fetchTask(id: before.id) == nil)
        let record = try #require(try await store.trashedTasks().first)
        #expect(record.task.id == before.id && record.task.plannedDate == before.plannedDate)
        #expect(record.task.richContent == before.richContent)
        let list = try await call(host, "list_trashed_tasks", [:])
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(list.text.utf8)) as? [[String: Any]])
        #expect(rows.first?["plannedDate"] as? String == "2026-12-05T13:00:00.125Z")
        #expect(rows.first?["richContent"] == nil)
        #expect(rows.first?["hasRichContent"] as? Bool == true)
        #expect(try await queue.all().count == 1)
    }
}
