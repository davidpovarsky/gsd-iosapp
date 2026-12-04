import Foundation
import Synchronization
import XCTest
import GSDModel
import GSDStore
import HanlinAgentCore
import HanlinChatCore
import HanlinHostContracts
import HanlinPersistenceAdapters
@testable import GSDHanlinAgent

@MainActor
final class GSDHanlinDashboardProjectionTests: XCTestCase {
    func testDashboardFollowsCanonicalMutationsWithoutAnotherModelRequest() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try fixture()
        let now = Date()
        let task = GSDModel.Task(id: "live-task", title: "תכנון חי", urgent: false, important: true,
                                 createdAt: now, updatedAt: now, dueDate: now.addingTimeInterval(-60),
                                 estimatedMinutes: 25)
        try await store.create(task)
        store.start()
        try await eventually { store.hasLoadedTasks && store.tasks.count == 1 }

        let calls = Mutex(0)
        let tool = Data(Self.toolResponse.utf8)
        let finish = Data(Self.finishResponse.utf8)
        let conversationID = UUID()
        let state = GSDHanlinAssistantState(store: store, conversationID: conversationID) {
            configuration, authorizer in
            let namespace = try HanlinConversationNamespace(
                app: "gsd", account: "visual-dashboard-fixture", workspace: "local", space: "tasks")
            let context = HanlinHostContext(namespace: namespace, sceneID: UUID(), generation: UUID())
            let identity = HanlinHostSession(conversationID: conversationID, context: context)
            let host = GSDHanlinHost(store: store, context: context, writeAuthorizer: authorizer)
            let engine = try HanlinAISDKAgentEngine(configuration: configuration, fetch: { request in
                let call = calls.withLock { value in value += 1; return value }
                let bytes = call == 1 ? tool : finish
                return .init(body: .stream(AsyncThrowingStream { continuation in
                    continuation.yield(bytes)
                    continuation.finish()
                }), urlResponse: HTTPURLResponse(url: request.url!, statusCode: 200,
                    httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!)
            })
            let history = try HanlinPrivateConversationStore(directory: directory)
            return GSDHanlinAgentBundle(host: host, agent: HanlinAgentSession(
                identity: identity, host: host, engine: engine, store: history), identity: identity)
        }

        await state.send("Show my dashboard", modelID: "fixture", endpoint: "https://fixture.invalid/v1",
                         credential: "fixture-key", provider: "OpenAI")
        XCTAssertNil(state.failure)
        XCTAssertNil(state.errorMessage)
        XCTAssertEqual(calls.withLock { $0 }, 2)
        XCTAssertEqual(state.dashboard?.open, 1)
        XCTAssertEqual(state.dashboard?.overdue, 1)
        XCTAssertEqual(state.dashboard?.estimatedOpenMinutes, 25)

        try await GSDTaskWorkspaceMutations(store: store).setCompleted(id: task.id, completed: true)
        try await eventually { store.tasks.first?.completed == true }
        XCTAssertEqual(state.dashboard?.open, 0, "The chart must follow a visual workspace edit")
        XCTAssertEqual(state.dashboard?.completed, 1)
        XCTAssertEqual(state.dashboard?.overdue, 0)
        XCTAssertEqual(state.dashboard?.estimatedOpenMinutes, 0)

        let next = GSDModel.Task(id: "new-live-task", title: "New from another surface",
                                 urgent: true, important: true, createdAt: now, updatedAt: now)
        try await store.create(next)
        try await eventually { store.tasks.count == 2 }
        XCTAssertEqual(state.dashboard?.total, 2)
        XCTAssertEqual(state.dashboard?.open, 1)
        XCTAssertEqual(state.dashboard?.byQuadrant[Quadrant.urgentImportant.rawValue], 1)

        _ = try await store.moveToSaved(next)
        try await eventually { store.tasks.first(where: { $0.id == next.id })?.isSaved == true }
        XCTAssertEqual(state.dashboard?.open, 0)
        XCTAssertEqual(state.dashboard?.saved, 1)
        XCTAssertEqual(calls.withLock { $0 }, 2, "Live rendering must not make another provider request")
        XCTAssertNil(state.pendingApproval)
    }

    func testReopeningPartiallyDeletedWorkspaceKeepsRemainingLiveTasks() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try fixture()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let existing = GSDModel.Task(id: "remaining-task", title: "Remaining", urgent: false, important: true,
                                     createdAt: now, updatedAt: now)
        try await store.create(existing)
        let beforeRestore = try await store.fetchAllTasks()
        let scope = GSDHanlinConversationScope(
            gsdAccountID: "visual-test", provider: "OpenAI", providerAccountID: "fixture")
        let history = try GSDHanlinConversationHistoryRegistry.history(scope: scope, directory: directory)
        let owner = UUID()
        _ = try await history.activate(owner: owner)
        let request = GSDTaskWorkspaceRequest(
            presentation: .network, title: "Live plan", taskIDs: ["remaining-task", "deleted-task"])
        let messages = [GSDHanlinMessage(role: .assistant, text: "Your plan")]
        try await history.save(.init(messages: messages, workspace: request), owner: owner).value

        let reopened = try GSDHanlinAssistantState(store: store, scope: scope, conversationDirectory: directory)
        await reopened.restoreConversation()

