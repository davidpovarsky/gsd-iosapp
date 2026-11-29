import Foundation
import Testing
import GSDModel
import GSDStore
import HanlinHostContracts
@testable import GSDHanlinAgent

@MainActor
struct GSDRichContentToolTests {
    private func fixture() throws -> (TaskStore, GSDHanlinHost) {
        let db = try AppDatabase.inMemory()
        let store = TaskStore(repository: GRDBTaskRepository(db),
            smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db), trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "rich-tool-\(UUID().uuidString)")!)
        let namespace = try HanlinConversationNamespace(app: "gsd", account: "rich-tests",
            workspace: "local", space: "tasks")
        let context = HanlinHostContext(namespace: namespace, sceneID: UUID(), generation: UUID())
        return (store, GSDHanlinHost(store: store, context: context, writeAuthorizer: { _ in true }))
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
        #expect(result.text.contains("Checkbox"))
    }
}
