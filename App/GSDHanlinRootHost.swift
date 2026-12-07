import SwiftUI
import GSDStore
import GSDHanlinAgent
import HanlinChatPresentation
import HanlinChatUI

@MainActor
struct GSDHanlinRootHost<Content: View>: View {
    let session: SessionStore
    let store: TaskStore
    let content: Content
    @State private var panel: GSDHanlinPanelState
    @State private var launcherHeight: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("gsd.hanlin.launcherStyle") private var style = HanlinLauncherStyle.floatingCapsule.rawValue

    init(store: TaskStore, session: SessionStore, @ViewBuilder content: () -> Content) {
        self.store = store
        self.session = session
        self.content = content()
        _panel = State(initialValue: GSDHanlinPanelState(store: store))
    }

    private var launcherStyle: HanlinLauncherStyle {
        HanlinLauncherStyle(rawValue: style) ?? .floatingCapsule
    }

    private var launcherBottomPadding: CGFloat { sizeClass == .compact ? 100 : 24 }

    /// Only the scrollable content receives clearance. Its viewport and background
    /// still extend beneath the original floating launcher, without a fixed AI strip.
    /// A toolbar launcher leaves the system's content margins unchanged.
    private var launcherScrollClearance: CGFloat? {
        launcherStyle == .toolbarCapsule ? nil : launcherHeight + launcherBottomPadding + 16
    }

    var body: some View {
        content
            .contentMargins(.bottom, launcherScrollClearance, for: .scrollContent)
            .environment(panel)
            .overlay(alignment: .bottomTrailing) {
                if launcherStyle != .toolbarCapsule {
                    HanlinLauncher(style: launcherStyle, controller: panel.presentation,
                        draft: Binding(get: { panel.quickDraft }, set: { panel.quickDraft = $0 }),
                        labels: gsdHanlinLabels, onQuickSubmit: queueQuickPrompt)
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            geometry.size.height
                        } action: { launcherHeight = $0 }
                        .padding(.horizontal, 18)
                        .padding(.bottom, launcherBottomPadding)
                }
            }
            .hanlinChatPresentation(controller: panel.presentation, labels: gsdHanlinLabels) { _ in
                GSDHanlinAssistantView(store: store, remoteBridge: nil, panel: panel)
                    .environment(session)
            }
            .onChange(of: panel.presentation.isPresented) { _, presented in
                if !presented { panel.close() }
            }
            .onChange(of: session.currentUserID) { _, _ in
                panel.pendingQuickPrompt = nil
                panel.quickDraft = ""
                panel.cancelRequest()
                panel.presentation.dismiss()
            }
    }

    private func queueQuickPrompt(_ text: String) {
        let defaults = UserDefaults.standard
        let provider = defaults.string(forKey: "gsd.hanlin.provider") ?? "OpenRouter"
        let endpoint = defaults.string(forKey: "gsd.hanlin.endpoint") ?? "https://openrouter.ai/api/v1"
        let providerAccountID: String?
        if provider == "ChatGPT" {
            providerAccountID = panel.chatGPT.canUsePlan ? panel.chatGPT.activeID : nil
        } else {
            providerAccountID = (try? GSDHanlinProviderKeychain.store.read())?.conversationAccountID(endpoint: endpoint)
        }
        let scope = providerAccountID == nil ? nil : GSDHanlinConversationAdmission.scope(
            session: session, provider: provider, providerAccountID: providerAccountID)
        panel.pendingQuickPrompt = .init(text: text, localAccountID: session.currentUserID,
                                        provider: provider, expectedScope: scope)
        panel.quickDraft = ""
    }
}

@MainActor
private var gsdHanlinLabels: HanlinLauncherLabels {
    .init(title: "Hanlin", ask: String(localized: "Ask Hanlin"),
          placeholder: String(localized: "Ask Hanlin…"), send: String(localized: "Send"),
          close: String(localized: "Close"), sheet: String(localized: "Open in sheet"),
          inspector: String(localized: "Open in inspector"))
}

private struct GSDHanlinToolbarModifier: ViewModifier {
    @Environment(GSDHanlinPanelState.self) private var panel: GSDHanlinPanelState?
    @AppStorage("gsd.hanlin.launcherStyle") private var style = HanlinLauncherStyle.floatingCapsule.rawValue

    func body(content: Content) -> some View {
        content.toolbar {
            if style == HanlinLauncherStyle.toolbarCapsule.rawValue, let panel {
                ToolbarItem(placement: .topBarTrailing) {
                    HanlinLauncher(style: .toolbarCapsule, controller: panel.presentation, labels: gsdHanlinLabels)

                }
                .sharedBackgroundVisibility(panel.presentation.showsLauncher ? .automatic : .hidden)
            }
        }
    }
}

extension View {
    func gsdHanlinToolbar() -> some View { modifier(GSDHanlinToolbarModifier()) }
}