        XCTAssertEqual(reopened.workspace, request, "One deletion must not hide the entire remaining plan")
        let rows = try await store.fetchAllTasks()
        XCTAssertEqual(reopened.workspace?.visibleTasks(in: rows).map(\.id), [existing.id])
        XCTAssertEqual(rows, beforeRestore, "Restoring a visual request must never change stored tasks")
        XCTAssertEqual(reopened.messages, messages)
        XCTAssertNil(reopened.pendingApproval)
    }


    func testProjectionPreservesOriginalMetricSemanticsAndToolEncoding() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let overdue = GSDModel.Task(id: "overdue", title: "Overdue", urgent: false, important: true,
                                    createdAt: now, updatedAt: now, dueDate: now.addingTimeInterval(-1),
                                    estimatedMinutes: 25)
        let dueNow = GSDModel.Task(id: "due-now", title: "Due now", urgent: true, important: true,
                                   createdAt: now, updatedAt: now, dueDate: now)
        var completed = overdue
        completed.id = "completed"
        completed.completed = true
        var saved = overdue
        saved.id = "saved"
        saved.savedAt = now
        var completedSaved = saved
        completedSaved.id = "completed-saved"
        completedSaved.completed = true
        let projection = GSDHanlinDashboard(
            tasks: [overdue, dueNow, completed, saved, completedSaved], now: now)
        XCTAssertEqual(projection.total, 5)
        XCTAssertEqual(projection.open, 2)
        XCTAssertEqual(projection.completed, 2)
        XCTAssertEqual(projection.saved, 2)
        XCTAssertEqual(projection.overdue, 1, "An exact due-date boundary is not overdue")
        XCTAssertEqual(projection.estimatedOpenMinutes, 25)
        XCTAssertEqual(projection.byQuadrant, [
            Quadrant.notUrgentImportant.rawValue: 1,
            Quadrant.urgentImportant.rawValue: 1
        ])
        let data = try JSONEncoder().encode(projection)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set([
            "total", "open", "completed", "overdue", "saved", "estimatedOpenMinutes", "byQuadrant"
        ]), "The original get_dashboard JSON contract must remain unchanged")
        let decoded = try JSONDecoder().decode(GSDHanlinDashboard.self, from: data)
        XCTAssertEqual(decoded.buckets(mode: "status").map(\.value), [2, 2, 2])
        XCTAssertEqual(decoded.byQuadrant, projection.byQuadrant)
    }


    func testBucketNavigationUsesCanonicalIDsAndKeepsDependencyContext() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let prerequisite = GSDModel.Task(id: "saved-prerequisite", title: "Context", urgent: false,
            important: true, createdAt: now, updatedAt: now, savedAt: now)
        let open = GSDModel.Task(id: "open", title: "Open", urgent: true, important: true,
            createdAt: now, updatedAt: now, dependencies: [prerequisite.id])
        let completed = GSDModel.Task(id: "completed", title: "Completed", urgent: true, important: true,
            completed: true, createdAt: now, updatedAt: now)
        let rows = [prerequisite, open, completed]
        let selected = try XCTUnwrap(GSDHanlinDashboard.workspaceRequest(
            bucket: "Open", mode: "status", tasks: rows))
        XCTAssertEqual(selected.presentation, .table)
        XCTAssertEqual(selected.taskIDs, [open.id])
        XCTAssertEqual(selected.visibleTasks(in: rows).map(\.id), [prerequisite.id, open.id])
        XCTAssertEqual(GSDHanlinDashboard.workspaceRequest(
            bucket: "Completed", mode: "status", tasks: rows)?.taskIDs, [completed.id])
        XCTAssertEqual(GSDHanlinDashboard.workspaceRequest(
            bucket: "Saved", mode: "status", tasks: rows)?.taskIDs, [prerequisite.id])
        XCTAssertEqual(GSDHanlinDashboard.workspaceRequest(
            bucket: Quadrant.urgentImportant.rawValue, mode: "quadrant", tasks: rows)?.taskIDs, [open.id])
        var moved = open
        moved.urgent = false
        let current = [prerequisite, moved, completed]
        let empty = try XCTUnwrap(GSDHanlinDashboard.workspaceRequest(
            bucket: Quadrant.urgentImportant.rawValue, mode: "quadrant", tasks: current))
        XCTAssertEqual(empty.taskIDs, [])
        XCTAssertTrue(empty.visibleTasks(in: current).isEmpty, "An emptied bucket must not open every task")
        XCTAssertNil(GSDHanlinDashboard.workspaceRequest(bucket: "Unavailable", mode: "status", tasks: rows))
        XCTAssertNil(GSDHanlinDashboard.workspaceRequest(bucket: "Unavailable", mode: "quadrant", tasks: rows))
    }

    private func fixture() throws -> TaskStore {
        let database = try AppDatabase.inMemory()
        return TaskStore(repository: GRDBTaskRepository(database),
                         smartViewRepository: GRDBSmartViewRepository(database),
                         archiveRepository: GRDBArchiveRepository(database),
                         trashRepository: GRDBTrashRepository(database),
                         syncQueue: GRDBSyncQueueRepository(database))
    }

    private func eventually(_ predicate: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !predicate(), ContinuousClock.now < deadline {
            try await _Concurrency.Task<Never, Never>.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(predicate(), "The canonical store observation did not reach its expected state")
    }

    private static let toolResponse = #"""
    data: {"id":"visual-tool","object":"chat.completion.chunk","created":0,"model":"fixture","choices":[{"index":0,"delta":{"role":"assistant","tool_calls":[{"index":0,"id":"dashboard-call","type":"function","function":{"name":"get_dashboard","arguments":"{}"}}]},"finish_reason":null}]}

    data: {"id":"visual-tool","object":"chat.completion.chunk","created":0,"model":"fixture","choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}

    data: [DONE]


    """#

    private static let finishResponse = #"""
    data: {"id":"visual-finish","object":"chat.completion.chunk","created":0,"model":"fixture","choices":[{"index":0,"delta":{"role":"assistant","content":"Here is your live dashboard."},"finish_reason":null}]}

    data: {"id":"visual-finish","object":"chat.completion.chunk","created":0,"model":"fixture","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}

    data: [DONE]


    """#
}
