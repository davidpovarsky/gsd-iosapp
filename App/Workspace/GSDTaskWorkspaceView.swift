import SwiftUI
import GSDModel
import GSDStore
import GSDHanlinAgent
import HanlinHostContracts
import TaskVisualizationKit

/// Every view is a projection of the existing store; no card owns a second task value.
struct GSDTaskWorkspaceView: View {
    let store: TaskStore
    var request = GSDTaskWorkspaceRequest()
    var isActive: @MainActor () -> Bool = { true }
    var reportsHanlinBottomControls = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.gsdHanlinBottomOverlayExclusionFrame) private var hanlinOverlayExclusionFrame
    @Environment(\.gsdHanlinBottomControlsReporter) private var reportHanlinBottomControls
    @Environment(SessionStore.self) private var session
    @Environment(UndoTaskController.self) private var undo: UndoTaskController?
    @State private var editor: WorkspaceEditor?
    @State private var presentationSession = GSDTaskWorkspacePresentationSession(
        store: GSDTaskWorkspacePresentationDefaults.store)

    var body: some View {
        let bottomControlsOwner = presentationSession.presentationIdentity
        let presentationAdmission = presentationSession.actionAdmission
        let hostAdmission = isActive
        let actionAdmission: @MainActor () -> Bool = {
            hostAdmission() && presentationAdmission()
        }
        let bottomControlsReporter: @MainActor (CGRect?) -> Void = { frame in
            if frame != nil {
                guard actionAdmission() else { return }
            }
            reportHanlinBottomControls?(bottomControlsOwner, frame)
        }
        // The host keeps its connection lifetime; only the Kit's transient state is scoped.
        ZStack {
            TaskWorkspaceView(
                snapshot: snapshot,
                initialPresentation: TaskWorkspacePresentation(rawValue: request.presentation.rawValue) ?? .graph,
                presentationState: presentationSession.binding,
                graphBottomOverlayExclusionFrame: hanlinOverlayExclusionFrame,
                onBottomControlsFrameChange: reportsHanlinBottomControls ? bottomControlsReporter : nil,
                onAction: { action in try await perform(action, isActive: actionAdmission) }
            )
            .id(bottomControlsOwner)
            .opacity(store.hasLoadedTasks ? 1 : 0)
            .allowsHitTesting(store.hasLoadedTasks)
            .accessibilityHidden(!store.hasLoadedTasks)
        }
        .overlay {
            if !store.hasLoadedTasks {
                if taskObservationNeedsRetry {
                    taskObservationNotice(isActive: actionAdmission)
                        .padding()
                } else {
                    ProgressView(String(localized: "Loading tasks…"))
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("task-workspace.observation-loading")
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if store.hasLoadedTasks && taskObservationNeedsRetry {
                taskObservationNotice(isActive: actionAdmission)
                    .padding(.horizontal)
            }
        }
        .sheet(item: $editor) { target in
            let active = isActive()
            let compact = sizeClass == .compact
            let _ = EditorRoutingDiagnostic.record("workspace-sheet-context",
                routeID: presentationSession.presentationIdentity, editorID: target.id,
                state: compact ? "compact" : "regular", allowed: active, deduplicate: true)
            if active {
                switch target {
                case .task(let request, _, let admission):
                    TaskEditorView(request: request, compactPresenter: compact,
                                   isActive: admission)
                        .environment(store)
                case .saved(let target, _):
                    SavedEditorView(target: target).environment(store)
                }
            }
        }
        .onChange(of: editor?.id) { old, new in
            EditorRoutingDiagnostic.record("workspace-editor-changed",
                routeID: bottomControlsOwner, editorID: new,
                state: new == nil ? "dismissed" : (old == nil ? "presented" : "replaced"))
        }
        .onChange(of: presentationSession.presentationIdentity) { old, new in
            EditorRoutingDiagnostic.record("workspace-generation-changed",
                routeID: new, editorID: editor?.id, state: old.uuidString)
        }
        .onAppear {
            EditorRoutingDiagnostic.record("workspace-appeared",
                routeID: bottomControlsOwner, editorID: editor?.id, allowed: actionAdmission())
        }
        .task(id: presentationConnection) {
            EditorRoutingDiagnostic.record("workspace-connect-began",
                routeID: presentationSession.presentationIdentity, editorID: editor?.id)
            let observedSession = session
            presentationSession.connect(identityOwner: ObjectIdentifier(observedSession),
                                        rootTaskIDs: request.taskIDs) { [weak observedSession] in
                guard let observedSession else { return nil }
                return GSDTaskWorkspacePresentationAccount.validated(
                    isSignedIn: observedSession.isSignedIn,
                    userID: observedSession.currentUserID,
                    inProgress: observedSession.inProgress,
                    hasPendingAccountSwitch: observedSession.pendingAccountSwitch != nil)
            }
            EditorRoutingDiagnostic.record("workspace-connect-returned",
                routeID: presentationSession.presentationIdentity, editorID: editor?.id)
        }
        .onChange(of: reportsHanlinBottomControls) { _, reports in
            if !reports { reportHanlinBottomControls?(bottomControlsOwner, nil) }
        }
        .onDisappear {
            EditorRoutingDiagnostic.record("workspace-disappeared",
                routeID: bottomControlsOwner, editorID: editor?.id, allowed: actionAdmission())
            if reportsHanlinBottomControls {
                reportHanlinBottomControls?(bottomControlsOwner, nil)
            }
            presentationSession.disconnect()
        }
    }

    private var taskObservationNeedsRetry: Bool {
        store.taskObservationState == .failed || store.taskObservationState == .stopped
    }

    private func taskObservationNotice(isActive: @escaping @MainActor () -> Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(store.hasLoadedTasks || store.taskObservationState == .stopped
                  ? String(localized: "Task updates have stopped.")
                  : String(localized: "Couldn't load tasks."),
                  systemImage: "exclamationmark.triangle")
                .font(.headline)
                .accessibilityIdentifier("task-workspace.observation-status")
            if store.hasLoadedTasks {
                Text(String(localized: "Showing the last loaded tasks."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button(String(localized: "Retry")) {
                guard isActive() else { return }
                store.retryTaskObservation()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(!isActive())
            .accessibilityIdentifier("task-workspace.observation-retry")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var presentationConnection: GSDTaskWorkspacePresentationConnection {
        .init(identity: ObjectIdentifier(session),
              rootTaskIDs: GSDTaskWorkspacePresentationScope.canonicalRoots(request.taskIDs))
    }

    private var snapshot: TaskWorkspaceSnapshot {
        let allTasks = store.tasks
        let graph = DependencyGraph(tasks: allTasks)
        let visible = request.visibleTasks(in: allTasks)
        let tasks = visible.map { task in
            VisualTask(
                id: task.id, title: task.title,
                subtitle: task.isSaved ? String(localized: "Saved prerequisite") : task.description,
                laneID: task.isSaved ? "saved-reference" : task.quadrant.rawValue,
                isCompleted: task.completed, isBlocked: graph.isBlocked(task.id),
                isReadOnly: task.isSaved, dueDate: task.dueDate, plannedDate: task.plannedDate,
                estimatedMinutes: task.estimatedMinutes, dependencyIDs: task.dependencies,
                subtaskCount: task.subtasks.count,
                completedSubtaskCount: task.subtasks.filter(\.completed).count)
        }
        var lanes = Quadrant.allCases.map {
            VisualTaskLane(id: $0.rawValue, title: $0.title, tone: tone(for: $0))
        }
        if visible.contains(where: \.isSaved) {
            lanes.append(.init(id: "saved-reference", title: String(localized: "Saved references")))
        }
        return TaskWorkspaceSnapshot(
            title: request.title ?? String(localized: "Task workspace"),
            tasks: tasks, lanes: lanes, warnings: warnings(allTasks: allTasks, visible: visible),
            allowsPlannedDate: true)
    }

    private func warnings(allTasks: [GSDModel.Task], visible: [GSDModel.Task]) -> [String] {
        let existingIDs = Set(allTasks.map(\.id))
        var warnings: [String] = []
        if request.taskIDs?.contains(where: { !existingIDs.contains($0) }) == true {
            warnings.append(String(localized: "Some selected tasks are no longer available."))
        }
        if visible.contains(where: { $0.dependencies.contains(where: { !existingIDs.contains($0) }) }) {
            warnings.append(String(localized: "Some prerequisites are no longer available. Open the task to review its dependencies."))
        }
        if visible.contains(where: \.isSaved) {
            warnings.append(String(localized: "Saved prerequisites still block their dependents. Open them to return them to the matrix."))
        }
        return warnings
    }

    @MainActor
    private func perform(_ action: TaskWorkspaceAction,
                         isActive: @escaping @MainActor () -> Bool) async throws {
        guard isActive() else { throw HanlinHostError.staleContext }
        let commands = GSDTaskWorkspaceMutations(store: store, isActive: isActive)
        let receipt: TaskMutationReceipt?
        switch action {
        case .openTask(let id):
            guard let task = try await store.fetchTask(id: id) else {
                throw GSDTaskWorkspaceError.missingTask
            }
            guard isActive() else { throw HanlinHostError.staleContext }
            EditorRoutingDiagnostic.record("workspace-open-editor-requested",
                routeID: presentationSession.presentationIdentity,
                editorID: editor?.id, state: task.isSaved ? "saved" : "edit", allowed: isActive())
            let presentationID = UUID()
            editor = task.isSaved
                ? .saved(.returnToMatrix(task), presentationID: presentationID)
                : .task(.edit(task), presentationID: presentationID, isActive: isActive)
            return
        case .createTask:
            EditorRoutingDiagnostic.record("workspace-create-editor-requested",
                routeID: presentationSession.presentationIdentity, editorID: editor?.id, allowed: isActive())
            editor = .task(.new(.notUrgentImportant, prefill: nil),
                           presentationID: UUID(), isActive: isActive)
            return
        case .setCompleted(let id, let completed):
            receipt = try await commands.setCompleted(id: id, completed: completed)
        case .moveTask(let id, let laneID):
            guard let quadrant = Quadrant(rawValue: laneID) else {
                throw GSDTaskWorkspaceError.invalidLane
            }
            receipt = try await commands.moveTask(id: id, quadrant: quadrant)
        case .setDueDate(let id, let date):
            receipt = try await commands.setDueDate(id: id, date: date)
        case .setPlannedDate(let id, let date):
            receipt = try await commands.setPlannedDate(id: id, date: date)
        case .addDependency(let prerequisiteID, let dependentID):
            receipt = try await commands.addDependency(prerequisiteID: prerequisiteID, dependentID: dependentID)
        case .removeDependency(let prerequisiteID, let dependentID):
            receipt = try await commands.removeDependency(prerequisiteID: prerequisiteID, dependentID: dependentID)
        }
        // No-op, failed and stale presentations never create an Undo offer. This
        // controller belongs to the presenting window, not a global notification.
        if let receipt, isActive() { undo?.noteCommitted(receipt) }
    }

    private func tone(for quadrant: Quadrant) -> TaskVisualTone {
        switch quadrant {
        case .urgentImportant: .red
        case .notUrgentImportant: .blue
        case .urgentNotImportant: .orange
        case .notUrgentNotImportant: .green
        }
    }
}

// Each accepted open action owns one stable presentation token. Sequential new
// requests share a domain ID, but each opens a separate sheet lifetime.
private enum WorkspaceEditor: Identifiable {
    case task(EditorRequest, presentationID: UUID, isActive: @MainActor () -> Bool)
    case saved(SavedEditorTarget, presentationID: UUID)

    var id: String {
        switch self {
        case .task(_, let presentationID, _): "task-\(presentationID.uuidString)"
        case .saved(_, let presentationID): "saved-\(presentationID.uuidString)"
        }
    }
}

struct GSDWorkspaceSheet: Identifiable {
    let id = UUID()
    var request = GSDTaskWorkspaceRequest()
}

struct GSDTaskWorkspaceSheet: View {
    let store: TaskStore
    let request: GSDTaskWorkspaceRequest
    var isActive: @MainActor () -> Bool = { true }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GSDTaskWorkspaceView(store: store, request: request, isActive: isActive)
                .navigationTitle(String(localized: "Task workspace"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "Close")) { dismiss() }
                    }
                }
        }
        .accessibilityIdentifier("gsd.task-workspace.expanded")
    }
}


@MainActor
private enum GSDTaskWorkspacePresentationDefaults {
    // Existing App-Group UI preferences; HarnessLaunch supplies its reset, isolated suite.
    static let store = GSDTaskWorkspacePresentationStore(defaults: .shared)
}

private struct GSDTaskWorkspacePresentationConnection: Hashable {
    let identity: ObjectIdentifier
    let rootTaskIDs: [String]?
}
