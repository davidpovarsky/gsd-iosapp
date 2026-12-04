import Foundation
import GRDB
import GSDModel
import GSDStore
import HanlinAgentCore
import HanlinHostContracts
import HanlinPlatformContracts
import Synchronization
import XCTest
@testable import GSDHanlinAgent

/// Real local Host/Dispatcher calls over the original SQLite repositories.
/// A statement-trace rendezvous controls lookup completion; no task engine is substituted.
@MainActor
final class GSDHanlinLocalAdmissionTests: XCTestCase {
    func testDispatcherInvalidationDuringApprovedLookupDoesNotDispatchAStoreWrite() async throws {
        let fixture = try await LocalHostDatabaseFixture()
        defer { fixture.close() }
        let host = fixture.makeHost()
        let dispatcher = HanlinHostDispatcher(host: host)
        let catalog = try await host.catalog(for: fixture.contextA)
        let beforeRows = try await fixture.store.fetchAllTasks()
        let beforeQueue = try await fixture.queue.all()
        fixture.gate.arm(holdNextRead: true)
        let operation = _Concurrency.Task { @MainActor () -> Result<HanlinHostExecutionResult, Error> in
            do {
                return .success(try await dispatcher.dispatch(
                    alias: "update_task", argumentsJSON: #"{"id":"editable","title":"Revoked edit"}"#,
                    providerCallID: "local-cancel", runID: UUID(), step: 0,
                    session: fixture.session, catalog: catalog, limits: .init()))
            } catch { return .failure(error) }
        }
        defer { fixture.gate.release(); operation.cancel() }
        try await fixture.gate.waitUntilHeld()
        XCTAssertEqual(fixture.approvals.count, 1, "The actual host consent already completed")
        await dispatcher.invalidate(fixture.session)
        XCTAssertFalse(operation.isCancelled, "Exercise explicit SDK -> host cancellation, not Swift Task cancellation")
        fixture.gate.release()
        switch await operation.value {
        case .success: XCTFail("The original SDK must suppress delivery to its revoked session")
        case .failure(let error): XCTAssertEqual(error as? HanlinHostError, .staleContext)
        }
        XCTAssertFalse(operation.isCancelled)
        XCTAssertFalse(fixture.gate.timedOut)
        XCTAssertEqual(fixture.gate.writeCount, 0, "The resumed host must stop before Store dispatch")
        let afterRows = try await fixture.store.fetchAllTasks()
        let afterQueue = try await fixture.queue.all()
        XCTAssertEqual(afterRows, beforeRows)
        XCTAssertEqual(afterQueue, beforeQueue)
        let receipts = await dispatcher.receipts(for: fixture.session)
        XCTAssertEqual(receipts.count, 1, "The original SDK retains the correlated result before suppressing delivery")
        XCTAssertEqual(receipts.first?.effectState, .notDispatched)
    }

