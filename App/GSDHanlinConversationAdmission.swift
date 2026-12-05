import Foundation
import Observation
import GSDHanlinAgent

/// A revocable UI admission for the existing account and private conversation.
/// No task data, authentication state, or executable grant is stored here.
@MainActor
@Observable
final class GSDHanlinConversationAdmission {
    struct Lease: Hashable {
        let scope: GSDHanlinConversationScope
        fileprivate let generation: UUID
    }

    @ObservationIgnored private weak var session: SessionStore?
    @ObservationIgnored private var onInvalidate: (@MainActor () -> Void)?
    @ObservationIgnored private var observationID: UUID?
    private var generation: UUID?

    static func scope(session: SessionStore, provider: String, providerAccountID: String?,
                      isNativeProviderFixture: Bool = false) -> GSDHanlinConversationScope? {
        guard let account = account(session) else { return nil }
        if isNativeProviderFixture {
            return .init(gsdAccountID: "native-fixture", provider: "OpenAI",
                         providerAccountID: "gsd-native-fixture")
        }
        let owner: String?
        switch account {
        case .guest: owner = nil
        case .account(let id): owner = id
        }
        return .init(gsdAccountID: owner, provider: provider, providerAccountID: providerAccountID)
    }

    func connect(session: SessionStore, onInvalidate: @escaping @MainActor () -> Void) {
        guard self.session !== session else { self.onInvalidate = onInvalidate; return }
        disconnect()
        self.session = session
        self.onInvalidate = onInvalidate
        reload()
        observeAccount()
    }

    func disconnect() {
        observationID = nil
        generation = nil
        session = nil
        onInvalidate = nil
    }

    func lease(session: SessionStore, provider: String, providerAccountID: String?,
               isNativeProviderFixture: Bool = false) -> Lease? {
        guard self.session === session, let generation,
              let scope = Self.scope(session: session, provider: provider,
                  providerAccountID: providerAccountID, isNativeProviderFixture: isNativeProviderFixture)
        else { return nil }
        return .init(scope: scope, generation: generation)
    }

    private static func account(_ session: SessionStore) -> GSDTaskWorkspacePresentationAccount? {
        GSDTaskWorkspacePresentationAccount.validated(
            isSignedIn: session.isSignedIn, userID: session.currentUserID,
            inProgress: session.inProgress,
            hasPendingAccountSwitch: session.pendingAccountSwitch != nil)
    }

    private func reload() {
        generation = session.flatMap { Self.account($0) } == nil ? nil : UUID()
    }

    private func observeAccount() {
        guard let session else { return }
        let token = UUID()
        observationID = token
        withObservationTracking {
            _ = Self.account(session)
        } onChange: { [weak self] in
            // These are the original MainActor-owned SessionStore identity fields.
            MainActor.assumeIsolated { self?.accountWillChange(observation: token) }
        }
    }

    private func accountWillChange(observation: UUID) {
        guard observationID == observation else { return }
        let rearm = UUID()
        observationID = rearm
        // Revoke before willSet returns. A -> unresolved -> A cannot revive any old callback.
        generation = nil
        onInvalidate?()
        _Concurrency.Task { @MainActor [weak self] in
            guard let self, self.observationID == rearm, self.session != nil else { return }
            self.reload()
            self.observeAccount()
        }
    }
}

/// The request and the admission that opened it travel together across presentation callbacks.
struct GSDHanlinWorkspacePresentation: Identifiable {
    let id = UUID()
    let admission: GSDHanlinConversationAdmission.Lease
    var request = GSDTaskWorkspaceRequest()
}
