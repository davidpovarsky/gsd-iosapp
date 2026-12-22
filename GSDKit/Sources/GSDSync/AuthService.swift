import Foundation
import Synchronization
import GSDWire

/// Stateful-PKCE auth orchestration over the injected seams. PKCE values remain local
/// to each attempt; copies share a session fence so late completions cannot undo a newer intent.
public struct AuthService: Sendable {
    private let client: PocketBaseClient
    private let presenter: WebAuthPresenting
    private let tokenStore: TokenStore
    private let config: AuthConfig
    private let refreshSkew: TimeInterval
    private let now: @Sendable () -> Date
    private let sessionState: SessionState
    private let onSessionRefused: @Sendable () -> Void

    private final class SessionState: Sendable {
        let value: Mutex<Session>
        init(token: String?) { value = Mutex(Session(token: token)) }
    }

    private struct Session: Sendable {
        var revision: UInt64 = 0
        var token: String?
        var renewalSequence: UInt64 = 0
        var renewal: AuthResult?
    }

    private struct SessionLease: Sendable {
        let revision: UInt64
        let token: String?
        let renewalSequence: UInt64
    }

    /// Refresh proactively while a PocketBase token still has days of validity left.
    ///
    /// `onSessionRefused` runs each time this service forgets a token because the server refused
    /// it, whoever asked: a sync, the realtime connection, or a health read. The App marks the
    /// ended session there, so the notice doesn't depend on the caller.
    public init(client: PocketBaseClient, presenter: WebAuthPresenting, tokenStore: TokenStore,
                config: AuthConfig, refreshSkew: TimeInterval = 7 * 24 * 60 * 60,
                now: @escaping @Sendable () -> Date = { Date() },
                onSessionRefused: @escaping @Sendable () -> Void = {}) {
        self.client = client; self.presenter = presenter; self.tokenStore = tokenStore
        self.config = config; self.refreshSkew = refreshSkew; self.now = now
        sessionState = SessionState(token: tokenStore.load())
        self.onSessionRefused = onSessionRefused
    }

    public func signIn(provider: String) async throws -> AuthResult {
        try _Concurrency.Task.checkCancellation()
        let lease = captureSession(startingSignIn: true)
        let methods = try await client.authMethods()
        try requireCurrent(lease)
        guard let p = methods.providers.first(where: { $0.name == provider }) else {
            throw AuthError.providerNotFound(provider)
        }
        let authURL = try buildAuthURL(p.authURL, redirectURI: config.redirectURI)
        let callback = try await presenter.present(authURL: authURL, callbackURLScheme: config.callbackScheme)
        try requireCurrent(lease)
        let (code, state) = parseCallback(callback)
        guard state == p.state else { throw AuthError.stateMismatch }
        guard let code else { throw AuthError.missingCode }
        let result = try await client.authWithOAuth2(
            provider: provider, code: code, codeVerifier: p.codeVerifier, redirectURL: config.redirectURI)
        try replaceToken(result.token, expecting: lease, advanceRevision: true)
        return result
    }

    /// Display only providers actually configured by our account server.
    public func enabledOAuthProviders() async -> [String] {
        (try? await client.authMethods().providers.map(\.name)) ?? []
    }

    public func signInWithEmail(_ email: String, password: String) async throws -> AuthResult {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@"), address.utf8.count <= 254,
              !password.isEmpty, password.count <= 128 else { throw AuthError.invalidCredentials }
        try _Concurrency.Task.checkCancellation()
        let lease = captureSession(startingSignIn: true)
        let result = try await client.authWithPassword(email: address, password: password)
        try replaceToken(result.token, expecting: lease, advanceRevision: true)
        return result
    }

    public func createAccountWithEmail(_ email: String, password: String) async throws -> AuthResult {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@"), address.utf8.count <= 254,
              password.count >= 10, password.count <= 128 else { throw AuthError.invalidCredentials }
        try _Concurrency.Task.checkCancellation()
        let lease = captureSession(startingSignIn: true)
        let result = try await client.registerPasswordAccount(email: address, password: password)
        try replaceToken(result.token, expecting: lease, advanceRevision: true)
        return result
    }

    public func signOut() {
        sessionState.value.withLock { state in
            state.revision &+= 1
            state.token = nil; state.renewal = nil
            tokenStore.clear()
        }
    }

