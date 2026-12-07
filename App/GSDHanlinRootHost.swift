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
            .environment(panel)
            .overlay(alignment: .bottomTrailing) {
                if launcherStyle != .toolbarCapsule {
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
            .onAppear { traceFlowGeometry("root-appear") }
            .onChange(of: launcherGlobalFrame) { _, _ in traceFlowGeometry("launcher-global") }
            .onChange(of: style) { _, _ in traceFlowGeometry("launcher-style") }
            .onChange(of: panel.presentation.showsLauncher) { _, _ in traceFlowGeometry("launcher-visible") }
            .onChange(of: session.currentUserID) { _, _ in
                panel.pendingQuickPrompt = nil
                panel.quickDraft = ""
                panel.cancelRequest()
                panel.presentation.dismiss()
            }
    }

    private func traceFlowGeometry(_ event: String) {
        guard ProcessInfo.processInfo.environment["TASK_WORKSPACE_FLOW_GEOMETRY_TRACE"] == "1" else { return }
        GSDFlowGeometryTrace.record(event, fields: [
            "style": style,
            "showsLauncher": String(panel.presentation.showsLauncher),
            "launcherGlobal": String(describing: launcherGlobalFrame),
            "exclusion": String(describing: launcherOverlayExclusionFrame),
            "height": String(describing: launcherHeight),
            "bottomPadding": String(describing: launcherBottomPadding)
        ])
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
}

@MainActor
enum GSDFlowGeometryTrace {
    #if DEBUG
    private static var remaining = 200
    #endif

    static func record(_ event: String, fields: [String: String]) {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["TASK_WORKSPACE_FLOW_GEOMETRY_TRACE"] == "1",
              remaining > 0 else { return }
        remaining -= 1
        var record = fields
        record["event"] = event
        record["pid"] = String(ProcessInfo.processInfo.processIdentifier)
        record["uptime"] = String(ProcessInfo.processInfo.systemUptime)
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: .sortedKeys) else { return }
        print("GSDFlowGeometryTrace " + String(decoding: data, as: UTF8.self))
        #endif
    }
}