    func testContextABADuringLookupCannotReviveOldAdmissionButCurrentHostReplayPersistsOnce() async throws {
        let fixture = try await LocalHostDatabaseFixture()
        defer { fixture.close() }
        let host = fixture.makeHost()
        let original = try await fixture.invocation(host: host, alias: "update_task",
            arguments: #"{"id":"editable","title":"Old phase edit"}"#)
        let beforeRows = try await fixture.store.fetchAllTasks()
        let beforeQueue = try await fixture.queue.all()
        fixture.gate.arm(holdNextRead: true)
        let operation = _Concurrency.Task { try await host.execute(original, progress: { _ in }) }
        defer { fixture.gate.release(); operation.cancel() }
        try await fixture.gate.waitUntilHeld()
        XCTAssertEqual(fixture.approvals.count, 1)
        await host.setContext(fixture.contextB)
        await host.setContext(fixture.contextA)
        XCTAssertFalse(operation.isCancelled)
        fixture.gate.release()
        let refused = try await operation.value
        XCTAssertEqual(refused.effectState, .notDispatched)
        XCTAssertEqual(refused.context, fixture.contextA)
        XCTAssertEqual(fixture.gate.writeCount, 0)
        XCTAssertFalse(fixture.gate.timedOut)
        let afterRows = try await fixture.store.fetchAllTasks()
        let afterQueue = try await fixture.queue.all()
        XCTAssertEqual(afterRows, beforeRows)
        XCTAssertEqual(afterQueue, beforeQueue)

        let current = try await fixture.invocation(host: host, alias: "update_task",
            arguments: #"{"id":"editable","title":"Current phase edit"}"#)
        let accepted = try await host.execute(current, progress: { _ in })
        XCTAssertEqual(accepted.effectState, .confirmedCommitted)
        let persisted = try await fixture.store.fetchTask(id: "editable")
        XCTAssertEqual(persisted?.title, "Current phase edit")
        XCTAssertEqual(persisted?.description, "Preserved context")
        XCTAssertEqual(persisted?.tags, ["fixture"])
        let committedQueue = try await fixture.queue.all()
        let writes = fixture.gate.writeCount
        let approvals = fixture.approvals.count
        // This intentionally re-enters Host.execute, independently of the SDK dispatcher's cache.
        let replay = try await host.execute(current, progress: { _ in })
        XCTAssertEqual(replay, accepted)
        XCTAssertEqual(fixture.approvals.count, approvals)
        XCTAssertEqual(fixture.gate.writeCount, writes)
        let replayQueue = try await fixture.queue.all()
        XCTAssertEqual(replayQueue, committedQueue)

        let currentCatalog = try await host.catalog(for: fixture.contextA)
        let wrongContext = try fixture.invocation(catalog: currentCatalog, alias: "update_task",
            arguments: #"{"id":"editable","title":"Current phase edit"}"#, id: current.request.id,
            session: .init(conversationID: UUID(), context: fixture.contextB))
        let wrongReplay = try await host.execute(wrongContext, progress: { _ in })
        XCTAssertEqual(wrongReplay.effectState, .notDispatched,
                       "A receipt ID does not admit a different context to the current cache")
        XCTAssertEqual(wrongReplay.context, fixture.contextB)
        XCTAssertNotEqual(wrongReplay, accepted)
        XCTAssertEqual(fixture.approvals.count, approvals)
        XCTAssertEqual(fixture.gate.writeCount, writes)

        await host.cancel(current.request.id)
        let committedAfterCancel = try await host.execute(current, progress: { _ in })
        XCTAssertEqual(committedAfterCancel, accepted,
                       "Later cancellation must not relabel a truthful same-context committed receipt")
        XCTAssertEqual(fixture.approvals.count, approvals)
        XCTAssertEqual(fixture.gate.writeCount, writes)
        let finalQueue = try await fixture.queue.all()
        XCTAssertEqual(finalQueue, committedQueue)
    }

    func testLateSuccessfulAndFailedReadsCannotRefillAResetHostReceiptCache() async throws {
        for taskExists in [true, false] {
            let fixture = try await LocalHostDatabaseFixture()
            defer { fixture.close() }
            let host = fixture.makeHost()
            let arguments = taskExists ? #"{"id":"editable"}"# : #"{"id":"missing"}"#
            let invocation = try await fixture.invocation(host: host, alias: "get_task", arguments: arguments)
            fixture.gate.arm(holdNextRead: true)
            let operation = _Concurrency.Task { try await host.execute(invocation, progress: { _ in }) }
            defer { fixture.gate.release(); operation.cancel() }
            try await fixture.gate.waitUntilHeld()
            await host.setContext(fixture.contextB)
            fixture.gate.release()
            let late = try await operation.value
            XCTAssertEqual(late.context, fixture.contextA)
            XCTAssertEqual(late.effectState, .confirmedNoEffect)
            XCTAssertFalse(fixture.gate.timedOut)
            let reads = fixture.gate.readCount
            let repeated = try await host.execute(invocation, progress: { _ in })
            XCTAssertEqual(repeated.effectState, .notDispatched,
                           "The \(taskExists ? "successful" : "failed") old result must not bypass the current context")
            XCTAssertEqual(fixture.gate.readCount, reads, "An old-context request is refused before another lookup")
            XCTAssertEqual(fixture.gate.writeCount, 0)
            XCTAssertEqual(fixture.approvals.count, 0)

            // An initial context check alone cannot hide a stale cache insertion from this probe.
            let currentCatalog = try await host.catalog(for: fixture.contextB)
            let currentSession = HanlinHostSession(conversationID: UUID(), context: fixture.contextB)
            let currentRequest = try fixture.invocation(catalog: currentCatalog, alias: "get_task",
                arguments: #"{"id":"editable"}"#, id: invocation.request.id, session: currentSession)
            let currentResult = try await host.execute(currentRequest, progress: { _ in })
            XCTAssertEqual(currentResult.context, fixture.contextB,
                           "An old epoch's receipt must not occupy a current-context invocation ID")
            XCTAssertEqual(currentResult.effectState, .confirmedNoEffect)
            if case .completed = currentResult.result.outcome {} else {
                XCTFail("The current context must perform its valid original read")
            }
            XCTAssertEqual(fixture.gate.readCount, reads + 1,
                           "A current-context request must read, rather than replay the old epoch's receipt")
        }
    }

    func testPostcommitContextResetPreservesOriginalSDKReceiptAndCommittedOutbox() async throws {
        let fixture = try await LocalHostDatabaseFixture()
        defer { fixture.close() }
        let host = fixture.makeHost()
        let dispatcher = HanlinHostDispatcher(host: host)
        let catalog = try await host.catalog(for: fixture.contextA)
        let run = UUID()
        let providerCallID = "postcommit-reset"
        let arguments = #"{"id":"editable","title":"Committed before reset"}"#
        fixture.gate.arm(holdNextRead: false)
        let commits = LocalHostCounter()
        // Original TaskStore calls onMutation after the atomic row/outbox transaction returns.
        fixture.store.onMutation = {
            commits.increment()
            fixture.gate.holdNextTaskRead()
        }
        defer { fixture.store.onMutation = nil }
        let operation = _Concurrency.Task { @MainActor () -> Result<HanlinHostExecutionResult, Error> in
            do {
                return .success(try await dispatcher.dispatch(
                    alias: "update_task", argumentsJSON: arguments, providerCallID: providerCallID,
                    runID: run, step: 0, session: fixture.session, catalog: catalog, limits: .init()))
            } catch { return .failure(error) }
        }
        defer { fixture.gate.release(); operation.cancel() }
        try await fixture.gate.waitUntilHeld()
        XCTAssertEqual(commits.count, 1, "The held lookup is after the original Store's commit callback")
        XCTAssertGreaterThan(fixture.gate.writeCount, 0)
        // Another original read connection proves the row/outbox before the context reset.
        let committedBeforeReset = try await fixture.store.fetchTask(id: "editable")
        let queuedBeforeReset = try await fixture.queue.all()
        XCTAssertEqual(committedBeforeReset?.title, "Committed before reset")
        let updatesBeforeReset = queuedBeforeReset.filter { $0.taskId == "editable" && $0.operation == .update }
        XCTAssertEqual(updatesBeforeReset.count, 1)
        XCTAssertEqual(updatesBeforeReset.first?.payload, committedBeforeReset)
        await host.setContext(fixture.contextB)
        XCTAssertFalse(operation.isCancelled)
        fixture.gate.release()
        switch await operation.value {
        case .success: XCTFail("The original SDK must suppress delivery after the context reset")
        case .failure(let error): XCTAssertEqual(error as? HanlinHostError, .staleContext)
        }
        XCTAssertFalse(fixture.gate.timedOut)
        let receipts = await dispatcher.receipts(for: fixture.session)
        let receipt = try XCTUnwrap(receipts.first)
        XCTAssertEqual(receipts.count, 1)
        XCTAssertEqual(receipt.effectState, .confirmedCommitted,
                       "A later context reset cannot relabel the original committed write")
        XCTAssertEqual(receipt.context, fixture.contextA)
        XCTAssertEqual(receipt.reconciliationReference, receipt.result.invocationID.rawValue)
        let persisted = try await fixture.store.fetchTask(id: "editable")
        let row = try XCTUnwrap(persisted)
        XCTAssertEqual(row.title, "Committed before reset")
        let queued = try await fixture.queue.all()
        let updates = queued.filter { $0.taskId == row.id && $0.operation == .update }
        XCTAssertEqual(updates.count, 1)
        XCTAssertEqual(updates.first?.payload, row)
        XCTAssertEqual(commits.count, 1)

        let oldRequest = try fixture.invocation(catalog: catalog, alias: "update_task", arguments: arguments,
            id: receipt.result.invocationID, run: run, providerCallID: providerCallID)
        let repeated = try await host.execute(oldRequest, progress: { _ in })
        XCTAssertEqual(repeated.effectState, .notDispatched,
                       "Returning the old committed receipt must not refill the new context's host cache")
        let afterReplay = try await fixture.queue.all()
        XCTAssertEqual(afterReplay, queued)
        XCTAssertEqual(commits.count, 1)
    }
}

@MainActor
private final class LocalHostDatabaseFixture {
    let gate = LocalHostSQLGate()
    let approvals = LocalHostCounter()
    let database: AppDatabase
    let store: TaskStore
    let queue: GRDBSyncQueueRepository
    let contextA: HanlinHostContext
    let contextB: HanlinHostContext
    let session: HanlinHostSession
    private let defaults: UserDefaults
    private let suite = "GSDLocalHostAdmission-\(UUID().uuidString)"
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "GSDLocalHostAdmission-\(UUID().uuidString)")

    init() async throws {
        let traceGate = gate
        var configuration = Configuration()
        configuration.prepareDatabase { db in db.trace(options: .statement) { traceGate.visit($0) } }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        database = try AppDatabase(try DatabasePool(
            path: directory.appending(path: "tasks.sqlite").path, configuration: configuration))
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        queue = GRDBSyncQueueRepository(database)
        store = TaskStore(repository: GRDBTaskRepository(database),
            smartViewRepository: GRDBSmartViewRepository(database),
            archiveRepository: GRDBArchiveRepository(database),
            trashRepository: GRDBTrashRepository(database),
            defaults: defaults, feedbackDefaults: defaults,
            clock: { Date(timeIntervalSince1970: 1_800_000_000) }, syncQueue: queue)
        let namespaceA = try HanlinConversationNamespace(app: "gsd", account: "local-fixture-a", workspace: "local", space: "tasks")
        let namespaceB = try HanlinConversationNamespace(app: "gsd", account: "local-fixture-b", workspace: "local", space: "tasks")
        contextA = .init(namespace: namespaceA, sceneID: UUID(), generation: UUID())
        contextB = .init(namespace: namespaceB, sceneID: UUID(), generation: UUID())
        session = .init(conversationID: UUID(), context: contextA)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var row = GSDModel.Task(id: "editable", title: "Original task", urgent: false, important: true,
                               createdAt: now, updatedAt: now)
        row.description = "Preserved context"
        row.tags = ["fixture"]
        try await store.create(row)
    }

    func makeHost() -> GSDHanlinHost {
        let counter = approvals
        return GSDHanlinHost(store: store, context: contextA) { _ in counter.increment(); return true }
    }

    func invocation(host: GSDHanlinHost, alias: String, arguments: String) async throws -> HanlinHostInvocation {
        let catalog = try await host.catalog(for: contextA)
        return try invocation(catalog: catalog, alias: alias, arguments: arguments)
    }

    func invocation(catalog: HanlinHostCatalog, alias: String, arguments: String,
                    id: HanlinToolInvocationID? = nil, run: UUID = UUID(),
                    providerCallID: String = UUID().uuidString,
                    session overrideSession: HanlinHostSession? = nil) throws -> HanlinHostInvocation {
        let tool = try XCTUnwrap(catalog.tools.first { $0.route.alias == alias })
        let invocationID = try id ?? HanlinToolInvocationID(validating: UUID().uuidString.lowercased())
        let bytes = Data(arguments.utf8)
        let request = HanlinToolInvocationRequest(
            id: invocationID, logicalToolID: tool.route.logicalToolID, aliasUsed: alias,
            descriptorRevision: tool.route.descriptorRevision, routingTableRevision: catalog.revision,
            arguments: try HanlinJSONValue.decodeCanonicalJSON(bytes), origin: .assistantModel,
            idempotencyKey: invocationID.rawValue, deadline: Date().addingTimeInterval(30), limits: try .init())
        return .init(request: request, session: overrideSession ?? session, runID: run, step: 0,
                     providerCallID: providerCallID, writeGuarantee: tool.writeGuarantee,
                     originalArgumentsJSON: bytes)
    }

    func close() {
        gate.release()
        store.onMutation = nil
        try? database.writer.close()
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }
}

private final class LocalHostCounter: Sendable {
    private let value = Mutex(0)
    var count: Int { value.withLock { $0 } }
    func increment() { value.withLock { $0 += 1 } }
}

private final class LocalHostSQLGate: Sendable {
    private enum FixtureError: Error { case lookupCheckpointNotReached }
    private struct State {
        var enabled = false
        var holdNextRead = false
        var didHold = false
        var timedOut = false
        var reads = 0
        var writes = 0
        var waiter: CheckedContinuation<Void, Error>?
    }
    private let state = Mutex(State())
    private let signal = DispatchSemaphore(value: 0)
    var readCount: Int { state.withLock { $0.reads } }
    var writeCount: Int { state.withLock { $0.writes } }
    var timedOut: Bool { state.withLock { $0.timedOut } }

    func arm(holdNextRead: Bool) {
        state.withLock { value in
            precondition(value.waiter == nil)
            value = State(enabled: true, holdNextRead: holdNextRead)
        }
    }

    func holdNextTaskRead() {
        state.withLock { $0.enabled = true; $0.holdNextRead = true }
    }

    func waitUntilHeld() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let reached = state.withLock { value -> Bool in
                if value.didHold { return true }
                precondition(value.waiter == nil)
                value.waiter = continuation
                return false
            }
            if reached { continuation.resume(); return }
            // A failure deadline only; ordering comes from the actual SQLite trace rendezvous.
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [self] in
                let pending = state.withLock { value in
                    let pending = value.waiter
                    value.waiter = nil
                    return pending
                }
                pending?.resume(throwing: FixtureError.lookupCheckpointNotReached)
            }
        }
    }

    func release() { signal.signal() }

    func visit(_ event: Database.TraceEvent) {
        guard case .statement(let statement) = event else { return }
        let sql = statement.sql.uppercased()
        let checkpoint = state.withLock { value -> (Bool, CheckedContinuation<Void, Error>?) in
            guard value.enabled else { return (false, nil) }
            if sql.hasPrefix("INSERT") || sql.hasPrefix("UPDATE") || sql.hasPrefix("DELETE") { value.writes += 1 }
            guard sql.hasPrefix("SELECT"), sql.contains("FROM \"TASKS\""), sql.contains("\"ID\" = ?") else {
                return (false, nil)
            }
            value.reads += 1
            guard value.holdNextRead else { return (false, nil) }
            value.holdNextRead = false
            value.didHold = true
            let pending = value.waiter
            value.waiter = nil
            return (true, pending)
        }
        if checkpoint.0 {
            checkpoint.1?.resume()
            let result = signal.wait(timeout: .now() + 10)
            state.withLock { $0.timedOut = result == .timedOut }
        }
    }
}
