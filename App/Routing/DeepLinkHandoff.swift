import Foundation
import UIKit
import os
import GSDStore
import GSDSnapshot

extension Notification.Name {
    static let gsdOpenDeepLink = Notification.Name("com.itorah.gsd.openDeepLink")
    static let gsdShowCommandPalette = Notification.Name("com.itorah.gsd.showCommandPalette")
    static let gsdShowAbout = Notification.Name("com.itorah.gsd.showAbout")
    static let gsdShowHelp = Notification.Name("com.itorah.gsd.showHelp")
    static let gsdShowFeedback = Notification.Name("com.itorah.gsd.showFeedback")
    static let gsdShowWhatsNew = Notification.Name("com.itorah.gsd.showWhatsNew")
    static let gsdSyncNow = Notification.Name("com.itorah.gsd.syncNow")
}

/// Legacy app-wide pending routes have no scene identity. Only one eligible
/// active scene may claim one; ambiguity keeps the original persisted request.
/// Current menus, in-window links, quick actions and OpenGSDIntent use their
/// explicit scene instead of entering this fallback.
@MainActor
enum DeepLinkHandoff {
    private static let pendingURLKey = "pendingDeepLinkURL"
    private static var scenes: [String: WeakScene] = [:]
    static let reminderActivityType = "com.itorah.gsd.open-scoped-reminder"
    private static let reminderIDKey = "requestID"
    private static var requestedReminderID: UUID?
    private static var reminderRecipient: WeakScene?
    private static let log = Logger(subsystem: "com.itorah.gsd", category: "scene-routing")

    private final class WeakScene {
        weak var value: QuickActionSceneDelegate?
        init(_ value: QuickActionSceneDelegate) { self.value = value }
    }

    static func register(_ scene: QuickActionSceneDelegate) {
        scenes[scene.sessionIdentifier] = WeakScene(scene)
        refreshSelection()
    }

    static func unregister(_ scene: QuickActionSceneDelegate) {
        let releasedReminderID = reminderRecipient?.value === scene ? requestedReminderID : nil
        if scenes[scene.sessionIdentifier]?.value === scene {
            scenes.removeValue(forKey: scene.sessionIdentifier)
        }
        scene.selectForAppEvents(false)
        refreshSelection()
        if let releasedReminderID {
            requestedReminderID = nil
            reminderRecipient = nil
            // A real disconnect releases only this scene's unconsumed request.
            // The original inbox still decides whether that UUID is current.
            activatePendingReminder(matching: releasedReminderID)
        }
    }

    static func refreshSelection() {
        scenes = scenes.filter { $0.value.value != nil }
        let eligible = scenes.values.compactMap(\.value).filter {
            $0.isActiveForHandoff && $0.hasContentRoot
        }
        let selected = eligible.count == 1 ? eligible[0] : nil
        for scene in scenes.values.compactMap(\.value) {
            scene.selectForAppEvents(scene === selected)
        }
        if let selected {
            NotificationCenter.default.post(name: .gsdOpenDeepLink,
                                            object: selected.sessionIdentifier)
        }
    }

    static func open(_ route: DeepLinkRoute) { open(route.url) }

    static func open(_ url: URL) {
        AppGroupDefaults.shared.set(url.absoluteString, forKey: pendingURLKey)
        refreshSelection()
    }

    /// Several active windows may receive the original inbox notification. Only
    /// one native activation request is submitted for its still-pending identity.
    /// UIKit selects an eligible existing or new scene; no root claims the data here.
    static func activatePendingReminder(matching id: UUID? = nil) {
        guard let pendingID = ReminderActionInbox.pendingOpenID(),
              id == nil || pendingID == id else { return }
        if requestedReminderID == pendingID {
            // A live recipient or an activation still awaiting delivery owns it.
            // A later real root/scene event may recover a deallocated recipient.
            guard let recipient = reminderRecipient, recipient.value == nil else { return }
        }
        requestedReminderID = pendingID
        reminderRecipient = nil
        let activity = NSUserActivity(activityType: reminderActivityType)
        activity.targetContentIdentifier = "gsd.reminder.\(pendingID.uuidString)"
        activity.userInfo = [reminderIDKey: pendingID.uuidString]
        UIApplication.shared.activateSceneSession(for: .init(userActivity: activity)) { error in
            let description = error.localizedDescription
            _Concurrency.Task { @MainActor in
                if requestedReminderID == pendingID, reminderRecipient == nil {
                    requestedReminderID = nil
                }
                log.error("Reminder scene activation failed; request retained: \(description, privacy: .public)")
            }
        }
    }

    static func reminderID(from activity: NSUserActivity) -> UUID? {
        guard activity.activityType == reminderActivityType,
              let raw = activity.userInfo?[reminderIDKey] as? String else { return nil }
        return UUID(uuidString: raw)
    }

    static func claimReminderDelivery(_ id: UUID, for scene: QuickActionSceneDelegate) -> Bool {
        guard scenes[scene.sessionIdentifier]?.value === scene,
              ReminderActionInbox.pendingOpenID() == id else { return false }
        if requestedReminderID == id, let recipient = reminderRecipient?.value,
           recipient !== scene { return false }
        requestedReminderID = id
        reminderRecipient = WeakScene(scene)
        return true
    }

    static func finishReminderDelivery(_ id: UUID, for scene: QuickActionSceneDelegate) {
        guard requestedReminderID == id, reminderRecipient?.value === scene else { return }
        requestedReminderID = nil
        reminderRecipient = nil
    }

    static func isCurrentReminderRecipient(_ id: UUID, for scene: QuickActionSceneDelegate) -> Bool {
        requestedReminderID == id && reminderRecipient?.value === scene
            && scenes[scene.sessionIdentifier]?.value === scene
    }

    static func consumePendingURL(for scene: QuickActionSceneDelegate) -> URL? {
        guard scenes[scene.sessionIdentifier]?.value === scene,
              scene.handlesAppEvents, scene.isActiveForHandoff,
              let raw = AppGroupDefaults.shared.string(forKey: pendingURLKey),
              let url = URL(string: raw) else { return nil }
        // Clear only when an eligible root actually handles this exact request.
        // A second window cannot replay an already consumed cold-launch URL.
        AppGroupDefaults.shared.removeObject(forKey: pendingURLKey)
        return url
    }
}
