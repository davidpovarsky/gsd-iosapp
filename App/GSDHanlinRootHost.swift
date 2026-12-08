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
    @State private var launcherGlobalFrame: CGRect = .zero
    @State private var bottomControlsOwner: UUID?
    @State private var bottomControlsFrame: CGRect?
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.pixelLength) private var pixelLength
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

    /// Native containers may consume the safe area at a navigation boundary.
    /// Original Lists that need overlay clearance also receive this measured
    /// value explicitly, without passing content margins into nested scrolls.
    /// A toolbar launcher adds no safe-area clearance.
    private var launcherScrollClearance: CGFloat {
        launcherStyle == .toolbarCapsule ? 0 : launcherHeight + launcherBottomPadding + 16
    }

    /// The original Kit consumes physical global geometry only while this
    /// original launcher is visible. Toolbar and hidden launchers exclude nothing.
    private var launcherOverlayExclusionFrame: CGRect? {
        guard launcherStyle != .toolbarCapsule, panel.presentation.showsLauncher,
              !launcherGlobalFrame.isEmpty, !launcherGlobalFrame.isNull,
              !launcherGlobalFrame.isInfinite else { return nil }
        return launcherGlobalFrame
    }

    var body: some View {
        content
            .safeAreaPadding(.bottom, launcherScrollClearance)
            .environment(\.gsdHanlinListBottomClearance,
                         launcherStyle == .toolbarCapsule ? nil : launcherScrollClearance)
            .environment(\.gsdHanlinBottomOverlayExclusionFrame, launcherOverlayExclusionFrame)
            .environment(\.gsdHanlinBottomControlsReporter, reportBottomControls)
            .environment(panel)
            .overlayPreferenceValue(GSDHanlinContentBoundsKey.self, alignment: .bottomTrailing) { contentAnchors in
                if launcherStyle != .toolbarCapsule {
                    GeometryReader { geometry in
                        let container = geometry.frame(in: .global)
                        let contentFrames = contentAnchors.map {
                            geometry[$0].offsetBy(dx: container.minX, dy: container.minY)
                        }
                        let footerPadding = GSDHanlinLauncherPlacement.bottomPadding(
                            container: container, footer: bottomControlsFrame,
                            launcherSize: launcherGlobalFrame.size,
                            trailingIsLeft: layoutDirection == .rightToLeft,
                            horizontalPadding: 18, basePadding: launcherBottomPadding,
                            clearance: pixelLength)
                        HanlinLauncher(style: launcherStyle, controller: panel.presentation,
                            draft: Binding(get: { panel.quickDraft }, set: { panel.quickDraft = $0 }),
                            labels: gsdHanlinLabels, onQuickSubmit: queueQuickPrompt)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                geometry.size.height
                            } action: { launcherHeight = $0 }
                            .onGeometryChange(for: CGRect.self) { geometry in
                                geometry.frame(in: .global)
                            } action: { launcherGlobalFrame = $0 }
                            .padding(.horizontal, 18)
                            .padding(.bottom, GSDHanlinLauncherPlacement.bottomPaddingAvoidingContent(
                                container: container, contentFrames: contentFrames,
                                launcherSize: launcherGlobalFrame.size,
                                trailingIsLeft: layoutDirection == .rightToLeft,
                                horizontalPadding: 18, basePadding: footerPadding,
                                clearance: pixelLength))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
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
                bottomControlsOwner = nil
                bottomControlsFrame = nil
                panel.pendingQuickPrompt = nil
                panel.quickDraft = ""
                panel.cancelRequest()
                panel.presentation.dismiss()
            }
    }

    private func reportBottomControls(owner: UUID, frame: CGRect?) {
        if let frame {
            bottomControlsOwner = owner
            bottomControlsFrame = frame
        } else if bottomControlsOwner == owner {
            bottomControlsOwner = nil
            bottomControlsFrame = nil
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

// Only explicit original app Lists consume this value. Applying contentMargins
// at the navigation root also changes horizontal pickers and bounded scrolls.
extension EnvironmentValues {
    @Entry var gsdHanlinListBottomClearance: CGFloat? = nil
    // Passed to original canvas controls; never reserves space in the canvas.
    @Entry var gsdHanlinBottomOverlayExclusionFrame: CGRect? = nil
    @Entry var gsdHanlinBottomControlsReporter: (@MainActor (UUID, CGRect?) -> Void)? = nil
}

// Anchors belong to the active original content tree; no stale frame cache survives removal.
struct GSDHanlinContentBoundsKey: PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value.append(contentsOf: nextValue())
    }
}
