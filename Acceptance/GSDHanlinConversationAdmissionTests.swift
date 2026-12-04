import Foundation
import GSDSync
import GSDWire
import GSDStore
import HanlinAgentCore
import HanlinChatCore
import HanlinHostContracts
import Synchronization
import XCTest
@testable import GSDHanlinAgent
@testable import GSDHanlinAdmissionConsumer

@MainActor
final class GSDHanlinConversationAdmissionTests: XCTestCase {
    func testHeldSameAccountSignInHidesScopeAndRecoversOriginalSavedSelection() async throws {
        let defaults = preserveDefaults()
        defer { restoreDefaults(defaults) }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        AdmissionLoginProtocol.configure(owner: "admission-owner-a")
        let (session, transport) = fixture(token: token(owner: "admission-owner-a"))
        defer { AdmissionLoginProtocol.release(); transport.invalidateAndCancel() }
        let original = try XCTUnwrap(scope(session))
        let admission = GSDHanlinConversationAdmission()
        var invalidations = 0
        admission.connect(session: session) { invalidations += 1 }
        defer { admission.disconnect() }
        let originalLease = try XCTUnwrap(lease(admission, session))
        let history = try GSDHanlinConversationHistoryRegistry.history(scope: original, directory: directory)
        let owner = UUID()
        _ = try await history.activate(owner: owner)
        let selection = GSDTaskWorkspaceRequest(presentation: .timeline, title: "Retained plan",
                                                taskIDs: ["task-a", "task-b"])
        try await history.save(.init(messages: [.init(role: .assistant, text: "Your plan")],
                                     workspace: selection), owner: owner).value

        let login = _Concurrency.Task { await session.signInWithEmail("fixture@example.invalid",
                                                         password: "fixture-only", createAccount: false) }
        try await eventually { AdmissionLoginProtocol.isHolding }
        XCTAssertTrue(session.inProgress)
        XCTAssertGreaterThan(invalidations, 0)
        XCTAssertNil(lease(admission, session))
        XCTAssertEqual(session.currentUserID, "admission-owner-a")
        XCTAssertNil(scope(session), "The same account is unavailable while its real sign-in is unresolved")
        XCTAssertNil(scope(session, nativeFixture: true), "A simulator provider fixture must not bypass identity admission")
        AdmissionLoginProtocol.release()
        await login.value

        XCTAssertFalse(session.inProgress)
        let recovered = try XCTUnwrap(scope(session))
        XCTAssertEqual(recovered, original)
        try await eventually { self.lease(admission, session) != nil }
        let recoveredLease = try XCTUnwrap(lease(admission, session))
        XCTAssertEqual(recoveredLease.scope, originalLease.scope)
        XCTAssertNotEqual(recoveredLease, originalLease)
        let stalePresentation = GSDHanlinWorkspacePresentation(admission: originalLease, request: selection)
        XCTAssertNotEqual(stalePresentation.admission, recoveredLease)
        XCTAssertEqual(stalePresentation.request, selection)
        let reopened = try GSDHanlinConversationHistoryRegistry.history(scope: recovered, directory: directory)
        let restored = try await reopened.activate(owner: UUID())
        XCTAssertEqual(restored?.workspace, selection, "Recovery must use the original private history and task IDs")
        XCTAssertEqual(restored?.messages.map(\.text), ["Your plan"])
        XCTAssertEqual(AdmissionLoginProtocol.requestCount, 1)
        XCTAssertFalse(AdmissionLoginProtocol.hadUnexpectedRequest)
    }

