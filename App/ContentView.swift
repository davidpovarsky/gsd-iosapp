import SwiftUI
import AppIntents
import UIKit
import CoreSpotlight
import GSDModel
import GSDStore
import GSDSnapshot
import GSDHanlinAgent

/// Adaptive root. Compact (iPhone): a TabView (Matrix · Browse · Dashboard). Regular (iPad):
/// a NavigationSplitView (sidebar Matrix + Dashboard + Smart Views → detail grid / filtered list).
///
/// Also hosts the ⌘K command palette: a hidden keyboard-shortcut button + the palette
/// sheet + the editor sheet it can open live here, while a shared `PaletteController`
/// (injected into the environment) lets each surface's magnifying-glass toolbar button
/// toggle the same palette and lets the selection handler drive navigation state the
/// surfaces own (tab/sidebar selection, the Browse push path).
struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var scene: QuickActionSceneDelegate
    @Environment(TaskStore.self) private var store
    @Environment(SessionStore.self) private var session
    @AppStorage("showCompleted", store: .shared) private var showCompleted = false
    @AppStorage("appTheme", store: .shared) private var themeRaw = AppTheme.system.rawValue
    @AppStorage(AppGroupDefaults.Key.escalationWindowDays, store: .shared)
    private var escalationWindowRaw = EscalationWindow.default.rawValue

    @State private var palette = PaletteController()
    @State private var undo = UndoTaskController()
    /// Stashed when the palette picks an editor result; acted on in the sheet's onDismiss
    /// so we don't dismiss + present in the same runloop (iOS drops the second present).
    @State private var pendingEditor: EditorRequest?
    @State private var pendingSavedTaskID: String?
    @State private var isOpeningTask = false
    /// Palette "What's new" — presented once the palette sheet has dismissed.
    @State private var pendingWhatsNew = false
    @State private var showWhatsNew = false
    /// Mac "About GSD" panel, requested by this scene's focused menu actions.
    @State private var showAbout = false
    /// "Field Guide" help sheet, posted by Settings ▸ About (all platforms) and the Mac Help menu.
    @State private var showHelp = false
    /// Keep routes queued through the actual dismissal, after a sheet's binding
    /// has become false but before SwiftUI finishes removing its presentation.
    @State private var rootSheetVisible = false
    @State private var rootEditorAdmission: TaskEditorAccountAdmission?

    var body: some View {
        routedContent
            .accessibilityIdentifier("gsd.scene.\(scene.sessionIdentifier)")
            .environment(\.gsdSceneActions, sceneActions)
            .focusedSceneValue(\.gsdSceneActions, sceneActions)
            // Cross-account guard (design 2026-06-10 Fix C): a DIFFERENT account signed in
            // while this device holds tasks from the previous one — sync is parked until the
            // user chooses. Hosted here so sign-ins from Settings AND Onboarding both surface it.
            .confirmationDialog(
                String(localized: "Different account"),
                isPresented: Binding(
                    get: { session.pendingAccountSwitch != nil },
                    set: { presented in
                        if !presented {
                            // Defer one turn: a button action claims synchronously first, so
                            // this only cancels a no-choice (outside-tap) dismissal.
                            _Concurrency.Task { @MainActor in session.cancelAccountSwitchIfUnresolved() }
                        }
                    }
                ),
                titleVisibility: .visible
            ) {
                Button(String(localized: "Keep my tasks")) { session.resolveAccountSwitch(.merge) }
                Button(String(localized: "Start fresh (erase tasks on this device)"), role: .destructive) {
                    session.resolveAccountSwitch(.fresh)
                }
                Button(String(localized: "Cancel"), role: .cancel) { session.resolveAccountSwitch(.cancel) }
            } message: {
                Text(String(localized: "You signed in as \(session.pendingAccountSwitch?.newEmail ?? String(localized: "a different account")), but this device has tasks from a previous account. Keep them and sync them to this account, or start fresh?"))
            }
    }

    private var undoAccountScope: GSDUndoAccountScope {
        .init(identity: ObjectIdentifier(session), userID: session.currentUserID,
              isSignedIn: session.isSignedIn, inProgress: session.inProgress,
              hasPendingSwitch: session.pendingAccountSwitch != nil)
    }

    // Opaque return boundaries keep the root modifier chain tractable for Swift's
    // type checker while preserving modifier order and state ownership.
    private var assistantContent: some View {
        GSDHanlinRootHost(store: store, session: session) { rootContent }
    }

    private var actionContent: some View {
        assistantContent
            .environment(palette)
            .environment(undo)
            .onChange(of: undo.action != nil) { _, offered in
                EditorRoutingDiagnostic.record("root-undo-availability-changed",
                    sceneID: scene.sessionIdentifier, state: offered ? "offered" : "none")
            }
            .onChange(of: undoAccountScope) { _, _ in
                undo.discardOffers()
                store.invalidateUndoReceipts()
            }
            .environment(\.escalationWindow, EscalationWindow(rawValue: escalationWindowRaw) ?? .default)
            // Hidden ⌘K trigger — a zero-size button carrying the keyboard shortcut so the
            // hardware ⌘K opens the palette anywhere in the app.
            .background { keyboardShortcuts }
            // Root-hosted so a delete from ANY surface gets the same Undo window. Compact hosts
            // it as the tab bar's accessory (see UndoTaskAccessory); regular keeps the capsule.
            .overlay(alignment: .bottom) {
                if sizeClass != .compact {
                    UndoTaskToast(undo: undo).padding(.bottom, 24)
                }
            }
            .taskActionFailureAlert($undo.failure)
            // An iPhone Duo closes and opens mid-session (an iPad window resizes), and each root
            // keeps its own selection, so carry the surface in view across the swap.
            .onChange(of: sizeClass) { _, size in
                if size == .compact { palette.carryToCompact() } else { palette.carryToRegular() }
            }
    }

    private var presentedContent: some View {
        actionContent
            // Catalyst re-inject: its sheet hosting controller evaluates the presentation's
            // preferences before it inherits the presenter's environment, so @Observable stores
            // must be re-applied on the presented content (a no-op on iOS). Without it, the sheet's
            // @Environment(TaskStore.self) read traps ("No Observable object of type TaskStore").
            .sheet(isPresented: $palette.showPalette, onDismiss: finishPalettePresentation) {
                CommandPaletteView(onSelect: handle).environment(store)
                    .onAppear { rootSheetVisible = true }
            }
            // The one task editor sheet for every surface (see PaletteController.editor).
            .sheet(item: $palette.editor, onDismiss: finishEditorPresentation) {
                AccountBoundTaskEditorView(request: $0, compactPresenter: sizeClass == .compact,
                                          session: session, onAdmission: { rootEditorAdmission = $0 })
                    .environment(store)
                    .onAppear { rootSheetVisible = true }
            }
            .sheet(isPresented: $showAbout, onDismiss: finishRootPresentation) {
                AboutView().presentationSizing(.fitted).onAppear { rootSheetVisible = true }
            }
            .sheet(isPresented: $showHelp, onDismiss: finishRootPresentation) {
                HelpView(compactPresenter: sizeClass == .compact).onAppear { rootSheetVisible = true }
            }
            .sheet(isPresented: $showWhatsNew, onDismiss: finishRootPresentation) {
                NavigationStack {
                    WhatsNewView().toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: "Done")) { showWhatsNew = false }
                        }
                    }
                }
                .onAppear { rootSheetVisible = true }
            }
    }

    private var routedContent: some View {
        presentedContent
            .handlesExternalEvents(preferring: [], allowing: (acceptsSceneRoute || !supportsMultipleWindows) ? ["*"] : [])
            .onAppIntentExecution(OpenGSDIntent.self) { intent in
                scene.enqueue(intent.destination.route.url)
            }
            .onOpenURL { scene.enqueue($0) }
            .onContinueUserActivity(DeepLinkHandoff.reminderActivityType) { activity in
                guard let id = DeepLinkHandoff.reminderID(from: activity) else { return }
                scene.enqueueReminder(id)
            }
            .onContinueUserActivity(CSSearchableItemActionType, perform: handleSpotlightActivity)
            .onChange(of: scene.pendingRouteID) { _, _ in
                consumeSceneRoute()
            }
            .onChange(of: scene.handlesAppEvents) { _, selected in
                if selected { consumeSceneRoute() }
            }
            .onChange(of: acceptsSceneRoute) { _, idle in
                if idle { consumeSceneRoute() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .gsdOpenDeepLink)) { note in
                guard note.object as? String == scene.sessionIdentifier else { return }
                consumeSceneRoute()
            }
            .onReceive(NotificationCenter.default.publisher(for: ReminderActionInbox.openNotification)) { note in
                guard let id = note.object as? UUID else { return }
                DeepLinkHandoff.activatePendingReminder(matching: id)
            }
            .task {
                scene.attachRoot()
                consumeSceneRoute()
                DeepLinkHandoff.activatePendingReminder()
            }
    }

    private var sceneActions: GSDSceneActions {
        .init(sceneID: scene.sessionIdentifier,
              open: { scene.enqueue($0.url) },
              perform: handleSceneCommand)
    }

    private func handleSceneCommand(_ command: GSDSceneCommand) {
        switch command {
        case .palette: palette.showPalette = true
        case .about: showAbout = true
        case .help: showHelp = true
        case .whatsNew: showWhatsNew = true
        case .syncNow: _Concurrency.Task { await session.syncNow() }
        }
    }

    private var acceptsSceneRoute: Bool {
        palette.editor == nil && !palette.showPalette && pendingEditor == nil
            && pendingSavedTaskID == nil && !isOpeningTask
            && !showAbout && !showHelp && !showWhatsNew && !pendingWhatsNew
            && !rootSheetVisible
    }

    private func finishPalettePresentation() {
        rootSheetVisible = false
        presentPendingEditor() // preserve the original palette dismissal transition
        consumeSceneRoute()
    }

    private func finishEditorPresentation() {
        EditorRoutingDiagnostic.record("root-editor-dismissed", sceneID: scene.sessionIdentifier,
            state: EditorRoutingDiagnostic.requestState(palette.editor),
            count: scene.pendingRoutes.count, allowed: rootEditorAdmission?.isActive)
        // Only dismissal of the root editor ends this presentation. Its nested
        // rich-content and dependency sheets may disappear without revoking it.
        rootEditorAdmission?.invalidate()
        rootEditorAdmission = nil
        finishRootPresentation()
    }

    private func finishRootPresentation() {
        EditorRoutingDiagnostic.record("root-presentation-finished", sceneID: scene.sessionIdentifier,
            state: EditorRoutingDiagnostic.requestState(palette.editor), count: scene.pendingRoutes.count)
        rootSheetVisible = false
        consumeSceneRoute()
    }

    private func consumeSceneRoute() {
        // A route must not replace another edit. The existing Save/Cancel/discard
        // path makes the root idle again; only then consume the next request.
        EditorRoutingDiagnostic.record("root-consume-attempt", sceneID: scene.sessionIdentifier,
            state: EditorRoutingDiagnostic.requestState(palette.editor),
            count: scene.pendingRoutes.count, allowed: acceptsSceneRoute)
        guard acceptsSceneRoute else { return }
        if let destination = scene.consumePendingRoute() {
            switch destination {
            case .url(let url): handleDeepLink(url)
            case .reminder(let id):
                guard DeepLinkHandoff.isCurrentReminderRecipient(id, for: scene) else { return }
                defer { DeepLinkHandoff.finishReminderDelivery(id, for: scene) }
                guard let request = ReminderActionInbox.consumePendingOpen(matching: id) else { return }
                openReminderTask(request)
            }
        } else if let url = DeepLinkHandoff.consumePendingURL(for: scene) {
            handleDeepLink(url)
        }
    }

    @ViewBuilder private var keyboardShortcuts: some View {
        #if targetEnvironment(macCatalyst)
        // On Mac these shortcuts live in the menu bar (GSDMenuCommands) — avoid double-binding.
        // ⌘F is intentionally not re-provided on Mac (the palette opens with ⌘K); ⌘F is left to
        // the system text-find layer.
        EmptyView()
        #else
        Group {
            if supportsMultipleWindows {
                Button("", action: { openWindow(id: GSDWindow.groupID) })
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            Button("", action: { palette.showPalette = true })
                .keyboardShortcut("k", modifiers: .command)
            Button("", action: { palette.showPalette = true })
                .keyboardShortcut("f", modifiers: .command)
            Button("", action: {
                EditorRoutingDiagnostic.record("keyboard-capture", sceneID: scene.sessionIdentifier,
                    count: scene.pendingRoutes.count)
                scene.enqueue(DeepLinkRoute.capture.url)
            })
                .keyboardShortcut("n", modifiers: .command)
            // Help lists ⌘? ("Open this field guide"); on Mac the Help menu binds it.
            Button("", action: { showHelp = true })
                .keyboardShortcut("?", modifiers: .command)
            Button("", action: { scene.enqueue(DeepLinkRoute.quadrant(.urgentImportant).url) })
                .keyboardShortcut("1", modifiers: .command)
            Button("", action: { scene.enqueue(DeepLinkRoute.quadrant(.notUrgentImportant).url) })
                .keyboardShortcut("2", modifiers: .command)
            Button("", action: { scene.enqueue(DeepLinkRoute.quadrant(.urgentNotImportant).url) })
                .keyboardShortcut("3", modifiers: .command)
            Button("", action: { scene.enqueue(DeepLinkRoute.quadrant(.notUrgentNotImportant).url) })
                .keyboardShortcut("4", modifiers: .command)
        }
        .opacity(0)
        .accessibilityHidden(true)
        #endif
    }

    private func handleDeepLink(_ url: URL) {
        guard let route = DeepLinkParser.route(from: url) else { return }  // ignores gsd://oauth-callback
        EditorRoutingDiagnostic.record("root-handle-route", sceneID: scene.sessionIdentifier,
            state: url == DeepLinkRoute.capture.url ? "capture" : "other", count: scene.pendingRoutes.count)
        switch route {
        case .focus:
            navigate(to: .matrix)   // the Matrix's Q1 quadrant IS today's focus
        case .capture:
            palette.editor = .new(.urgentImportant, prefill: nil)
        case .quadrant(let quadrant):
            navigate(to: .matrix)
            palette.focusedQuadrant = quadrant
        case .task(let id):
            openTask(id)
        case .smartView(let id):
            openSmartView(id)
        case .dashboard:
            navigate(to: .dashboard)
        case .settings:
            navigate(to: .settings)
        case .archive:
            navigate(to: .archive)
        }
    }

    /// Resolve a task link by direct repository read: on a cold launch (widget tap,
    /// Spotlight result, pending handoff) the observation snapshot is still empty when
    /// the URL arrives, so a `store.tasks` lookup would silently miss every time.
    private func openTask(_ id: String) {
        isOpeningTask = true
        _Concurrency.Task { @MainActor in
            defer { isOpeningTask = false }
            #if !targetEnvironment(macCatalyst)
            // A task URL can arrive before the scene's foreground database resume.
            let databaseLease = BackgroundDatabaseWindow(isBackgrounded: {
                UIApplication.shared.applicationState != .active
            }).begin()
            defer { databaseLease.finish() }
            if UIApplication.shared.applicationState == .active {
                BackgroundDatabaseWindow.resumeAppDatabaseForForeground()
            }
            #endif
            if let task = try? await store.fetchTask(id: id) {
                if task.isSaved { openSavedTask(task.id) }
                else { palette.editor = .edit(task) }
            } else {
                navigate(to: .matrix)
            }
        }
    }

    /// A reminder is resolved within its original account/dataset lease. The callback makes
    /// the presentation decision synchronously; external URL routing keeps its existing path.
    private func openReminderTask(_ request: ReminderActionInbox.OpenRequest) {
        isOpeningTask = true
        _Concurrency.Task { @MainActor in
            defer { isOpeningTask = false }
            await ReminderActionInbox.resolveOpen(request) { task in
                if task.isSaved { openSavedTask(task.id) }
                else { palette.editor = .edit(task) }
            }
        }
    }

    private func handleSpotlightActivity(_ activity: NSUserActivity) {
        guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
        scene.enqueue(DeepLinkRoute.task(id).url)
    }

    @ViewBuilder private var rootContent: some View {
        if sizeClass == .compact {
            if #available(iOS 26.1, *) {
                compactRoot
                    // The undo window rides the tab bar as its accessory (see UndoTaskAccessory).
                    .tabViewBottomAccessory(isEnabled: undo.action != nil) { UndoTaskAccessory(undo: undo) }
            } else {
                compactRoot
                    // iOS 26.0 has no isEnabled accessory: keep the capsule clear of the tab bar.
                    .overlay(alignment: .bottom) { UndoTaskToast(undo: undo).padding(.bottom, 72) }
            }
        } else {
            RegularRootView()
        }
    }

    private var compactRoot: some View {
        TabView(selection: $palette.compactTab) {
            MatrixView()
                .tabItem { Label(String(localized: "Matrix"), systemImage: "square.grid.2x2") }
                .tag(0)
            SmartViewListView()
                .tabItem { Label(String(localized: "Browse"), systemImage: "line.3.horizontal.decrease.circle") }
                .tag(1)
            DashboardView(reportsHanlinContent: palette.compactTab == 2)
                .tabItem { Label(String(localized: "Dashboard"), systemImage: "chart.bar.xaxis") }
                .tag(2)
            NavigationStack {
                GSDTaskWorkspaceView(store: store,
                    isActive: { palette.compactTab == 4 },
                    reportsHanlinBottomControls: palette.compactTab == 4)
                    .navigationTitle(String(localized: "Task workspace"))
                    .navigationBarTitleDisplayMode(.inline)
                    .gsdHanlinToolbar()
            }
            .tabItem { Label(String(localized: "Workspace"), systemImage: "point.3.connected.trianglepath.dotted") }
            .tag(4)
            SettingsView()
                .tabItem { Label(String(localized: "Settings"), systemImage: "gearshape") }
                .tag(3)
        }
        // The floating tab bar shrinks to the active tab while the user scrolls down and
        // returns on scroll up, so on a scrolled matrix the pinned capture bar is the only
        // chrome left in full.
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func handle(_ result: PaletteResult) {
        switch result {
        case .openTask(let task):
            if task.isSaved { pendingSavedTaskID = task.id }
            else { pendingEditor = .edit(task) }
        case .newTask: pendingEditor = .new(.urgentImportant, prefill: nil)
        case .toggleShowCompleted: showCompleted.toggle()
        case .toggleTheme:
            let order = AppTheme.allCases
            let current = AppTheme(rawValue: themeRaw) ?? .system
            let next = order[(order.firstIndex(of: current).map { $0 + 1 } ?? 0) % order.count]
            themeRaw = next.rawValue
        case .sendFeedback:
            navigate(to: .settings)
            // SettingsView owns the push (its own NavigationStack) — same handoff
            // pattern as the Help sheet.
            NotificationCenter.default.post(name: .gsdShowFeedback, object: scene.sessionIdentifier)
        case .whatsNew: pendingWhatsNew = true
        case .navigate(let dest): navigate(to: dest)
        case .openSmartView(let id): openSmartView(id)
        }
    }

    /// The palette dismissed; if it picked an editor result, present it now (separate runloop).
    private func presentPendingEditor() {
        if pendingWhatsNew {
            pendingWhatsNew = false
            showWhatsNew = true
            return
        }
        if let id = pendingSavedTaskID {
            pendingSavedTaskID = nil
            openSavedTask(id)
            return
        }
        guard let pending = pendingEditor else { return }
        pendingEditor = nil
        palette.editor = pending
    }

    private func navigate(to dest: PaletteDestination) {
        if sizeClass == .compact {
            switch dest {
            case .matrix: palette.compactTab = 0
            case .browse: palette.compactTab = 1; palette.browsePath = []
            case .archive: palette.compactTab = 1; palette.browsePath = [.archive]
            case .saved: palette.compactTab = 1; palette.browsePath = [.saved]
            case .dashboard: palette.compactTab = 2
            case .workspace: palette.compactTab = 4
            case .settings: palette.compactTab = 3
            }
        } else {
            switch dest {
            case .matrix: palette.regularSelection = .matrix
            // iPad has no Browse tab: the sidebar is the browse list. Land on its Library section.
            case .browse: palette.regularSelection = .saved
            case .archive: palette.regularSelection = .archive
            case .saved: palette.regularSelection = .saved
            case .dashboard: palette.regularSelection = .dashboard
            case .workspace: palette.regularSelection = .workspace
            case .settings: palette.regularSelection = .settings
            }
        }
    }

    private func openSmartView(_ id: String) {
        if sizeClass == .compact {
            palette.compactTab = 1
            palette.browsePath = [.view(id)]
        } else {
            palette.regularSelection = .smartView(id)
        }
    }

    private func openSavedTask(_ id: String) {
        palette.focusedSavedTaskID = id
        navigate(to: .saved)
    }
}

