import Foundation
import Testing
import GSDModel
import GSDStore
import HanlinHostContracts
@testable import GSDHanlinAgent

@MainActor
struct GSDRichContentToolTests {
    private func fixture(authorizer: @escaping GSDHanlinHost.WriteAuthorizer = { _ in true }) throws -> (TaskStore, GSDHanlinHost) {
        let db = try AppDatabase.inMemory()
        let store = TaskStore(repository: GRDBTaskRepository(db),
            smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db), trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "rich-tool-\(UUID().uuidString)")!)
        let namespace = try HanlinConversationNamespace(app: "gsd", account: "rich-tests",
            workspace: "local", space: "tasks")
        let context = HanlinHostContext(namespace: namespace, sceneID: UUID(), generation: UUID())
        return (store, GSDHanlinHost(store: store, context: context, writeAuthorizer: authorizer))
    }

    @Test func approvedCreateAuthorsRichContentInTheCanonicalTask() async throws {
        let (store, host) = try fixture()
        let input: [String: Any] = ["title": "Rich task", "rich_source": "# Plan\nA useful note",
                                    "rich_plain_text": "Plan. A useful note"]
        let result = await host.invokeRemoteTool(name: "create_task",
            argumentsJSON: try JSONSerialization.data(withJSONObject: input), remoteRequestID: "rich-create-test")
        #expect(!result.isError)
        let task = try #require(try await store.fetchAllTasks().first)
        #expect(task.richContent != nil)
        #expect(task.description == "Plan. A useful note")
    }

    @Test func approvedContentEditKeepsReminderMetadata() async throws {
        let (store, host) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = GSDModel.Task(id: "rich-reminder", title: "Reminder", urgent: true, important: true,
            createdAt: now, updatedAt: now, dueDate: now.addingTimeInterval(600), notifyBefore: 15)
        try await store.create(task)
        let input: [String: Any] = ["id": task.id, "source": "# Reminder\nBring the documents",
                                    "plain_text": "Bring the documents"]
        let result = await host.invokeRemoteTool(name: "set_rich_content",
            argumentsJSON: try JSONSerialization.data(withJSONObject: input), remoteRequestID: "rich-edit-test")
        #expect(!result.isError)
        let saved = try #require(try await store.fetchTask(id: task.id))
        #expect(saved.richContent != nil)
        #expect(saved.description == "Bring the documents")
        #expect(saved.dueDate == task.dueDate && saved.notifyBefore == task.notifyBefore)
    }

    @Test func originalCatalogIsDiscoverableBeforeAuthoring() async throws {
        let (_, host) = try fixture()
        let result = await host.invokeRemoteTool(name: "get_rich_content_catalog",
            argumentsJSON: Data("{}".utf8), remoteRequestID: "rich-catalog-test")
        #expect(!result.isError)
        #expect(result.text.contains("openui-lang"))
        #expect(result.text.contains("CheckBoxGroup"))
    }
    @Test func explicitStateResetIsRequiredToReplaceInteractedValues() async throws {
        let (store, host) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = GSDModel.Task(id: "rich-reset", title: "Values", urgent: false, important: true,
                                 createdAt: now, updatedAt: now)
        var document = try GSDRichContent.make(taskID: task.id, source: "Notes", plainText: "Notes")
        document.snapshot.values["checked"] = .bool(true)
        try await store.create(GSDRichContent.applying(document, to: task))
        for reset in [false, true] {
            let result = await host.invokeRemoteTool(name: "set_rich_content",
                argumentsJSON: try JSONSerialization.data(withJSONObject: ["id": task.id, "source": "Changed",
                    "plain_text": "Changed", "reset_state": reset]), remoteRequestID: "reset-\(reset)-test")
            #expect(!result.isError)
            let current = try #require(try await store.fetchTask(id: task.id))
            #expect(try GSDRichContent.document(for: current).snapshot.values.isEmpty == reset)
        }
    }

    @Test func unknownDocumentsSurviveUpdatesAndRequireExplicitClearBeforeReplacement() async throws {
        let (store, host) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var task = GSDModel.Task(id: "future-doc", title: "Future", urgent: false, important: true,
                                 createdAt: now, updatedAt: now)
        task.richContent = "{\"schemaVersion\":99,\"keep\":true}"
        try await store.create(task)
        let renamed = await host.invokeRemoteTool(name: "update_task",
            argumentsJSON: Data(#"{"id":"future-doc","title":"Renamed"}"#.utf8), remoteRequestID: "future-rename")
        #expect(!renamed.isError)
        let rejected = await host.invokeRemoteTool(name: "set_rich_content",
            argumentsJSON: Data(#"{"id":"future-doc","source":"New","plain_text":"New","reset_state":true}"#.utf8),
            remoteRequestID: "future-replace")
        #expect(rejected.isError)
        #expect(try await store.fetchTask(id: task.id)?.richContent == task.richContent)
        let cleared = await host.invokeRemoteTool(name: "set_rich_content",
            argumentsJSON: Data(#"{"id":"future-doc","clear":true}"#.utf8), remoteRequestID: "future-clear")
        #expect(!cleared.isError)
        #expect(try await store.fetchTask(id: task.id)?.richContent == nil)
    }

    @Test func invalidPairsAndOversizedUTF8CannotCreateTasks() async throws {
        let (store, host) = try fixture()
        let inputs: [[String: Any]] = [
            ["title": "Bad pair", "rich_source": "Only source"],
            ["title": "Conflict", "rich_source": "Content", "rich_plain_text": "Readable", "description": "Different"],
            ["title": "Bad reset", "rich_reset_state": true],
            ["title": "UTF8", "rich_source": String(repeating: "א", count: 33000), "rich_plain_text": "Readable"]
        ]
        for (index, input) in inputs.enumerated() {
            let result = await host.invokeRemoteTool(name: "create_task",
                argumentsJSON: try JSONSerialization.data(withJSONObject: input), remoteRequestID: "rich-invalid-\(index)")
            #expect(result.isError)
        }
        #expect(try await store.fetchAllTasks().isEmpty)
    }

    @Test func listSearchUsesFullReadableContentAndOnlyGetReturnsTheDocument() async throws {
        let (store, host) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = GSDModel.Task(id: "rich-search", title: "Long content", urgent: false, important: true,
                                 createdAt: now, updatedAt: now)
        let plain = String(repeating: "a", count: 650) + " searchable distant sentence"
        try await store.create(GSDRichContent.replacing(task: task, source: plain, plainText: plain))
        let list = await host.invokeRemoteTool(name: "list_tasks",
            argumentsJSON: Data(#"{"query":"distant sentence"}"#.utf8), remoteRequestID: "rich-search-list")
        #expect(!list.isError)
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(list.text.utf8)) as? [[String: Any]])
        #expect(rows.count == 1)
        #expect(rows.first?["hasRichContent"] as? Bool == true)
        #expect(rows.first?["richContent"] == nil)
        let get = await host.invokeRemoteTool(name: "get_task",
            argumentsJSON: Data(#"{"id":"rich-search"}"#.utf8), remoteRequestID: "rich-search-get")
        let full = try #require(try JSONSerialization.jsonObject(with: Data(get.text.utf8)) as? [String: Any])
        #expect(full["richContent"] is String)
    }

    @Test func trashSummariesPreserveDeletionStampWithoutCopyingDocumentBodies() async throws {
        let (store, host) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var task = GSDModel.Task(id: "rich-trash", title: "Recoverable", urgent: false, important: true,
                                 createdAt: now, updatedAt: now)
        task.richContent = "{\"schemaVersion\":99,\"preserved\":true}"
        try await store.create(task)
        let removed = await host.invokeRemoteTool(name: "delete_task",
            argumentsJSON: Data(#"{"id":"rich-trash"}"#.utf8), remoteRequestID: "rich-delete-test")
        #expect(!removed.isError)
        let list = await host.invokeRemoteTool(name: "list_trashed_tasks",
            argumentsJSON: Data("{}".utf8), remoteRequestID: "rich-trash-list")
        #expect(!list.isError)
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(list.text.utf8)) as? [[String: Any]])
        let row = try #require(rows.first)
        #expect(row["id"] as? String == task.id)
        #expect(row["deletedAt"] is String)
        #expect(row["hasRichContent"] as? Bool == true)
        #expect(row["richContent"] == nil)
        #expect(try await store.trashedTasks().first?.task.richContent == task.richContent)
    }

    @Test func explicitDescriptionMustMatchFinalProjectedFallback() async throws {
        let (store, host) = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = GSDModel.Task(id: "rich-projection", title: "Contact", urgent: false, important: true,
                                 createdAt: now, updatedAt: now)
        var document = try GSDRichContent.make(taskID: task.id, source: "Notes", plainText: "Notes")
        document.snapshot.values["contact"] = .string("Retained answer")
        try await store.create(GSDRichContent.applying(document, to: task))
        document.source = "Updated"; document.plainText = "Updated"
        let projected = try document.updatingSnapshot(document.snapshot)
        let expected = GSDRichContent.fallback(projected.plainText)
        #expect(expected.contains("Retained answer") && expected != "Updated")
        let invalid = await host.invokeRemoteTool(name: "update_task",
            argumentsJSON: try JSONSerialization.data(withJSONObject: ["id": task.id, "rich_source": "Updated",
                "rich_plain_text": "Updated", "description": "Updated"]), remoteRequestID: "projection-conflict")
        #expect(invalid.isError)
        let valid = await host.invokeRemoteTool(name: "update_task",
            argumentsJSON: try JSONSerialization.data(withJSONObject: ["id": task.id, "rich_source": "Updated",
                "rich_plain_text": "Updated", "description": expected]), remoteRequestID: "projection-matched")
        #expect(!valid.isError)
        #expect(try await store.fetchTask(id: task.id)?.description == expected)
    }

    private actor ApprovalDescriptions {
        var messages: [String] = []
        func approve(_ request: GSDHanlinWriteRequest) -> Bool {
            messages.append(request.description); return true
        }
    }

    @Test func approvalExplainsPreserveResetAndClearDistinctly() async throws {
        let approvals = ApprovalDescriptions()
        let (store, host) = try fixture(authorizer: { await approvals.approve($0) })
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = GSDModel.Task(id: "rich-approval", title: "Choices", urgent: false, important: true,
                                 createdAt: now, updatedAt: now)
        try await store.create(task)
        let inputs: [[String: Any]] = [
            ["id": task.id, "source": "Notes", "plain_text": "Notes"],
            ["id": task.id, "source": "Notes", "plain_text": "Notes", "reset_state": true],
            ["id": task.id, "clear": true]
        ]
        for (index, input) in inputs.enumerated() {
            let result = await host.invokeRemoteTool(name: "set_rich_content",
                argumentsJSON: try JSONSerialization.data(withJSONObject: input), remoteRequestID: "approval-choice-\(index)")
            #expect(!result.isError)
        }
        let messages = await approvals.messages
        #expect(messages.count == 3)
        #expect(messages[0].contains("Keep component values"))
        #expect(messages[1].contains("Reset component values"))
        #expect(messages[2].contains("Remove rich content"))
        #expect(!messages[2].contains("Keep component values"))
    }

}