    func testPendingSwitchAndSuspendedFreshResolutionNeverBecomeGuest() async throws {
        let defaults = preserveDefaults()
        defer { restoreDefaults(defaults) }
        for failErase in [false, true] {
            UserDefaults.standard.set("admission-owner-a", forKey: "gsd.lastOwnerId")
            AdmissionLoginProtocol.configure(owner: "admission-owner-b")
            let gate = AdmissionEraseGate(fail: failErase)
            let (session, transport) = fixture(token: token(owner: "admission-owner-a"),
                hasTasks: true, erase: { try await gate.run() })
            defer { gate.release(); AdmissionLoginProtocol.release(); transport.invalidateAndCancel() }
            let login = _Concurrency.Task { await session.signInWithEmail("fixture@example.invalid",
                                                             password: "fixture-only", createAccount: false) }
            try await eventually { AdmissionLoginProtocol.isHolding }
            AdmissionLoginProtocol.release()
            await login.value
            XCTAssertNotNil(session.pendingAccountSwitch)
            XCTAssertFalse(session.inProgress)
            XCTAssertNil(scope(session), "A pending account choice is not a guest conversation")
            session.resolveAccountSwitch(.fresh)
            XCTAssertTrue(session.inProgress)
            XCTAssertNil(session.pendingAccountSwitch)
            XCTAssertNil(scope(session), "Claiming the choice must not reopen the guest conversation")
            try await eventually { gate.entered }
            XCTAssertNil(scope(session), "The actual suspended erase/apply phase stays unavailable")
            gate.release()
            try await eventually { !session.inProgress }
            if failErase {
                XCTAssertNotNil(session.lastError)
                XCTAssertEqual(scope(session), GSDHanlinConversationScope(
                    gsdAccountID: nil, provider: "OpenAI", providerAccountID: "admission-profile"))
            } else {
                XCTAssertEqual(session.currentUserID, "admission-owner-b")
                XCTAssertEqual(scope(session), GSDHanlinConversationScope(
                    gsdAccountID: "admission-owner-b", provider: "OpenAI", providerAccountID: "admission-profile"))
            }
            XCTAssertEqual(AdmissionLoginProtocol.requestCount, 1)
            XCTAssertFalse(AdmissionLoginProtocol.hadUnexpectedRequest)
        }
    }

    func testStableGuestIsAvailableButUnresolvedSignedInIdentityIsNot() {
        let defaults = preserveDefaults()
        defer { restoreDefaults(defaults) }
        let (guest, guestTransport) = fixture(token: nil)
        let (invalid, invalidTransport) = fixture(token: "synthetic-invalid-token")
        defer { guestTransport.invalidateAndCancel(); invalidTransport.invalidateAndCancel() }
        XCTAssertEqual(scope(guest), GSDHanlinConversationScope(
            gsdAccountID: nil, provider: "OpenAI", providerAccountID: "admission-profile"))
        XCTAssertTrue(invalid.isSignedIn)
        XCTAssertNil(invalid.currentUserID)
        XCTAssertNil(scope(invalid), "A signed-in identity without an owner must not resolve as guest")
        XCTAssertEqual(AdmissionPresenter.calls.withLock { $0 }, 0)
    }

