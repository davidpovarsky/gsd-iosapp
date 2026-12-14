import UIKit
import SwiftUI
import GSDSnapshot

enum QuickAction: String {
    case newTask = "com.itorah.gsd.new-task"
    case todayFocus = "com.itorah.gsd.today-focus"

    var route: DeepLinkRoute {
        switch self {
        case .newTask: .capture
        case .todayFocus: .smartView("today-focus")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }

}

@MainActor
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate, ObservableObject {
    enum Destination {
        case url(URL)
        case reminder(UUID)
    }

    struct PendingRoute: Identifiable {
        let id = UUID()
        let destination: Destination
    }

    @Published private(set) var sessionIdentifier = ""
    private(set) var isActiveForHandoff = false
    private(set) var hasContentRoot = false
    @Published private(set) var pendingRoutes: [PendingRoute] = []
    @Published private(set) var handlesAppEvents = false

    var pendingRouteID: UUID? { pendingRoutes.first?.id }

    func attachRoot() {
        hasContentRoot = true
        DeepLinkHandoff.refreshSelection()
    }

    func enqueue(_ url: URL) {
        let pending = PendingRoute(destination: .url(url))
        EditorRoutingDiagnostic.record("enqueue-before", sceneID: sessionIdentifier,
            routeID: pending.id, state: url == DeepLinkRoute.capture.url ? "capture" : "other",
            count: pendingRoutes.count)
        pendingRoutes.append(pending)
        EditorRoutingDiagnostic.record("enqueue-after", sceneID: sessionIdentifier,
            routeID: pending.id, count: pendingRoutes.count)
    }

    func enqueueReminder(_ id: UUID) {
        guard DeepLinkHandoff.claimReminderDelivery(id, for: self) else { return }
        guard !pendingRoutes.contains(where: {
            if case .reminder(let queuedID) = $0.destination { return queuedID == id }
            return false
        }) else { return }
        pendingRoutes.append(.init(destination: .reminder(id)))
    }

    func consumePendingRoute() -> Destination? {
        guard !pendingRoutes.isEmpty else { return nil }
        let pending = pendingRoutes.removeFirst()
        EditorRoutingDiagnostic.record("consume", sceneID: sessionIdentifier,
            routeID: pending.id, count: pendingRoutes.count)
        return pending.destination
    }

    func selectForAppEvents(_ selected: Bool) {
        if handlesAppEvents != selected { handlesAppEvents = selected }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        isActiveForHandoff = true
        DeepLinkHandoff.refreshSelection()
        DeepLinkHandoff.activatePendingReminder()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        isActiveForHandoff = false
        DeepLinkHandoff.refreshSelection()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        isActiveForHandoff = false
        DeepLinkHandoff.unregister(self)
    }

    private func handle(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard let action = QuickAction(rawValue: shortcutItem.type) else { return false }
        enqueue(action.route.url)
        return true
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        sessionIdentifier = session.persistentIdentifier
        DeepLinkHandoff.register(self)
        #if targetEnvironment(macCatalyst)
        if let windowScene = scene as? UIWindowScene {
            if let size = DemoWindow.requested {
                DemoWindow.pin(windowScene, to: size)   // screenshot harness only
            } else {
                windowScene.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 560)
            }
        }
        #endif
        guard let shortcutItem = connectionOptions.shortcutItem else { return }
        _ = handle(shortcutItem)
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(handle(shortcutItem))
    }
}
