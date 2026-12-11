import SwiftUI
import GSDModel
import GSDSnapshot

/// Menu actions come from the focused ContentView, including while one of its
/// controls or sheets has focus. No action is broadcast to other open windows.
struct GSDMenuCommands: Commands {
    @FocusedValue(\.gsdSceneActions) private var sceneActions
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(String(localized: "About GSD")) { sceneActions?.perform(.about) }
                .disabled(sceneActions == nil)
        }
        CommandGroup(replacing: .help) {
            Button(String(localized: "GSD Field Guide")) { sceneActions?.perform(.help) }
                .keyboardShortcut("?", modifiers: .command)
                .disabled(sceneActions == nil)
            Button(String(localized: "What's New in GSD")) { sceneActions?.perform(.whatsNew) }
                .disabled(sceneActions == nil)
        }
        CommandGroup(replacing: .newItem) {
            Button(String(localized: "New Task")) { sceneActions?.open(.capture) }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(sceneActions == nil)
            Button(String(localized: "New Window")) { openWindow(id: GSDWindow.groupID) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!supportsMultipleWindows)
        }
        CommandGroup(after: .sidebar) {
            Button(String(localized: "Find…")) { sceneActions?.perform(.palette) }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(sceneActions == nil)
            Divider()
            Button(String(localized: "Today's Focus")) { sceneActions?.open(.smartView("today-focus")) }
                .disabled(sceneActions == nil)
            Divider()
            Button(Quadrant.urgentImportant.title) { sceneActions?.open(.quadrant(.urgentImportant)) }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(sceneActions == nil)
            Button(Quadrant.notUrgentImportant.title) { sceneActions?.open(.quadrant(.notUrgentImportant)) }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(sceneActions == nil)
            Button(Quadrant.urgentNotImportant.title) { sceneActions?.open(.quadrant(.urgentNotImportant)) }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(sceneActions == nil)
            Button(Quadrant.notUrgentNotImportant.title) { sceneActions?.open(.quadrant(.notUrgentNotImportant)) }
                .keyboardShortcut("4", modifiers: .command)
                .disabled(sceneActions == nil)
            Divider()
            Button(String(localized: "Dashboard")) { sceneActions?.open(.dashboard) }
                .disabled(sceneActions == nil)
            Button(String(localized: "Archive")) { sceneActions?.open(.archive) }
                .disabled(sceneActions == nil)
            Button(String(localized: "Settings")) { sceneActions?.open(.settings) }
                .disabled(sceneActions == nil)
            Divider()
            Button(String(localized: "Sync Now")) { sceneActions?.perform(.syncNow) }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(sceneActions == nil)
        }
    }
}

/// The Mac "About GSD" panel (app menu ▸ About GSD), shown as a sheet from `ContentView`.
/// Mirrors the onboarding's editorial language — the app mark, a New York serif tagline, a calm
/// one-line description, the version, and a link to the web app. Reads no `@Observable` env, so it
/// needs no Catalyst re-injection.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(v) (\(b))"
    }

    var body: some View {
        VStack(spacing: 16) {
            AppMark().frame(width: 76, height: 76)
            Text(String(localized: "Get the right things done."))
                .font(.serif(.title2).weight(.semibold))
                .foregroundStyle(Surface.ink)
            Text(String(localized: "GSD turns the Eisenhower matrix into a calm place to decide what matters, then do it."))
                .font(.body)
                .foregroundStyle(Surface.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Text("Version \(appVersion)")
                .font(.footnote)
                .foregroundStyle(Surface.ink3)
            Link(String(localized: "gsdtaskmanager.com"), destination: URL(string: "https://gsdtaskmanager.com/")!)
                .font(.callout.weight(.medium))
                .foregroundStyle(Surface.tint)   // the one genuine action in the panel → the interactive tint
                .padding(.top, 4)
            // Quiet maker's credit, a blank line below the web link. The literal parses as a
            // LocalizedStringKey → inline Markdown, so "Vinny" is a tappable link; .tint colors
            // just that run, .foregroundStyle the surrounding text.
            Text("Crafted by [Vinny](https://vinny.dev/) Carpenter")
                .font(.footnote)
                .foregroundStyle(Surface.ink3)
                .tint(Surface.tint)
                .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 40)
        .padding(.top, 44)
        .padding(.bottom, 32)
        .frame(width: 380)
        .background(Surface.paper)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Surface.ink3)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(String(localized: "Close About GSD"))
            .padding(12)
        }
    }
}
