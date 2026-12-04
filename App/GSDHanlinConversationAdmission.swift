import GSDHanlinAgent

/// Conversation display identity is derived from the live app account and provider.
@MainActor
enum GSDHanlinConversationAdmission {
    static func scope(session: SessionStore, provider: String, providerAccountID: String?,
                      isNativeProviderFixture: Bool = false) -> GSDHanlinConversationScope {
        if isNativeProviderFixture {
            return .init(gsdAccountID: "native-fixture", provider: "OpenAI",
                         providerAccountID: "gsd-native-fixture")
        }
        return .init(gsdAccountID: session.currentUserID,
                     provider: provider, providerAccountID: providerAccountID)
    }
}