    func testSameAccountRecoveryCannotApproveThePreviousLiveAgentTurn() async throws {
        let defaults = preserveDefaults()
        defer { restoreDefaults(defaults) }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        AdmissionLoginProtocol.configure(owner: "admission-owner-a")
        let (session, transport) = fixture(token: token(owner: "admission-owner-a"))
        defer { AdmissionLoginProtocol.release(); transport.invalidateAndCancel() }
        let scope = try XCTUnwrap(scope(session))
        let database = try AppDatabase.inMemory()
        let tasks = TaskStore(repository: GRDBTaskRepository(database),
                              smartViewRepository: GRDBSmartViewRepository(database),
                              archiveRepository: GRDBArchiveRepository(database),
                              trashRepository: GRDBTrashRepository(database))
        let pipe = Mutex<AsyncThrowingStream<Data, Error>.Continuation?>(nil)
        var capturedAuthorizer: GSDHanlinHost.WriteAuthorizer?
        let chunk = providerSSE(text: "Waiting for your choice")
        let assistant = try GSDHanlinAssistantState(store: tasks, scope: scope, conversationDirectory: directory) {
            configuration, authorizer in
            capturedAuthorizer = authorizer
            let engine = try HanlinAISDKAgentEngine(configuration: configuration, fetch: { request in
                .init(body: .stream(AsyncThrowingStream { continuation in
                    pipe.withLock { $0 = continuation }
                    continuation.yield(chunk)
                }), urlResponse: HTTPURLResponse(url: request.url!, statusCode: 200,
                    httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!)
            })
            let namespace = try HanlinConversationNamespace(
                app: "gsd", account: scope.accountID, workspace: "local", space: "tasks")
            let context = HanlinHostContext(namespace: namespace, sceneID: UUID(), generation: UUID())
            let identity = HanlinHostSession(conversationID: scope.conversationID, context: context)
            let host = GSDHanlinHost(store: tasks, context: context, writeAuthorizer: authorizer)
            let history = try GSDHanlinConversationHistoryRegistry.history(scope: scope, directory: directory)
            return GSDHanlinAgentBundle(host: host, agent: HanlinAgentSession(
                identity: identity, host: host, engine: engine, store: history.store), identity: identity)
        }
        let admission = GSDHanlinConversationAdmission()
        var cancellation: _Concurrency.Task<Void, Never>?
        admission.connect(session: session) { cancellation = assistant.cancelCurrentRequest() }
        defer { admission.disconnect(); pipe.withLock { $0?.finish() } }
        let oldLease = try XCTUnwrap(lease(admission, session))
        let sending = _Concurrency.Task { @MainActor in
            await assistant.send("Prepare a task", modelID: "fixture", endpoint: "https://fixture.invalid/v1",
                                 credential: "fixture-key", provider: "OpenAI")
        }
        try await eventually { capturedAuthorizer != nil && assistant.messages.last?.text == "Waiting for your choice" }
        let authorize = try XCTUnwrap(capturedAuthorizer)
        let pending = _Concurrency.Task { @MainActor in
            await authorize(.init(tool: "create_task", taskIDs: [], description: "Previous account phase"))
        }
        try await eventually { assistant.pendingApprovalID != nil }
        let oldApproval = try XCTUnwrap(assistant.pendingApprovalID)

        let login = _Concurrency.Task { await session.signInWithEmail("fixture@example.invalid",
                                                         password: "fixture-only", createAccount: false) }
        try await eventually { AdmissionLoginProtocol.isHolding }
        XCTAssertNil(lease(admission, session))
        XCTAssertFalse(assistant.isRunning, "The original live agent is revoked by synchronous identity observation")
        XCTAssertNil(assistant.pendingApprovalID)
        AdmissionLoginProtocol.release()
        await login.value
        try await eventually { self.lease(admission, session) != nil }
        let recovered = try XCTUnwrap(lease(admission, session))
        XCTAssertEqual(recovered.scope, oldLease.scope)
        XCTAssertNotEqual(recovered, oldLease, "Equal account IDs must not re-admit an older callback")
        assistant.resolveApproval(true, approvalID: oldApproval)
        let allowed = await pending.value
        XCTAssertFalse(allowed, "The original SDK authorizer cannot regain an earlier turn's approval")
        await cancellation?.value
        pipe.withLock { $0?.finish() }
        await sending.value

        let reopened = try GSDHanlinAssistantState(store: tasks, scope: recovered.scope, conversationDirectory: directory)
        await reopened.restoreConversation()
        XCTAssertTrue(reopened.isConversationReady)
        XCTAssertNil(reopened.pendingApproval)
        let persistedTasks = try await tasks.fetchAllTasks()
        XCTAssertTrue(persistedTasks.isEmpty, "No task write is dispatched by the stale approval")
        XCTAssertEqual(AdmissionLoginProtocol.requestCount, 1)
        XCTAssertFalse(AdmissionLoginProtocol.hadUnexpectedRequest)
    }

    private func lease(_ admission: GSDHanlinConversationAdmission,
                       _ session: SessionStore) -> GSDHanlinConversationAdmission.Lease? {
        admission.lease(session: session, provider: "OpenAI", providerAccountID: "admission-profile")
    }

    private func providerSSE(text: String) -> Data {
        let event: [String: Any] = [
            "id": "admission-fixture", "object": "chat.completion.chunk", "created": 0, "model": "fixture",
            "choices": [["index": 0, "delta": ["role": "assistant", "content": text], "finish_reason": NSNull()]]
        ]
        let bytes = try! JSONSerialization.data(withJSONObject: event, options: [.sortedKeys])
        return Data(("data: " + String(decoding: bytes, as: UTF8.self) + "\n\n").utf8)
    }

    private func scope(_ session: SessionStore, nativeFixture: Bool = false) -> GSDHanlinConversationScope? {
        GSDHanlinConversationAdmission.scope(session: session, provider: "OpenAI",
            providerAccountID: "admission-profile", isNativeProviderFixture: nativeFixture)
    }

    private func fixture(token: String?, hasTasks: Bool = false,
                         erase: @escaping @MainActor () async throws -> Void = {}) -> (SessionStore, URLSession) {
        let tokens = AdmissionTokens(token)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AdmissionLoginProtocol.self]
        let transport = URLSession(configuration: configuration)
        let auth = AuthService(client: PocketBaseClient(baseURL: "https://admission-fixture.invalid", session: transport),
            presenter: AdmissionPresenter(), tokenStore: tokens,
            config: AuthConfig(baseURL: "https://admission-fixture.invalid",
                               redirectURI: "admission-fixture://callback", callbackScheme: "admission-fixture"))
        return (SessionStore(auth: auth, tokenStore: tokens, coordinator: nil,
                             hasLocalActiveTasks: { hasTasks }, eraseLocal: erase), transport)
    }

