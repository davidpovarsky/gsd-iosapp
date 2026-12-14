import Foundation
import GRDB
import GSDModel
import GSDStore
import GSDSync
import GSDWire
import HanlinHostContracts
import Synchronization
import XCTest
@testable import GSDHanlinAgent
@testable import GSDWorkspaceMutationConsumer

/// Compiles the original app identity/session helpers and uses the real SQLite repositories.
/// The trace gate holds a database read, never substitutes task data or task mutation logic.
@MainActor
final class GSDWorkspaceMutationAdmissionTests: XCTestCase {
    func testDelayedOriginalReadsRejectRevokedAccountLeaseBeforeEveryMutation() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for action in WorkspaceFixtureAction.allCases {
            let fixture = try await WorkspaceDatabaseFixture(action: action)
            defer { fixture.close() }
            let (session, tokens, transport) = identity()
            defer { transport.invalidateAndCancel() }
            let presentation = presentationSession(session, roots: ["editable"], defaults: fixture.defaults)
            defer { presentation.disconnect() }
            let oldAdmission = presentation.actionAdmission
            XCTAssertTrue(oldAdmission(), action.rawValue)
            let commands = GSDTaskWorkspaceMutations(store: fixture.store, isActive: oldAdmission)
            let beforeRows = try await fixture.store.fetchAllTasks()
            let beforeQueue = try await fixture.queue.all()
            fixture.gate.arm(holdRead: true)
            let operation = _Concurrency.Task { @MainActor () -> Error? in
                do { try await action.run(commands); return nil } catch { return error }
            }
            try await eventually { fixture.gate.isHolding }
            XCTAssertFalse(fixture.gate.timedOut, "Only the owned SQLite worker may wait")
            // Same MainActor turn: an old A callback must not revive when the final ID is A again.
            session.signOut()
            tokens.save(workspaceFixtureToken(owner: "workspace-owner-a"))
            session.enteredForeground()
            XCTAssertEqual(session.currentUserID, "workspace-owner-a")
            XCTAssertFalse(oldAdmission(), "The original observation must revoke the captured lease")
            fixture.gate.release()
            let error = await operation.value
            XCTAssertEqual(error as? HanlinHostError, .staleContext, action.rawValue)
            XCTAssertFalse(fixture.gate.timedOut, action.rawValue)
            XCTAssertEqual(fixture.gate.writeCount, 0, "Stale \(action.rawValue) must never dispatch a Store write")
            let afterRows = try await fixture.store.fetchAllTasks()
            let afterQueue = try await fixture.queue.all()
            XCTAssertEqual(afterRows, beforeRows, action.rawValue)
            XCTAssertEqual(afterQueue, beforeQueue, "No stale outbox entry: \(action.rawValue)")
            try await eventually { presentation.actionAdmission() }
            XCTAssertFalse(oldAdmission(), "Recovery admits a new callback, not the retained one")
        }
        XCTAssertEqual(WorkspaceRejectNetwork.requestCount, 0)
    }

    func testAlreadyRevokedLeaseDoesNotReadOrWriteTheOriginalRepository() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for action in WorkspaceFixtureAction.allCases {
            let fixture = try await WorkspaceDatabaseFixture(action: action)
            defer { fixture.close() }
            let (session, _, transport) = identity()
            defer { transport.invalidateAndCancel() }
            let presentation = presentationSession(session, roots: nil, defaults: fixture.defaults)
            let commands = GSDTaskWorkspaceMutations(store: fixture.store, isActive: presentation.actionAdmission)
            presentation.disconnect()
            fixture.gate.arm(holdRead: false)
            do {
                try await action.run(commands)
                XCTFail("Already revoked \(action.rawValue) unexpectedly completed")
            } catch { XCTAssertEqual(error as? HanlinHostError, .staleContext, action.rawValue) }
            XCTAssertEqual(fixture.gate.readCount, 0, action.rawValue)
            XCTAssertEqual(fixture.gate.writeCount, 0, action.rawValue)
        }
    }

    func testCapturedPresentationLeaseRejectsRootABAAndDisconnectButKeepsCanonicalRoots() throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        let suite = "GSDWorkspaceAdmission-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (session, _, transport) = identity()
        defer { transport.invalidateAndCancel() }
        let presentation = GSDTaskWorkspacePresentationSession(
            store: GSDTaskWorkspacePresentationStore(defaults: defaults))
        XCTAssertFalse(presentation.actionAdmission(), "An unconnected surface has no action scope")
        connect(presentation, session, roots: ["editable", "prerequisite"])
        let first = presentation.actionAdmission
        XCTAssertTrue(first())
        connect(presentation, session, roots: ["prerequisite", "editable", "editable"])
        XCTAssertTrue(first(), "Root ordering and duplicates do not create another scope")
        connect(presentation, session, roots: ["other"])
        XCTAssertFalse(first())
        let other = presentation.actionAdmission
        XCTAssertTrue(other())
        connect(presentation, session, roots: ["editable", "prerequisite"])
        XCTAssertFalse(first(), "Root A -> B -> A must not revive A's old callback")
        XCTAssertFalse(other())
        let current = presentation.actionAdmission
        XCTAssertTrue(current())
        presentation.disconnect()
        XCTAssertFalse(current())
        XCTAssertFalse(presentation.actionAdmission())
        connect(presentation, session, roots: ["editable", "prerequisite"])
        XCTAssertFalse(current(), "Reconnecting requires a newly captured callback")
        XCTAssertTrue(presentation.actionAdmission())
        presentation.disconnect()
    }

    func testCurrentAndDefaultCompatibleActionsPersistThroughOriginalStoreAndOutbox() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for usesDefault in [false, true] {
            for action in WorkspaceFixtureAction.allCases {
                let fixture = try await WorkspaceDatabaseFixture(action: action)
                defer { fixture.close() }
                let (session, _, transport) = identity()
                defer { transport.invalidateAndCancel() }
                let presentation = presentationSession(session, roots: nil, defaults: fixture.defaults)
                defer { presentation.disconnect() }
                let commands = usesDefault
                    ? GSDTaskWorkspaceMutations(store: fixture.store)
                    : GSDTaskWorkspaceMutations(store: fixture.store, isActive: presentation.actionAdmission)
                fixture.gate.arm(holdRead: false)
                try await action.run(commands)
                XCTAssertGreaterThan(fixture.gate.writeCount, 0, action.rawValue)
                let stored = try await fixture.store.fetchTask(id: "editable")
                let row = try XCTUnwrap(stored)
                XCTAssertEqual(row.description, "Keep original context")
                XCTAssertEqual(row.tags, ["fixture"])
                action.assertChanged(row)
                let queued = try await fixture.queue.all()
                XCTAssertTrue(queued.contains {
                    $0.taskId == row.id && $0.operation == .update && $0.payload == row
                }, "The original Store must enqueue its actual persisted \(action.rawValue) payload")
            }
        }
    }

    func testEditorSaveRejectsRevocationDuringPreparationBeforeCreateAndEdit() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for editing in [false, true] {
            let fixture = try await WorkspaceDatabaseFixture(action: .complete)
            defer { fixture.close() }
            let (session, tokens, transport) = identity()
            defer { transport.invalidateAndCancel() }
            let presentation = presentationSession(session, roots: nil, defaults: fixture.defaults)
            defer { presentation.disconnect() }
            let admission = presentation.actionAdmission
            let operation = TaskEditorSave(store: fixture.store, isActive: admission)
            let original = editing ? try await fixture.store.fetchTask(id: "editable") : nil
            let beforeRows = try await fixture.store.fetchAllTasks()
            let beforeQueue = try await fixture.queue.all()
            let preparation = WorkspaceEditorPreparationGate()
            fixture.gate.arm(holdRead: false)
            let pending = _Concurrency.Task { @MainActor () -> Error? in
                do {
                    _ = try await operation.save(openedAs: original) {
                        await preparation.wait()
                        return Self.editorDraft(original: original)
                    }
                    return nil
                } catch { return error }
            }
            try await eventually { preparation.isHolding }
            session.signOut()
            tokens.save(workspaceFixtureToken(owner: "workspace-owner-a"))
            session.enteredForeground()
            XCTAssertFalse(admission(), "A -> unresolved -> A must revoke the opening editor")
            preparation.release()
            let error = await pending.value
            XCTAssertEqual(error as? HanlinHostError, .staleContext)
            XCTAssertEqual(fixture.gate.writeCount, 0, "No expired editor Store dispatch")
            let afterRows = try await fixture.store.fetchAllTasks()
            let afterQueue = try await fixture.queue.all()
            XCTAssertEqual(afterRows, beforeRows, "Neither create nor edit may write after preparation")
            XCTAssertEqual(afterQueue, beforeQueue, "An expired editor must not enqueue a write")
        }
    }

    func testEditorSaveRejectsRevokedLeaseWithoutPreparingOrWriting() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        let fixture = try await WorkspaceDatabaseFixture(action: .complete)
        defer { fixture.close() }
        let (session, _, transport) = identity()
        defer { transport.invalidateAndCancel() }
        let presentation = presentationSession(session, roots: nil, defaults: fixture.defaults)
        let operation = TaskEditorSave(store: fixture.store, isActive: presentation.actionAdmission)
        presentation.disconnect()
        fixture.gate.arm(holdRead: false)
        var prepared = false
        do {
            _ = try await operation.save(openedAs: nil) {
                prepared = true
                return Self.editorDraft(original: nil)
            }
            XCTFail("An already expired editor must not prepare or save")
        } catch { XCTAssertEqual(error as? HanlinHostError, .staleContext) }
        XCTAssertFalse(prepared)
        XCTAssertEqual(fixture.gate.readCount, 0)
        XCTAssertEqual(fixture.gate.writeCount, 0)
    }

    func testEditorCurrentAndDefaultSavesUseOriginalCreateAndThreeWayMerge() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for usesDefault in [false, true] {
            for editing in [false, true] {
                let fixture = try await WorkspaceDatabaseFixture(action: .complete)
                defer { fixture.close() }
                let (session, _, transport) = identity()
                defer { transport.invalidateAndCancel() }
                let presentation = presentationSession(session, roots: nil, defaults: fixture.defaults)
                defer { presentation.disconnect() }
                let operation = usesDefault
                    ? TaskEditorSave(store: fixture.store)
                    : TaskEditorSave(store: fixture.store, isActive: presentation.actionAdmission)
                let original = editing ? try await fixture.store.fetchTask(id: "editable") : nil
                if editing {
                    _ = try await GSDTaskWorkspaceMutations(store: fixture.store)
                        .setCompleted(id: "editable", completed: true)
                }
                fixture.gate.arm(holdRead: false)
                let saved = try await operation.save(openedAs: original) {
                    Self.editorDraft(original: original)
                }
                XCTAssertTrue(saved)
                let id = original?.id ?? "new-editor-task"
                let stored = try await fixture.store.fetchTask(id: id)
                let row = try XCTUnwrap(stored)
                XCTAssertEqual(row.title, "Prepared editor title")
                XCTAssertEqual(row.description, "Keep original context")
                XCTAssertEqual(row.tags, ["fixture"])
                XCTAssertEqual(row.completed, editing, "Concurrent completion must survive the editor merge")
                XCTAssertGreaterThan(fixture.gate.writeCount, 0)
                let queued = try await fixture.queue.all()
                XCTAssertTrue(queued.contains { $0.taskId == id && $0.payload == row },
                              "The original Store must enqueue its persisted editor payload")
            }
        }
    }

    func testRootEditorRejectsAccountChangeDuringPreparationForCreateAndEdit() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for editing in [false, true] {
            let fixture = try await WorkspaceDatabaseFixture(action: .complete)
            defer { fixture.close() }
            let (session, tokens, transport) = identity()
            defer { transport.invalidateAndCancel() }
            let admission = TaskEditorAccountAdmission(session: session)
            let operation = rootEditorSave(store: fixture.store, admission: admission)
            let original = editing ? try await fixture.store.fetchTask(id: "editable") : nil
            let beforeRows = try await fixture.store.fetchAllTasks()
            let beforeQueue = try await fixture.queue.all()
            let preparation = WorkspaceEditorPreparationGate()
            fixture.gate.arm(holdRead: false)
            let pending = _Concurrency.Task { @MainActor () -> Error? in
                do {
                    _ = try await operation.save(openedAs: original) {
                        await preparation.wait()
                        return Self.editorDraft(original: original)
                    }
                    return nil
                } catch { return error }
            }
            try await eventually { preparation.isHolding }
            session.signOut()
            tokens.save(workspaceFixtureToken(owner: "workspace-owner-a"))
            session.enteredForeground()
            XCTAssertEqual(session.currentUserID, "workspace-owner-a")
            preparation.release()
            let error = await pending.value
            XCTAssertEqual(error as? HanlinHostError, .staleContext,
                           "The same final account cannot revive the opening root editor")
            XCTAssertEqual(fixture.gate.writeCount, 0)
            let afterRows = try await fixture.store.fetchAllTasks()
            let afterQueue = try await fixture.queue.all()
            XCTAssertEqual(afterRows, beforeRows)
            XCTAssertEqual(afterQueue, beforeQueue)
        }
    }

    func testRootEditorRejectsExpiredAccountAndDismissalBeforePreparation() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for accountChanged in [false, true] {
            let fixture = try await WorkspaceDatabaseFixture(action: .complete)
            defer { fixture.close() }
            let (session, _, transport) = identity()
            defer { transport.invalidateAndCancel() }
            let admission = TaskEditorAccountAdmission(session: session)
            let operation = rootEditorSave(store: fixture.store, admission: admission)
            if accountChanged { session.signOut() } else { admission.invalidate() }
            fixture.gate.arm(holdRead: false)
            var prepared = false
            do {
                _ = try await operation.save(openedAs: nil) {
                    prepared = true
                    return Self.editorDraft(original: nil)
                }
                XCTFail("The closed or revoked root editor must not save")
            } catch { XCTAssertEqual(error as? HanlinHostError, .staleContext) }
            XCTAssertFalse(prepared)
            XCTAssertEqual(fixture.gate.readCount, 0)
            XCTAssertEqual(fixture.gate.writeCount, 0)
        }
    }

    func testRootEditorCurrentAccountAndGuestPreserveCreateMergeAndOutbox() async throws {
        let savedDefaults = preserveDefaults()
        defer { restoreDefaults(savedDefaults) }
        for guest in [false, true] {
            for editing in [false, true] {
                let fixture = try await WorkspaceDatabaseFixture(action: .complete)
                defer { fixture.close() }
                let (session, _, transport) = identity()
                defer { transport.invalidateAndCancel() }
                if guest { session.signOut() }
                let admission = TaskEditorAccountAdmission(session: session)
                let operation = rootEditorSave(store: fixture.store, admission: admission)
                let original = editing ? try await fixture.store.fetchTask(id: "editable") : nil
                if editing {
                    try await GSDTaskWorkspaceMutations(store: fixture.store)
                        .setCompleted(id: "editable", completed: true)
                }
                fixture.gate.arm(holdRead: false)
                let saved = try await operation.save(openedAs: original) {
                    Self.editorDraft(original: original)
                }
                XCTAssertTrue(saved)
                let id = original?.id ?? "new-editor-task"
                let stored = try await fixture.store.fetchTask(id: id)
                let row = try XCTUnwrap(stored)
                XCTAssertEqual(row.title, "Prepared editor title")
                XCTAssertEqual(row.description, "Keep original context")
                XCTAssertEqual(row.tags, ["fixture"])
                XCTAssertEqual(row.completed, editing)
                XCTAssertGreaterThan(fixture.gate.writeCount, 0)
                let queued = try await fixture.queue.all()
                XCTAssertTrue(queued.contains { $0.taskId == id && $0.payload == row })
            }
        }
        XCTAssertEqual(WorkspaceRejectNetwork.requestCount, 0)
    }

    private func rootEditorSave(store: TaskStore,
                                admission: TaskEditorAccountAdmission) -> TaskEditorSave {
        #if GSD_ROOT_EDITOR_UNBOUND_CONTROL
        // Reproduce the old root caller's permissive default, with the same real
        // Store and tests. This control is not a baseline app or UI acceptance run.
        return TaskEditorSave(store: store)
        #else
        return TaskEditorSave(store: store, isActive: { admission.isActive })
        #endif
    }

    private static func editorDraft(original: GSDModel.Task?) -> GSDModel.Task {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var result = original ?? GSDModel.Task(id: "new-editor-task", title: "Untitled",
            description: "Keep original context", urgent: false, important: true,
            createdAt: now, updatedAt: now, tags: ["fixture"])
        result.title = "Prepared editor title"
        return result
    }

    private func presentationSession(_ session: SessionStore, roots: [String]?,
                                     defaults: UserDefaults) -> GSDTaskWorkspacePresentationSession {
        let result = GSDTaskWorkspacePresentationSession(
            store: GSDTaskWorkspacePresentationStore(defaults: defaults))
        connect(result, session, roots: roots)
        return result
    }

    private func connect(_ presentation: GSDTaskWorkspacePresentationSession,
                         _ session: SessionStore, roots: [String]?) {
        presentation.connect(identityOwner: ObjectIdentifier(session), rootTaskIDs: roots) { [weak session] in
            guard let session else { return nil }
            return GSDTaskWorkspacePresentationAccount.validated(
                isSignedIn: session.isSignedIn, userID: session.currentUserID,
                inProgress: session.inProgress, hasPendingAccountSwitch: session.pendingAccountSwitch != nil)
        }
    }

    private func identity() -> (SessionStore, WorkspaceTokens, URLSession) {
        let tokens = WorkspaceTokens(workspaceFixtureToken(owner: "workspace-owner-a"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WorkspaceRejectNetwork.self]
        let transport = URLSession(configuration: config)
        let auth = AuthService(client: PocketBaseClient(baseURL: "https://workspace-fixture.invalid", session: transport),
            presenter: WorkspacePresenter(), tokenStore: tokens,
            config: AuthConfig(baseURL: "https://workspace-fixture.invalid",
                               redirectURI: "workspace-fixture://callback", callbackScheme: "workspace-fixture"))
        return (SessionStore(auth: auth, tokenStore: tokens, coordinator: nil), tokens, transport)
    }

    private func preserveDefaults() -> [(String, Any?)] {
        ["gsd.lastOwnerId", "gsd.accountEmail", "gsd.accountProvider"].map {
            ($0, UserDefaults.standard.object(forKey: $0))
        }
    }

    private func restoreDefaults(_ saved: [(String, Any?)]) {
        for (key, value) in saved {
            if let value { UserDefaults.standard.set(value, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    private func eventually(_ condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition(), ContinuousClock.now < deadline {
            try await _Concurrency.Task<Never, Never>.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition(), "The real repository/session did not reach the required checkpoint")
    }
}

private enum WorkspaceFixtureAction: String, CaseIterable {
    case complete, move, dueDate, addDependency, removeDependency

    @MainActor
    func run(_ commands: GSDTaskWorkspaceMutations) async throws {
        switch self {
        case .complete: try await commands.setCompleted(id: "editable", completed: true)
        case .move: try await commands.moveTask(id: "editable", quadrant: .urgentNotImportant)
        case .dueDate: try await commands.setDueDate(id: "editable", date: Self.due)
        case .addDependency: try await commands.addDependency(prerequisiteID: "prerequisite", dependentID: "editable")
        case .removeDependency: try await commands.removeDependency(prerequisiteID: "prerequisite", dependentID: "editable")
        }
    }

    func assertChanged(_ row: GSDModel.Task, file: StaticString = #filePath, line: UInt = #line) {
        switch self {
        case .complete: XCTAssertTrue(row.completed, file: file, line: line)
        case .move: XCTAssertEqual(row.quadrant, .urgentNotImportant, file: file, line: line)
        case .dueDate: XCTAssertEqual(row.dueDate, Self.due, file: file, line: line)
        case .addDependency: XCTAssertEqual(row.dependencies, ["prerequisite"], file: file, line: line)
        case .removeDependency: XCTAssertTrue(row.dependencies.isEmpty, file: file, line: line)
        }
    }

    static let due = Date(timeIntervalSince1970: 1_800_086_400)
}

@MainActor
private final class WorkspaceDatabaseFixture {
    let gate = WorkspaceSQLGate()
    let database: AppDatabase
    let store: TaskStore
    let queue: GRDBSyncQueueRepository
    let defaults: UserDefaults
    private let suite = "GSDWorkspaceDatabase-\(UUID().uuidString)"

    init(action: WorkspaceFixtureAction) async throws {
        let traceGate = gate
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            db.trace(options: .statement) { event in traceGate.visit(event) }
        }
        database = try AppDatabase(try DatabaseQueue(path: ":memory:", configuration: configuration))
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        queue = GRDBSyncQueueRepository(database)
        store = TaskStore(repository: GRDBTaskRepository(database),
            smartViewRepository: GRDBSmartViewRepository(database),
            archiveRepository: GRDBArchiveRepository(database),
            trashRepository: GRDBTrashRepository(database),
            defaults: defaults, feedbackDefaults: defaults,
            clock: { Date(timeIntervalSince1970: 1_800_000_000) }, syncQueue: queue)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var prerequisite = GSDModel.Task(id: "prerequisite", title: "Prerequisite", urgent: false,
            important: true, createdAt: now, updatedAt: now)
        prerequisite.completed = true
        prerequisite.completedAt = now
        try await store.create(prerequisite)
        var row = GSDModel.Task(id: "editable", title: "Editable", urgent: false,
            important: true, createdAt: now, updatedAt: now,
            dependencies: action == .removeDependency ? ["prerequisite"] : [])
        row.description = "Keep original context"
        row.tags = ["fixture"]
        try await store.create(row)
    }

    func close() {
        gate.release()
        try? database.writer.close()
        defaults.removePersistentDomain(forName: suite)
    }
}

private final class WorkspaceSQLGate: Sendable {
    private struct State {
        var armed = false
        var holdNextRead = false
        var holding = false
        var timedOut = false
        var reads = 0
        var writes = 0
    }
    private let state = Mutex(State())
    private let signal = DispatchSemaphore(value: 0)
    var isHolding: Bool { state.withLock { $0.holding } }
    var timedOut: Bool { state.withLock { $0.timedOut } }
    var readCount: Int { state.withLock { $0.reads } }
    var writeCount: Int { state.withLock { $0.writes } }
    func arm(holdRead: Bool) { state.withLock { $0 = State(armed: true, holdNextRead: holdRead) } }
    func release() { signal.signal() }

    func visit(_ event: Database.TraceEvent) {
        guard case .statement(let statement) = event else { return }
        let sql = statement.sql.uppercased()
        let shouldHold = state.withLock { value -> Bool in
            guard value.armed else { return false }
            if sql.hasPrefix("INSERT") || sql.hasPrefix("UPDATE") || sql.hasPrefix("DELETE") {
                value.writes += 1
            }
            guard sql.hasPrefix("SELECT"), sql.contains("FROM \"TASKS\""), sql.contains("\"ID\" = ?") else {
                return false
            }
            value.reads += 1
            guard value.holdNextRead else { return false }
            value.holdNextRead = false
            value.holding = true
            return true
        }
        if shouldHold {
            let result = signal.wait(timeout: .now() + 10)
            state.withLock { $0.holding = false; $0.timedOut = result == .timedOut }
        }
    }
}

private func workspaceFixtureToken(owner: String) -> String {
    func segment(_ value: [String: Any]) -> String {
        try! JSONSerialization.data(withJSONObject: value).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    return segment(["alg": "none", "typ": "JWT"]) + "." +
        segment(["id": owner, "exp": Date().addingTimeInterval(3_600).timeIntervalSince1970]) + ".fixture"
}

private final class WorkspaceTokens: TokenStore, Sendable {
    private let value: Mutex<String?>
    init(_ token: String?) { value = Mutex(token) }
    func load() -> String? { value.withLock { $0 } }
    func save(_ token: String) { value.withLock { $0 = token } }
    func clear() { value.withLock { $0 = nil } }
}

private struct WorkspacePresenter: WebAuthPresenting {
    func present(authURL: URL, callbackURLScheme: String) async throws -> URL {
        throw URLError(.unsupportedURL)
    }
}

private final class WorkspaceRejectNetwork: URLProtocol, @unchecked Sendable {
    static let requests = Mutex(0)
    static var requestCount: Int { requests.withLock { $0 } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.withLock { $0 += 1 }
        client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
    }
    override func stopLoading() {}
}


// Suspends only the editor's preparation boundary; task mutations remain the real Store/SQLite path.
@MainActor
private final class WorkspaceEditorPreparationGate {
    private var continuation: CheckedContinuation<Void, Never>?
    var isHolding: Bool { continuation != nil }

    func wait() async {
        await withCheckedContinuation { continuation = $0 }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}
