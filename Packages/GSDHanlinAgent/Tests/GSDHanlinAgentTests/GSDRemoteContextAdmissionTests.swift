import Foundation
import Testing
import GSDModel
import GSDStore
import HanlinHostContracts
@testable import GSDHanlinAgent

@MainActor
struct GSDRemoteContextAdmissionTests {
    private actor ApprovalGate {
        private(set) var entered = false
        private var released = false
        private var waiting: CheckedContinuation<Bool, Never>?
        func approve(_ request: GSDHanlinWriteRequest) async -> Bool {
            entered = true
            if released { return true }
            return await withCheckedContinuation { waiting = $0 }
        }
        func release() {
            released = true
            let continuation = waiting; waiting = nil
            continuation?.resume(returning: true)
        }
    }

    private func fixture(_ gate: ApprovalGate) throws
        -> (TaskStore, GRDBSyncQueueRepository, GSDHanlinHost, HanlinHostContext) {
        let db = try AppDatabase.inMemory()
        let queue = GRDBSyncQueueRepository(db)
        let store = TaskStore(repository: GRDBTaskRepository(db),
            smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db), trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "remote-context-\(UUID().uuidString)")!, syncQueue: queue)
        let namespace = try HanlinConversationNamespace(app: "gsd", account: "original",
            workspace: "local", space: "tasks")
        let context = HanlinHostContext(namespace: namespace, sceneID: UUID(), generation: UUID())
        let host = GSDHanlinHost(store: store, context: context) { await gate.approve($0) }
        return (store, queue, host, context)
    }

    private func reachedApproval(_ gate: ApprovalGate) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !(await gate.entered), ContinuousClock.now < deadline {
            await _Concurrency.Task<Never, Never>.yield()
        }
        return await gate.entered
    }

    @Test(arguments: ["generation", "account", "return-to-identical", "same-context-reset"])
    func revokedRemoteApprovalCannotWriteOrRefillNewContextReceipt(_ change: String) async throws {
        let gate = ApprovalGate()
        let (store, queue, host, original) = try fixture(gate)
        let requestID = "remote-context-boundary-\(change)"
        let pending = _Concurrency.Task {
            await host.invokeRemoteTool(name: "create_task",
                argumentsJSON: Data(#"{"title":"Stale request"}"#.utf8), remoteRequestID: requestID)
        }
        let entered = await reachedApproval(gate)
        if !entered { await gate.release(); _ = await pending.value }
        try #require(entered)
        let otherNamespace = try HanlinConversationNamespace(app: "gsd", account: "different",
            workspace: "local", space: "tasks")
        switch change {
        case "generation":
            await host.setContext(.init(namespace: original.namespace,
                sceneID: original.sceneID, generation: UUID()))
        case "account":
            await host.setContext(.init(namespace: otherNamespace,
                sceneID: original.sceneID, generation: UUID()))
        case "return-to-identical":
            await host.setContext(.init(namespace: otherNamespace,
                sceneID: original.sceneID, generation: UUID()))
            await host.setContext(original)
        default: await host.setContext(original)
        }
        await gate.release()
        let revoked = await pending.value
        #expect(revoked.isError)
        #expect(!revoked.text.localizedCaseInsensitiveContains("uncertain"))
        #expect(try await store.fetchAllTasks().isEmpty)
        #expect(try await queue.all().isEmpty)

        // An old invocation must not repopulate receipts cleared by the context reset.
        let current = await host.invokeRemoteTool(name: "create_task",
            argumentsJSON: Data(#"{"title":"Current request"}"#.utf8), remoteRequestID: requestID)
        #expect(!current.isError)
        let rows = try await store.fetchAllTasks()
        #expect(rows.count == 1 && rows.first?.title == "Current request")
        let writes = try await queue.all()
        #expect(writes.count == 1 && writes.first?.payload?.title == "Current request")
    }

    @Test func unchangedContextCommitsAndReplaysItsOriginalReceipt() async throws {
        let gate = ApprovalGate()
        let (store, queue, host, _) = try fixture(gate)
        let requestID = "remote-context-current-control"
        let args = Data(#"{"title":"Current approved task"}"#.utf8)
        let pending = _Concurrency.Task {
            await host.invokeRemoteTool(name: "create_task", argumentsJSON: args, remoteRequestID: requestID)
        }
        let entered = await reachedApproval(gate)
        await gate.release()
        let first = await pending.value
        #expect(entered && !first.isError)
        let before = try await queue.all()
        let replay = await host.invokeRemoteTool(name: "create_task",
            argumentsJSON: args, remoteRequestID: requestID)
        #expect(!replay.isError && replay.text == first.text)
        #expect(try await store.fetchAllTasks().count == 1)
        #expect(try await queue.all() == before)
    }

    @Test func cancelledWaitStillRefusesBeforeCanonicalWrite() async throws {
        let gate = ApprovalGate()
        let (store, queue, host, _) = try fixture(gate)
        let pending = _Concurrency.Task {
            await host.invokeRemoteTool(name: "create_task",
                argumentsJSON: Data(#"{"title":"Cancelled"}"#.utf8),
                remoteRequestID: "remote-context-cancel-control")
        }
        let entered = await reachedApproval(gate)
        pending.cancel()
        await gate.release()
        let result = await pending.value
        #expect(entered && result.isError)
        #expect(try await store.fetchAllTasks().isEmpty)
        #expect(try await queue.all().isEmpty)
    }
}
