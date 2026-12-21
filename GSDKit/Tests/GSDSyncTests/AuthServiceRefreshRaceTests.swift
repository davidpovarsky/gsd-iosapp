import Testing
import Foundation
@testable import GSDSync
@testable import GSDWire

/// A token refresh is a network round trip, and the session can change while it's out: the user
/// signs out, another account signs in, or a second refresh of the same session answers first.
/// The answer belongs to the token the request was sent with, so it's applied only while that
/// token is still the stored one. After that, the store says what the session is: empty means
/// signed out, and a newer token means a live session whose token the caller should use.
struct AuthServiceRefreshRaceTests {
    final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
        private(set) var token: String?
        init(_ t: String? = nil) { token = t }
        func load() -> String? { token }
        func save(_ t: String) { token = t }
        func clear() { token = nil }
    }

    final class LockedTokenStore: TokenStore, @unchecked Sendable {
        private let lock = NSLock()
        private var token: String?
        init(_ t: String?) { token = t }
        func load() -> String? { lock.withLock { token } }
        func save(_ t: String) { lock.withLock { token = t } }
        func clear() { lock.withLock { token = nil } }
    }

    /// Holds each auth-refresh until two are out, then lets both answer.
    final class BothInFlightExecutor: RequestExecuting, @unchecked Sendable {
        actor Gate {
            private var waiting: [CheckedContinuation<Void, Never>] = []
            private(set) var arrivals = 0
            func arrive() async {
                arrivals += 1
                await withCheckedContinuation { continuation in
                    waiting.append(continuation)
                    if waiting.count == 2 { waiting.forEach { $0.resume() }; waiting = [] }
                }
            }
        }
        let gate = Gate()
        func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            await gate.arrive()
            return (Data(#"{"token":"\#(AuthServiceRefreshRaceTests.refreshed)","record":{"id":"u1","email":"e@x"}}"#.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    /// Answers auth-refresh after running `whileOut`, which stands in for what the user did meanwhile.
    final class MidFlightExecutor: RequestExecuting, @unchecked Sendable {
        var status = 200
        var whileOut: () -> Void = {}
        func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            whileOut()
            let body = status == 200
                ? #"{"token":"\#(AuthServiceRefreshRaceTests.refreshed)","record":{"id":"u1","email":"e@x"}}"#
                : #"{"message":"The request requires valid record authorization token."}"#
            return (Data(body.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    private static let now = Date(timeIntervalSince1970: 1_000_000_000)
    /// Expires 30 seconds after `now`, so `validToken` refreshes it.
    private static let nearExpiry = "eyJhbGciOiJIUzI1NiJ9.eyJpZCI6InUxIiwiZXhwIjoxMDAwMDAwMDMwfQ.sig"

    /// The renewed session. A renewal is applied only when its token names the same account.
    private static let refreshed = "eyJhbGciOiJIUzI1NiJ9.eyJpZCI6InUxIiwiZXhwIjoyMDAwMDAwMDAwfQ.sig"

    private func service(_ store: TokenStore, _ exec: any RequestExecuting) -> AuthService {
        struct NoPresenter: WebAuthPresenting {
            func present(authURL: URL, callbackURLScheme: String) async throws -> URL { throw AuthError.cancelled }
        }
        return AuthService(client: PocketBaseClient(baseURL: "https://api.vinny.io", executor: exec),
                           presenter: NoPresenter(), tokenStore: store, config: .live, now: { Self.now })
    }

    @Test func aRefreshAnswerThatLandsAfterSignOutIsNotSaved() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.whileOut = { store.clear() }
        await #expect(throws: AuthError.notSignedIn) { _ = try await service(store, exec).refresh() }
        #expect(store.token == nil)
    }

    @Test func aRefreshAnswerForAnEndedSessionDoesNotReplaceANewOne() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.whileOut = { store.clear(); store.save("another-account") }
        await #expect(throws: AuthError.sessionChanged) { _ = try await service(store, exec).refresh() }
        #expect(store.token == "another-account")
    }

    // The refusal is for the old token. It isn't the new session's news, so it reads as a change.
    @Test func aRejectedRefreshForAnEndedSessionDoesNotClearANewOne() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.status = 401
        exec.whileOut = { store.clear(); store.save("another-account") }
        await #expect(throws: AuthError.sessionChanged) { _ = try await service(store, exec).refresh() }
        #expect(store.token == "another-account")
    }

    @Test func aRejectedRefreshAfterSignOutReadsAsSignedOut() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.status = 401
        exec.whileOut = { store.clear() }
        #expect(try await service(store, exec).validToken() == nil)
    }

    // A token this service didn't renew itself may belong to anyone, so a request in flight never
    // receives it (`AuthServiceSessionFenceTests`). The session stays, it doesn't read as signed
    // out, and the next request uses it. A sibling renewal through the service is the case below.
    @Test func aTokenSavedByAnotherWriterKeepsTheSessionForTheNextRequest() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.whileOut = { store.save("sibling-refreshed") }
        let auth = service(store, exec)
        await #expect(throws: AuthError.sessionChanged) { _ = try await auth.validToken() }
        #expect(store.token == "sibling-refreshed")
        store.save(Self.refreshed)
        #expect(try await auth.validToken() == Self.refreshed)
    }

    // The same case with two real requests out together. Which one saves first isn't fixed, and
    // both orders must leave both callers with the session's token.
    @Test func twoRefreshesOfOneLiveSessionBothGetAToken() async throws {
        let store = LockedTokenStore(Self.nearExpiry); let exec = BothInFlightExecutor()
        let auth = service(store, exec)
        async let first = auth.validToken()
        async let second = auth.validToken()
        let tokens = try await [first, second]
        #expect(await exec.gate.arrivals == 2)   // both requests were out together
        #expect(tokens == [Self.refreshed, Self.refreshed])
        #expect(store.load() == Self.refreshed)
    }

    @Test func validTokenIsNilWhenSignOutLandsDuringItsRefresh() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.whileOut = { store.clear() }
        #expect(try await service(store, exec).validToken() == nil)
        #expect(store.token == nil)
    }

    // A failed refresh never hands back the token of a session that ended, and the caller doesn't
    // cross into the new account mid-request.
    @Test func aFailedRefreshDoesNotHandBackAnEndedSessionsToken() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        exec.status = 500
        exec.whileOut = { store.clear(); store.save("another-account") }
        await #expect(throws: AuthError.sessionChanged) { _ = try await service(store, exec).validToken() }
        #expect(store.token == "another-account")
    }

    @Test func anUnchangedSessionStillSavesItsRefreshedToken() async throws {
        let store = InMemoryTokenStore(Self.nearExpiry); let exec = MidFlightExecutor()
        #expect(try await service(store, exec).validToken() == Self.refreshed)
        #expect(store.token == Self.refreshed)
    }
}
