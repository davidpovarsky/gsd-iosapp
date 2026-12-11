import SwiftUI
import GSDSnapshot

/// Actions owned by one ContentView. Environment consumers use their containing
/// root; menu commands receive only the focused scene's value.
struct GSDSceneActions: Sendable {
    let sceneID: String
    let open: @MainActor @Sendable (DeepLinkRoute) -> Void
    let perform: @MainActor @Sendable (GSDSceneCommand) -> Void
}

enum GSDSceneCommand: Sendable {
    case palette, about, help, whatsNew, syncNow
}

enum GSDWindow {
    static let groupID = "gsd-main"
}

private struct GSDSceneActionsEnvironmentKey: EnvironmentKey {
    static let defaultValue: GSDSceneActions? = nil
}

private struct GSDSceneActionsFocusKey: FocusedValueKey {
    typealias Value = GSDSceneActions
}

extension EnvironmentValues {
    var gsdSceneActions: GSDSceneActions? {
        get { self[GSDSceneActionsEnvironmentKey.self] }
        set { self[GSDSceneActionsEnvironmentKey.self] = newValue }
    }
}

extension FocusedValues {
    var gsdSceneActions: GSDSceneActions? {
        get { self[GSDSceneActionsFocusKey.self] }
        set { self[GSDSceneActionsFocusKey.self] = newValue }
    }
}
