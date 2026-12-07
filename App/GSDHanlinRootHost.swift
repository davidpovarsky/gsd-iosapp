import SwiftUI
#if DEBUG
import UIKit
#endif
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

    /// Extend the native safe area for the measured overlay. Scroll views resolve
    /// this clearance at their viewport instead of inheriting a content margin
    /// into every horizontal picker and bounded child scroll view.
    /// A toolbar launcher adds no safe-area clearance.
    private var launcherScrollClearance: CGFloat {
        launcherStyle == .toolbarCapsule ? 0 : launcherHeight + launcherBottomPadding + 16
    }

    var body: some View {
        content
            .safeAreaPadding(.bottom, launcherScrollClearance)
            .environment(panel)
            .onAppear {
#if DEBUG
                GSDNativeHitTestTrace.startIfRequested()
#endif
            }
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

#if DEBUG
/// Opt-in, read-only native ownership evidence for the original Matrix card.
/// Removed after the bounded investigation; never compiled into Release.
@MainActor
private enum GSDNativeHitTestTrace {
    private static var started = false

    static func startIfRequested() {
        guard !started, ProcessInfo.processInfo.arguments.contains("--gsd-native-hit-trace") else { return }
        started = true
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let destination = directory.appendingPathComponent("native-hittrace-\(ProcessInfo.processInfo.processIdentifier).jsonl")
        _ = FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: destination) else { return }
        Task { @MainActor in
            defer { try? handle.close() }
            for index in 0..<320 {
                let point = CGPoint(x: 544.5, y: 561.75)
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                let windows = scenes.flatMap(\.windows).filter { !$0.isHidden && $0.alpha > 0 }
                let row: [String: Any] = [
                    "schemaVersion": 1, "sample": index,
                    "timestamp": Date().timeIntervalSince1970,
                    "processID": ProcessInfo.processInfo.processIdentifier,
                    "launcherStyle": UserDefaults.standard.string(forKey: "gsd.hanlin.launcherStyle") ?? "floatingCapsule",
                    "displayPoint": [point.x, point.y],
                    "windows": windows.map { window in
                        let localPoint = window.convert(point, from: nil)
                        var ancestors: [[String: Any]] = []
                        var current = window.hitTest(localPoint, with: nil)
                        while let view = current, ancestors.count < 32 {
                            var node: [String: Any] = [
                                "class": String(describing: type(of: view)),
                                "frameInWindow": rect(view.convert(view.bounds, to: window)),
                                "bounds": rect(view.bounds),
                                "safeAreaInsets": insets(view.safeAreaInsets),
                                "clipsToBounds": view.clipsToBounds,
                                "userInteractionEnabled": view.isUserInteractionEnabled,
                                "hidden": view.isHidden,
                                "alpha": view.alpha
                            ]
                            if let identifier = view.accessibilityIdentifier { node["identifier"] = identifier }
                            if let scroll = view as? UIScrollView {
                                node["contentOffset"] = [scroll.contentOffset.x, scroll.contentOffset.y]
                                node["contentSize"] = [scroll.contentSize.width, scroll.contentSize.height]
                                node["contentInset"] = insets(scroll.contentInset)
                                node["adjustedContentInset"] = insets(scroll.adjustedContentInset)
                                node["isDragging"] = scroll.isDragging
                                node["isDecelerating"] = scroll.isDecelerating
                            }
                            ancestors.append(node)
                            current = view.superview
                        }
                        var controllers: [String] = []
                        var controller = window.rootViewController
                        while let value = controller, controllers.count < 16 {
                            controllers.append(String(describing: type(of: value)))
                            controller = value.presentedViewController
                        }
                        return [
                            "class": String(describing: type(of: window)),
                            "frame": rect(window.frame), "bounds": rect(window.bounds),
                            "keyWindow": window.isKeyWindow, "windowLevel": window.windowLevel.rawValue,
                            "localPoint": [localPoint.x, localPoint.y],
                            "controllers": controllers, "hitAncestors": ancestors
                        ] as [String: Any]
                    }
                ]
                if let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) {
                    try? handle.write(contentsOf: data + Data([10]))
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private static func rect(_ value: CGRect) -> [CGFloat] {
        [value.minX, value.minY, value.width, value.height]
    }

    private static func insets(_ value: UIEdgeInsets) -> [CGFloat] {
        [value.top, value.left, value.bottom, value.right]
    }
}
#endif