    /// Install an already validated token after the user resolves the pending-account dialog.
    /// Keeping this boundary shared with sign-out also fences a byte-identical reauthentication.
    public func adoptSessionToken(_ token: String) {
        sessionState.value.withLock { state in
            state.revision &+= 1
            state.token = token; state.renewal = nil
            tokenStore.save(token)
        }
    }

    /// Forget a token the server refused, so the device reads as signed out and Settings offers
    /// sign-in again. Only that token goes: a sign-in may have stored a newer one while the refusal
    /// was on its way. If the store is already empty, the user signed out first, and there's no
    /// ended session to report. The revision advances with it, so no captured lease outlives it.
    public func forget(refusedToken: String) {
        let forgotten = sessionState.value.withLock { state -> Bool in
            guard tokenStore.load() == refusedToken else { return false }
            state.revision &+= 1
            state.token = nil; state.renewal = nil
            tokenStore.clear()
            return true
        }
        if forgotten { onSessionRefused() }
    }

    /// The signed-in PocketBase user id from the STORED token (no validation, no refresh).
    public func currentUserId() -> String? {
        tokenStore.load().flatMap { JWT.userId($0) }
    }

    /// Transient renewal failure may use the old token only while its exact session is still current.
    /// A sign-out during the renewal reads as signed out (nil). A token this service didn't renew
    /// itself throws `sessionChanged`: a caller never receives another session's token mid-request,
    /// and its next request starts from the new session.
    public func validToken() async throws -> String? {
        try await validToken(for: captureSession())
    }

    private func validToken(for lease: SessionLease) async throws -> String? {
        try _Concurrency.Task.checkCancellation()
        guard let token = lease.token else { return nil }
        if let renewed = try currentRenewal(for: lease) { return renewed.token }
        guard JWT.expiresWithin(refreshSkew, of: token, now: now()) else { return token }
        do {
            return try await refresh(for: lease).token
        } catch AuthError.notSignedIn {
            return nil
        } catch {
            try _Concurrency.Task.checkCancellation()
            if error is CancellationError || error is AuthError { throw error }
            // The refused token is already forgotten, so the lease check below would answer
            // `notSignedIn` and hide the refusal.
            if Self.isSessionRefusal(error) { throw error }
            let fallback = try sessionState.value.withLock { state -> String? in
                if let renewed = try renewal(for: lease, in: state) { return renewed.token }
                return JWT.expiresWithin(0, of: token, now: now()) ? nil : token
            }
            if let fallback { return fallback }
            throw error
        }
    }

    public func deleteAccountViaRoute() async throws {
        try await deleteAuthed(path: "/api/gsd/account", starting: captureSession())
    }

    /// Fallback after the caller has erased this account's remote tasks.
    public func deleteAccount() async throws {
        let lease = captureSession()
        guard let token = lease.token, let id = JWT.userId(token) else { throw AuthError.notSignedIn }
        try await deleteAuthed(path: "/api/collections/users/records/\(id)", starting: lease)
    }

    private func deleteAuthed(path: String, starting lease: SessionLease) async throws {
        guard lease.token.flatMap({ JWT.userId($0) }) != nil,
              let token = try await validToken(for: lease) else { throw AuthError.notSignedIn }
        let deletion = captureSession()
        guard deletion.revision == lease.revision, deletion.token == token else { throw AuthError.cancelled }
        try requireCurrent(deletion)
        do {
            try await client.sendNoContent(client.authedRequest(path: path, method: "DELETE", token: token))
            try replaceToken(nil, expecting: deletion)
        } catch {
            try requireCurrent(deletion)
            if Self.isAuthRejection(error) { try replaceToken(nil, expecting: deletion) }
            throw error
        }
    }

    /// A renewal belongs to the session used for its request, including its rejection path.
    /// Only a 401 ends the session. A 403 more likely comes from something in front of the server,
    /// so it's transient here, as a network failure is. When the session changed while the request
    /// was out, this throws what the store says now: `notSignedIn` or `sessionChanged`.
    @discardableResult
    public func refresh() async throws -> AuthResult {
        try await refresh(for: captureSession())
    }