    private func preserveDefaults() -> [(String, Any?)] {
        let keys = ["gsd.lastOwnerId", "gsd.accountEmail", "gsd.accountProvider"]
        let saved = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        UserDefaults.standard.set("admission-owner-a", forKey: "gsd.lastOwnerId")
        return saved
    }

    private func restoreDefaults(_ values: [(String, Any?)]) {
        for (key, value) in values {
            if let value { UserDefaults.standard.set(value, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    private func eventually(_ condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition(), ContinuousClock.now < deadline { try await _Concurrency.Task<Never, Never>.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "The original SessionStore phase did not reach its fixture checkpoint")
    }
}

private func token(owner: String) -> String {
    func segment(_ value: [String: Any]) -> String {
        try! JSONSerialization.data(withJSONObject: value).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    return segment(["alg": "none", "typ": "JWT"]) + "." +
        segment(["id": owner, "exp": Date().addingTimeInterval(3_600).timeIntervalSince1970]) + ".fixture"
}

private final class AdmissionTokens: TokenStore, Sendable {
    private let value: Mutex<String?>
    init(_ token: String?) { value = Mutex(token) }
    func load() -> String? { value.withLock { $0 } }
    func save(_ token: String) { value.withLock { $0 = token } }
    func clear() { value.withLock { $0 = nil } }
}

private struct AdmissionPresenter: WebAuthPresenting {
    static let calls = Mutex(0)
    func present(authURL: URL, callbackURLScheme: String) async throws -> URL {
        Self.calls.withLock { $0 += 1 }
        throw URLError(.unsupportedURL)
    }
}

@MainActor
private final class AdmissionEraseGate {
    private let fail: Bool
    private(set) var entered = false
    private var continuation: CheckedContinuation<Void, Never>?
    init(fail: Bool) { self.fail = fail }
    func run() async throws {
        entered = true
        await withCheckedContinuation { continuation = $0 }
        if fail { throw URLError(.cannotWriteToFile) }
    }
    func release() { let current = continuation; continuation = nil; current?.resume() }
}

private final class AdmissionLoginProtocol: URLProtocol, @unchecked Sendable {
    private struct State {
        var owner = ""
        var held: AdmissionLoginProtocol?
        var requests = 0
        var unexpected = false
    }
    private static let storage = Mutex(State())
    static var isHolding: Bool { storage.withLock { $0.held != nil } }
    static var requestCount: Int { storage.withLock { $0.requests } }
    static var hadUnexpectedRequest: Bool { storage.withLock { $0.unexpected } }
    static func configure(owner: String) {
        storage.withLock { state in
            precondition(state.held == nil)
            state = State(owner: owner)
        }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let expected = request.url?.host == "admission-fixture.invalid" &&
            request.url?.path == "/api/collections/users/auth-with-password" && request.httpMethod == "POST"
        let admitted = Self.storage.withLock { state in
            state.requests += 1
            let admitted = expected && state.requests == 1
            state.unexpected = state.unexpected || !admitted
            if admitted { state.held = self }
            return admitted
        }
        if !admitted { client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)) }
    }
    static func release() {
        let value = storage.withLock { state -> (AdmissionLoginProtocol?, String) in
            let result = (state.held, state.owner)
            state.held = nil
            return result
        }
        value.0?.finish(owner: value.1)
    }
    private func finish(owner: String) {
        guard let url = request.url else { return }
        let body: [String: Any] = ["token": token(owner: owner),
            "record": ["id": owner, "email": "fixture@example.invalid"]]
        let data = try! JSONSerialization.data(withJSONObject: body)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {
        Self.storage.withLock { if $0.held === self { $0.held = nil } }
    }
}