/// iPad split view. Sidebar selection drives the detail column.
private struct RegularRootView: View {
    @Environment(TaskStore.self) private var store
    @Environment(PaletteController.self) private var palette
    @Environment(SyncCoordinator.self) private var sync
    @State private var editorTarget: SmartViewEditorTarget?
    @State private var actionFailure: TaskActionFailure?

    var body: some View {
        @Bindable var palette = palette
        NavigationSplitView {
            List(selection: $palette.regularSelection) {
                // The four-pigment mark, not a gray grid symbol: the matrix row is the app.
                sidebarNavLabel(String(localized: "Matrix"), .matrix) {
                    Image("LaunchMark").resizable().scaledToFit().frame(width: 22, height: 22)
                }
                .accessibilityIdentifier("gsd.sidebar.matrix")
                sidebarNavLabel(String(localized: "Dashboard"), .dashboard) {
                    sidebarSymbol("chart.bar.xaxis", .dashboard)
                }
                .accessibilityIdentifier("gsd.sidebar.dashboard")
                sidebarNavLabel(String(localized: "Workspace"), .workspace) {
                    sidebarSymbol("point.3.connected.trianglepath.dotted", .workspace)
                }
                .accessibilityIdentifier("gsd.sidebar.workspace")

                Section(String(localized: "Smart Views")) {
                    ForEach(store.pinnedViews) { view in sidebarRow(view) }
                    ForEach(BuiltInSmartViews.all.filter { !store.pinnedSmartViewIds.contains($0.id) }) { view in
                        sidebarRow(view)
                    }
                    ForEach(store.customViews.filter { !store.pinnedSmartViewIds.contains($0.id) }) { view in
                        sidebarRow(view)
                    }
                    Button { editorTarget = .create } label: {
                        Label(String(localized: "New Smart View"), systemImage: "plus")
                    }
                    .tint(Surface.tint)
                }

                Section(String(localized: "Library")) {
                    sidebarNavLabel(String(localized: "Saved"), .saved) { sidebarSymbol("bookmark", .saved) }
                        .accessibilityIdentifier("gsd.sidebar.saved")
                    sidebarNavLabel(String(localized: "Archive"), .archive) { sidebarSymbol("archivebox", .archive) }
                        .accessibilityIdentifier("gsd.sidebar.archive")
                    sidebarNavLabel(String(localized: "Settings"), .settings) { sidebarSymbol("gearshape", .settings) }
                        .accessibilityIdentifier("gsd.sidebar.settings")
                }
            }
            // No opaque fill: the sidebar is system chrome and takes the system's material
            // (edge to edge on macOS 27), per PRODUCT.md principle 6.
            .navigationTitle("GSD")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { palette.showPalette = true } label: {
                        Label(String(localized: "Search"), systemImage: "magnifyingglass")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SyncStatusChip(phase: sync.phase, pendingCount: sync.pendingCount,
                                   health: sync.health) { palette.regularSelection = .settings }
                }
            }
            .sheet(item: $editorTarget) { SmartViewEditorView(target: $0).environment(store) }  // Catalyst re-inject (see above)
            .taskActionFailureAlert($actionFailure)
        } detail: {
            switch palette.regularSelection {
            case .smartView(let id):
                if let view = store.allViews.first(where: { $0.id == id }) {
                    NavigationStack { FilteredTaskListView(view: view) }
                } else {
                    MatrixGridView()
                }
            case .archive:
                NavigationStack { ArchiveListView() }
            case .saved:
                NavigationStack { SavedListView() }
            case .dashboard:
                DashboardView(reportsHanlinContent: true)
            case .workspace:
                NavigationStack {
                    GSDTaskWorkspaceView(store: store,
                        isActive: { palette.regularSelection == .workspace },
                        reportsHanlinBottomControls: true)
                        .navigationTitle(String(localized: "Task workspace"))
                        .navigationBarTitleDisplayMode(.inline)
                        .gsdHanlinToolbar()
                }
            case .settings:
                SettingsView()
            case .matrix, .none:
                MatrixGridView()
            }
        }
    }

    /// A top-level sidebar destination: an ink label beside the given icon (de-blued chrome).
    private func sidebarNavLabel(_ title: String, _ item: RegularItem,
                                 @ViewBuilder icon: () -> some View) -> some View {
        Label {
            Text(title).foregroundStyle(sidebarInk(item, base: Surface.ink))
        } icon: {
            icon()
        }
        .tag(item)
    }

    /// A graphite SF Symbol for a sidebar row, flipped to the selection's contrasting ink.
    private func sidebarSymbol(_ name: String, _ item: RegularItem) -> some View {
        Image(systemName: name).foregroundStyle(sidebarInk(item, base: Surface.ink2))
    }

    /// iPad uses the root ink tint as an opaque selection fill, so paper is its contrasting
    /// label color in both appearances. Catalyst owns its active/inactive selection colors.
    private func sidebarInk(_ item: RegularItem, base: Color) -> AnyShapeStyle {
        #if targetEnvironment(macCatalyst)
        palette.regularSelection == item ? AnyShapeStyle(.primary) : AnyShapeStyle(base)
        #else
        palette.regularSelection == item ? AnyShapeStyle(Surface.paper) : AnyShapeStyle(base)
        #endif
    }

    @ViewBuilder private func sidebarRow(_ view: SmartView) -> some View {
        SmartViewRow(view: view, selected: palette.regularSelection == .smartView(view.id))
            .tag(RegularItem.smartView(view.id))
            .contextMenu {
                let isPinned = store.pinnedSmartViewIds.contains(view.id)
                Button {
                    if isPinned { store.unpin(view.id) } else { store.pin(view.id) }
                } label: {
                    Label(isPinned ? String(localized: "Unpin") : String(localized: "Pin"),
                          systemImage: isPinned ? "pin.slash" : "pin")
                }
                if !view.isBuiltIn {
                    Button { editorTarget = .edit(view) } label: {
                        Label(String(localized: "Edit"), systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        deleteSmartView(view)
                    } label: {
                        Label(String(localized: "Delete"), systemImage: "trash")
                    }
                }
            }
    }

    private func deleteSmartView(_ view: SmartView) {
        _Concurrency.Task { @MainActor in
            do {
                try await store.deleteView(id: view.id)
            } catch {
                actionFailure = TaskActionFailure(String(localized: "Couldn’t delete “\(view.name)”: \(error.localizedDescription)"))
            }
        }
    }
}


/// Account admission changes retire offers in every window without broadcasting
/// a particular window's task action or keeping a second task model.
private struct GSDUndoAccountScope: Equatable {
    let identity: ObjectIdentifier
    let userID: String?
    let isSignedIn: Bool
    let inProgress: Bool
    let hasPendingSwitch: Bool
}