    private func refresh(for lease: SessionLease) async throws -> AuthResult {
        guard let token = lease.token else { throw AuthError.notSignedIn }
        if let renewed = try currentRenewal(for: lease) { return renewed }
        do {
            let result = try await client.authRefresh(token: token)
            if let owner = JWT.userId(token) {
                guard result.record.id == owner, JWT.userId(result.token) == owner else {
                    throw AuthError.stateMismatch
                }
            }
            return try commitRenewal(result, expecting: lease)
        } catch {
            if error is AuthError || error is CancellationError {
                _ = try currentRenewal(for: lease)
                throw error
            }
            if let renewed = try currentRenewal(for: lease) { return renewed }
            if Self.isSessionRefusal(error) {
                try replaceToken(nil, expecting: lease)
                onSessionRefused()
            }
            throw error
        }
    }

    private func captureSession(startingSignIn: Bool = false) -> SessionLease {
        sessionState.value.withLock { state in
            let token = tokenStore.load()
            if startingSignIn || token != state.token {
                state.revision &+= 1
                state.renewal = nil
            }
            state.token = token
            return SessionLease(revision: state.revision, token: token,
                                renewalSequence: state.renewalSequence)
        }
    }

    /// Only this service's authenticated renewals can advance a captured lease. The current
    /// token must still match that proven result; an external write is never accepted by owner ID.
    private func renewal(for lease: SessionLease, in state: Session) throws -> AuthResult? {
        guard state.revision == lease.revision, tokenStore.load() == state.token else { throw sessionChange() }
        if state.renewalSequence != lease.renewalSequence {
            guard let result = state.renewal, result.token == state.token else { throw sessionChange() }
            return result
        }
        guard state.token == lease.token else { throw sessionChange() }
        return nil
    }

    private func currentRenewal(for lease: SessionLease) throws -> AuthResult? {
        try _Concurrency.Task.checkCancellation()
        return try sessionState.value.withLock { try renewal(for: lease, in: $0) }
    }

    private func commitRenewal(_ result: AuthResult, expecting lease: SessionLease) throws -> AuthResult {
        try _Concurrency.Task.checkCancellation()
        return try sessionState.value.withLock { state in
            if let renewed = try renewal(for: lease, in: state) { return renewed }
            tokenStore.save(result.token)
            state.token = result.token
            state.renewalSequence &+= 1
            state.renewal = result
            return result
        }
    }

    private func requireCurrent(_ lease: SessionLease) throws {
        try _Concurrency.Task.checkCancellation()
        try sessionState.value.withLock { state in
            guard state.revision == lease.revision, tokenStore.load() == lease.token else { throw AuthError.cancelled }
        }
    }

    private func replaceToken(_ token: String?, expecting lease: SessionLease,
                              advanceRevision: Bool = false) throws {
        try _Concurrency.Task.checkCancellation()
        try sessionState.value.withLock { state in
            guard state.revision == lease.revision, tokenStore.load() == lease.token else { throw AuthError.cancelled }
            if advanceRevision || token == nil { state.revision &+= 1 }
            state.token = token; state.renewal = nil
            if let token { tokenStore.save(token) } else { tokenStore.clear() }
        }
    }

    /// What the store says once it no longer holds the token a request was sent with.
    private func sessionChange() -> AuthError {
        tokenStore.load() == nil ? .notSignedIn : .sessionChanged
    }

    /// Account deletion's rule: a 401 or a 403 means this session can't delete anything.
    private static func isAuthRejection(_ error: Error) -> Bool {
        status(of: error) == 401 || status(of: error) == 403
    }

    /// The refresh call's rule: only a 401 says the server refused this token.
    private static func isSessionRefusal(_ error: Error) -> Bool {
        status(of: error) == 401
    }

    private static func status(of error: Error) -> Int? {
        switch error {
        case PocketBaseError.http(let status, _), PocketBaseError.pocketBase(let status, _): status
        default: nil
        }
    }

    // MARK: helpers (internal — exercised via signIn; PROBE-VERIFIED)
    func buildAuthURL(_ base: String, redirectURI: String) throws -> URL {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        let enc = redirectURI.addingPercentEncoding(withAllowedCharacters: allowed) ?? redirectURI
        guard let url = URL(string: base + enc) else { throw AuthError.presentationFailed }
        return url
    }
    func parseCallback(_ url: URL) -> (code: String?, state: String?) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return (items.first { $0.name == "code" }?.value, items.first { $0.name == "state" }?.value)
    }
}
