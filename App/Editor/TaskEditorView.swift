import SwiftUI
import Observation
import UIKit
import GSDModel
import GSDStore
import HanlinChatUI

/// One admitted presentation owns the draft, including fields not yet submitted.
/// Reconstructing the sheet content must not reserve another task ID or discard input.
/// This is transient editor state; persistence still goes only through TaskEditorSave.
@MainActor
@Observable
final class TaskEditorPresentation: Identifiable {
    let id = UUID()
    let original: GSDModel.Task?
    let editingTaskID: String
    let richController = HanlinRichDocumentController()

    var detent: PresentationDetent = .medium
    var subtaskEditMode: EditMode = .inactive
    var title: String
    var description: String
    var richContent: String?
    var quadrant: Quadrant
    var tags: [String]
    var tagDraft = ""
    var subtaskDraft = ""
    var saveError: String?
    var isSaving = false
    var baseline: EditorDraft?
    var confirmingDiscard = false
    var showingRichEditor = false
    var showingDependencyPicker = false
    var dueDate: Date?
    var recurrence: RecurrenceType
    var snoozedUntil: Date?
    var notificationEnabled: Bool
    var notifyBefore: Int?
    var estimateText: String
    var subtasks: [Subtask]
    var dependencies: [String]

    init(request: EditorRequest) {
        switch request {
        case .new(let quadrant, let prefill):
            original = nil
            editingTaskID = IDGenerator.generate(size: IDGenerator.Size.task)
            title = prefill?.title ?? ""
            description = prefill?.descriptionAdditions.joined(separator: "\n") ?? ""
            richContent = nil
            self.quadrant = prefill.map { Quadrant(urgent: $0.urgent, important: $0.important) } ?? quadrant
            tags = prefill?.tags ?? []
            dueDate = nil
            recurrence = .none
            snoozedUntil = nil
            notificationEnabled = false
            notifyBefore = nil
            estimateText = ""
            subtasks = []
            dependencies = []
        case .edit(let task):
            original = task
            editingTaskID = task.id
            title = task.title
            description = task.description
            richContent = task.richContent
            quadrant = task.quadrant
            tags = task.tags
            dueDate = task.dueDate
            recurrence = task.recurrence
            snoozedUntil = task.snoozedUntil
            notificationEnabled = task.notificationEnabled && task.dueDate != nil
            notifyBefore = task.notifyBefore
            estimateText = task.estimatedMinutes.map(String.init) ?? ""
            subtasks = task.subtasks
            dependencies = task.dependencies
        }
    }
}

/// Keeps the root sheet's original account admission through view updates and
/// nested rich-content/dependency presentations. The draft remains available to cancel.
struct AccountBoundTaskEditorView: View {
    private let compactPresenter: Bool
    private let sessionIdentity: ObjectIdentifier
    private let onAdmission: (TaskEditorAccountAdmission) -> Void
    @State private var admission: TaskEditorAccountAdmission
    @State private var presentation: TaskEditorPresentation

    init(request: EditorRequest, compactPresenter: Bool, session: SessionStore,
         onAdmission: @escaping (TaskEditorAccountAdmission) -> Void) {
        _presentation = State(initialValue: TaskEditorPresentation(request: request))
        self.compactPresenter = compactPresenter
        sessionIdentity = ObjectIdentifier(session)
        self.onAdmission = onAdmission
        _admission = State(initialValue: TaskEditorAccountAdmission(session: session))
    }

    var body: some View {
        TaskEditorView(presentation: presentation, compactPresenter: compactPresenter,
                       isActive: { admission.identityOwner == sessionIdentity && admission.isActive })
            .onChange(of: sessionIdentity) { _, _ in admission.invalidate() }
            .onAppear { onAdmission(admission) }
    }
}

struct TaskEditorView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.demoClock) private var demoClock
    @FocusState private var isTitleFocused: Bool

    @Bindable private var presentation: TaskEditorPresentation

    /// Read straight from defaults so the hint also works across the Catalyst sheet boundary.
    @AppStorage(AppGroupDefaults.Key.escalationWindowDays, store: .shared)
    private var escalationWindowRaw = EscalationWindow.default.rawValue

    /// A sheet's own size class can be compact even when its presenter is regular.
    private let compactPresenter: Bool
    private let isActive: @MainActor () -> Bool

    init(presentation: TaskEditorPresentation, compactPresenter: Bool = false,
         isActive: @escaping @MainActor () -> Bool = { true }) {
        self.presentation = presentation
        self.compactPresenter = compactPresenter
        self.isActive = isActive
    }

    /// Where the draft would move while it escalates (spec-escalation §5). The hint shows the target's
    /// words ("Moves to Do First") in the target's ink, like the card marker.
    private var escalationTarget: Escalation.Target? {
        Escalation.editorTarget(quadrant: presentation.quadrant, dueDate: presentation.dueDate,
                              isCompleted: presentation.original?.completed ?? false, isSaved: presentation.original?.isSaved ?? false,
                              now: demoClock ?? .now,
                              window: EscalationWindow(rawValue: escalationWindowRaw) ?? .default,
                              timeZone: .current)
    }

    private var currentDraft: EditorDraft {
        EditorDraft(title: presentation.title, description: presentation.description, quadrant: presentation.quadrant, tags: presentation.tags,
                    dueDate: presentation.dueDate, recurrence: presentation.recurrence, snoozedUntil: presentation.snoozedUntil,
                    notificationEnabled: presentation.notificationEnabled, notifyBefore: presentation.notifyBefore,
                    estimateText: presentation.estimateText, subtasks: presentation.subtasks, dependencies: presentation.dependencies,
                    tagDraft: presentation.tagDraft, subtaskDraft: presentation.subtaskDraft, richContent: presentation.richContent)
    }

    private var hasUnsavedChanges: Bool {
        presentation.richController.hasPendingChanges || (presentation.baseline.map { currentDraft.isDirty(since: $0) } ?? false)
    }

    private func requestCancel() {
        guard !presentation.isSaving, !presentation.richController.isCommitting else { return }
        if hasUnsavedChanges { presentation.confirmingDiscard = true } else { dismiss() }
    }

    /// ⌘S reaches this sheet's Save button from behind the discard alert and the dependency
    /// picker, and it can repeat while a save is running, so those states disable it too.
    private var canSave: Bool {
        !presentation.title.trimmingCharacters(in: .whitespaces).isEmpty
            && !presentation.isSaving && !presentation.richController.isCommitting && !presentation.confirmingDiscard
            && !presentation.showingDependencyPicker && !presentation.showingRichEditor && isActive()
    }

    var body: some View {
        // Compact presenter (iPhone, a narrow iPad or Mac window): the half-height quick edit
        // with an explicit path to the full form. Accessibility sizes start expanded so the
        // expansion prompt cannot crowd out the form. Regular: a page-sized sheet, since the medium
        // detent cut the quadrant picker mid-tile. The presenter's size class, not the device
        // idiom, decides, so a resized window gets a sheet that fits it.
        if compactPresenter {
            if typeSize.isAccessibilitySize {
                editorStack.presentationDetents([.large])
            } else {
                editorStack.presentationDetents([.medium, .large], selection: $presentation.detent)
            }
        } else {
            editorStack.presentationSizing(.page)
        }
    }

    private var editorStack: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Group {
                        Section {
                            TextField(String(localized: "Title"), text: $presentation.title)
                                .focused($isTitleFocused)
                                .accessibilityIdentifier("editor-title")
                                .onChange(of: presentation.title) { _, _ in presentation.saveError = nil }
                        }
                        Section {
                            quadrantPicker
                        } header: {
                            Text(String(localized: "Quadrant"))
                        } footer: {
                            if let target = escalationTarget {
                                Label(target.markUrgentHint, systemImage: "arrow.up")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(target.accent)
                                    .accessibilityIdentifier("escalation-editor-hint")
                            }
                        }
                        Section(String(localized: "Tags")) { tagField }
                        if presentation.richContent?.isEmpty != false {
                            Section(String(localized: "Notes")) {
                                TextField(String(localized: "Description"), text: $presentation.description, axis: .vertical)
                                    .lineLimit(3...8)
                                    .accessibilityIdentifier("editor-description")
                            }
                        }
                        richContentSurface()
                        linksSection
                        dueDateSection
                        recurrenceSection
                    }
                    Group {
                        subtasksSection
                        estimateSection
                        snoozeSection
                        dependenciesSection
                        reminderSection
                        if let errorMessage = presentation.saveError {
                            Section { Text(errorMessage).font(.caption).foregroundStyle(Surface.alert) }
                        }
                    }
                }
                .disabled(presentation.isSaving)
                .scrollContentBackground(.hidden)
                .background(Surface.paper)
                .accessibilityIdentifier("task-editor")
                .tint(Surface.tint)   // baseline calm action tint (carets + true actions, never system blue); picker values → ink3 by role
                .environment(\.editMode, $presentation.subtaskEditMode)
                if compactPresenter && !typeSize.isAccessibilitySize && presentation.detent == .medium {
                    showAllDetailsButton
                        .padding(.top, 8)
                }
            }
            .background(Surface.paper)
            .navigationTitle(presentation.original == nil ? String(localized: "New Task") : String(localized: "Edit Task"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), action: requestCancel)
                        .disabled(presentation.isSaving || presentation.richController.isCommitting)
                        .accessibilityIdentifier("editor-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save"), action: save)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!canSave)
                        .accessibilityIdentifier("editor-save")
                }
            }
            .editorBarNeverMinimizes()
            .onAppear {
                EditorRoutingDiagnostic.record("editor-appeared", editorID: presentation.editingTaskID,
                    state: presentation.original == nil ? "new" : "edit", allowed: isActive(), hasTitle: !presentation.title.isEmpty)
                if presentation.baseline == nil { presentation.baseline = currentDraft }
            }
            .onDisappear {
                EditorRoutingDiagnostic.record("editor-disappeared", editorID: presentation.editingTaskID,
                    state: presentation.original == nil ? "new" : "edit", allowed: isActive(), hasTitle: !presentation.title.isEmpty)
            }
            .onChange(of: presentation.title.isEmpty) { _, empty in
                EditorRoutingDiagnostic.record("editor-title-presence-changed", editorID: presentation.editingTaskID,
                    allowed: isActive(), hasTitle: !empty)
            }
            .onChange(of: isTitleFocused) { _, focused in
                EditorRoutingDiagnostic.record("editor-title-focus-changed", editorID: presentation.editingTaskID,
                    state: focused ? "focused" : "unfocused", allowed: isActive(), hasTitle: !presentation.title.isEmpty)
            }
            .onChange(of: compactPresenter) { _, compact in
                EditorRoutingDiagnostic.record("editor-compact-presenter-changed", editorID: presentation.editingTaskID,
                    state: compact ? "compact" : "regular", hasTitle: !presentation.title.isEmpty)
            }
            .onChange(of: typeSize.isAccessibilitySize) { _, accessibility in
                EditorRoutingDiagnostic.record("editor-accessibility-size-changed", editorID: presentation.editingTaskID,
                    state: accessibility ? "accessibility" : "ordinary", hasTitle: !presentation.title.isEmpty)
            }
            .onChange(of: presentation.detent) { _, value in
                EditorRoutingDiagnostic.record("editor-detent-changed", editorID: presentation.editingTaskID,
                    state: value == .medium ? "medium" : (value == .large ? "large" : "other"),
                    hasTitle: !presentation.title.isEmpty)
            }
            .onChange(of: presentation.showingRichEditor) { _, showing in
                EditorRoutingDiagnostic.record("rich-presentation-changed", editorID: presentation.editingTaskID,
                    state: showing ? "shown" : "hidden", hasTitle: !presentation.title.isEmpty)
            }
            // A swipe-down would drop the draft with no prompt (SwiftUI has no hook for the
            // attempt), so while there are edits the sheet closes only through Cancel or Save.
            .interactiveDismissDisabled(presentation.isSaving || presentation.richController.isCommitting || hasUnsavedChanges)
            // An alert, not a confirmationDialog: on iOS 26 a dialog anchors to Cancel as a popover and
            // drops its cancel-role row, which leaves no visible "Keep Editing".
            .alert(String(localized: "Discard changes?"), isPresented: $presentation.confirmingDiscard) {
                Button(String(localized: "Discard Changes"), role: .destructive) { dismiss() }
                Button(String(localized: "Keep Editing"), role: .cancel) {}
            } message: {
                Text(String(localized: "Your edits to this task will be lost."))
            }
        }
        .sheet(isPresented: $presentation.showingRichEditor) {
            richContentSurface(.editor).environment(store)
        }
        .sheet(isPresented: $presentation.showingDependencyPicker) {
            DependencyPickerView(
                editingTaskID: presentation.editingTaskID,
                currentDependencies: presentation.dependencies,
                onPick: { presentation.dependencies.append($0) }
            )
            .environment(store)  // Catalyst: re-inject store across the (nested) sheet boundary
        }
    }

    private func richContentSurface(_ surface: TaskRichContentSection.Presentation = .section) -> some View {
        TaskRichContentSection(taskID: presentation.editingTaskID, isExistingTask: presentation.original != nil,
            isSaved: presentation.original?.isSaved ?? false, openedAs: presentation.original, richContent: $presentation.richContent,
            description: $presentation.description, isEditorPresented: $presentation.showingRichEditor,
            controller: presentation.richController, presentation: surface)
    }

    /// Visible only at the iPhone medium detent: due date, subtasks, dependencies and
    /// more live below the fold, and the grabber alone doesn't say so.
    private var showAllDetailsButton: some View {
        Button {
            isTitleFocused = false
            withAnimation { presentation.detent = .large }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.up")
                Text(String(localized: "Show all details"))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Surface.tint)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Surface.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Surface.hairline, lineWidth: 1))
            .shadow(color: Surface.shadow.opacity(0.10), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 6)
        .accessibilityIdentifier("editor-show-all-details")
        .accessibilityHint(String(localized: "Expands the editor to show every section"))
    }

    /// 2×2 picker mirroring the matrix. Each cell shows its quadrant icon + name in
    /// the quadrant accent; the selected cell fills with the quadrant wash + a full
    /// accent border, unselected cells carry only a faint accent-tinted border (§3).
    private var quadrantPicker: some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem()] : [GridItem(), GridItem()], spacing: 10) {
            ForEach(Quadrant.allCases, id: \.self) { q in
                let selected = presentation.quadrant == q
                Button { presentation.quadrant = q } label: {
                    VStack(spacing: 8) {
                        Image(systemName: QuadrantStyle.symbol(q)).font(.title3)
                        Text(q.title).font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(QuadrantStyle.accent(q))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16).padding(.horizontal, 10)
                    .background(selected ? QuadrantStyle.wash(q) : Surface.surface,
                                in: RoundedRectangle(cornerRadius: Radius.input, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.input, style: .continuous)
                            .strokeBorder(QuadrantStyle.accent(q).opacity(selected ? 1 : 0.35),
                                          lineWidth: selected ? 2 : 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .listRowBackground(Color.clear)
    }

    private var tagField: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !presentation.tags.isEmpty {
                HStack(spacing: 8) {
                    ForEach(presentation.tags, id: \.self) { tag in tagChip(tag) }
                }
            }
            HStack {
                TextField(String(localized: "Add tag"), text: $presentation.tagDraft)
                    .onSubmit(addTag)
                    .onChange(of: presentation.tagDraft) { _, new in if new.hasSuffix(",") { addTag() } }
                Button(String(localized: "Add"), action: addTag)
                    .disabled(presentation.tagDraft.trimmingCharacters(in: CharacterSet(charactersIn: " ,#")).isEmpty
                              || presentation.tags.count >= FieldLimits.maxTags)
            }
        }
    }

    /// An editable tag chip: the app's one tag capsule (graphite on the sunken fill, as in
    /// `TaskCardView.tagRow` and `CaptureBar`) plus a distinct, comfortably tappable remove
    /// control. Tags are metadata, so the chip never takes the quadrant's color.
    private func tagChip(_ tag: String) -> some View {
        HStack(spacing: 4) {
            Text("#\(tag)").font(.footnote)
            Button {
                presentation.tags.removeAll { $0 == tag }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.footnote)
                    .frame(width: 44, height: 44)   // HIG-minimum hit target (§12.3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Remove tag \(tag)"))
        }
        .foregroundStyle(Surface.ink2)
        .padding(.leading, 10).padding(.trailing, 2)
        .background(Surface.sunken, in: Capsule())
    }

    /// Read-only, tappable links detected in the description (design-spec 2026-06-24).
    /// Each label *is* its own URL (no spoofing), and `Link` opens the system browser
    /// via the environment `openURL`. Validation happens in `LinkDetector`/`URLSanitizer`
    /// (http/https only) — this view never hands an unvetted URL to the OS. Renders
    /// nothing when the description holds no safe URL.
    @ViewBuilder private var linksSection: some View {
        let links = LinkDetector.detect(in: presentation.description)
        if !links.isEmpty {
            Section(String(localized: "Links")) {
                ForEach(links, id: \.self) { url in
                    Link(destination: url) {
                        Label {
                            Text(verbatim: url.absoluteString)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } icon: {
                            Image(systemName: "link")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Surface.tint)
                    }
                    .accessibilityHint(String(localized: "Opens in your browser"))
                }
            }
        }
    }

    private var dueDateSection: some View {
        Section(String(localized: "Due Date")) {
            Toggle(String(localized: "Has due date"), isOn: Binding(
                get: { presentation.dueDate != nil },
                set: { presentation.dueDate = $0 ? (presentation.dueDate ?? Calendar.current.startOfDay(for: .now)) : nil }
            ))
            .tint(Surface.tint)   // toggles read the single interactive tint, not a third "on" color
            if presentation.dueDate != nil {
                DueDateFields(dueDate: Binding(get: { presentation.dueDate ?? .now }, set: { presentation.dueDate = $0 }))
            }
            DueDatePresetRow(dueDate: $presentation.dueDate)
        }
    }

    private var recurrenceSection: some View {
        Section(String(localized: "Repeat")) {
            Picker(String(localized: "Recurrence"), selection: $presentation.recurrence) {
                ForEach(RecurrenceType.allCases, id: \.self) { kind in
                    Text(recurrenceLabel(kind)).tag(kind)
                }
            }
            .tint(Surface.ink3)   // value (e.g. "Never") reads graphite, not tide
        }
    }

    private var subtasksSection: some View {
        Section {
            ForEach($presentation.subtasks) { $subtask in
                HStack {
                    Button {
                        subtask.completed.toggle()
                    } label: {
                        Image(systemName: subtask.completed ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(subtask.completed ? String(localized: "Mark incomplete") : String(localized: "Mark complete"))
                    .accessibilityHint(subtask.title)
                    TextField(String(localized: "Subtask"), text: $subtask.title)
                        .strikethrough(subtask.completed)
                }
            }
            .onDelete { presentation.subtasks.remove(atOffsets: $0) }
            .onMove { presentation.subtasks.move(fromOffsets: $0, toOffset: $1) }
            HStack {
                TextField(String(localized: "Add subtask"), text: $presentation.subtaskDraft)
                    .onSubmit(addSubtask)
                Button(String(localized: "Add"), action: addSubtask)
                    .disabled(presentation.subtaskDraft.trimmingCharacters(in: .whitespaces).isEmpty
                              || presentation.subtasks.count >= FieldLimits.maxSubtasks)
            }
        } header: {
            HStack {
                Text(String(localized: "Subtasks"))
                Spacer()
                if presentation.subtasks.count > 1 {
                    Button(presentation.subtaskEditMode.isEditing
                           ? String(localized: "Done")
                           : String(localized: "Reorder")) {
                        withAnimation { presentation.subtaskEditMode = presentation.subtaskEditMode.isEditing ? .inactive : .active }
                    }
                    .font(.footnote)
                    .textCase(nil)
                }
            }
        }
    }

    private var estimateSection: some View {
        Section(String(localized: "Estimate")) {
            HStack {
                TextField(String(localized: "Minutes"), text: $presentation.estimateText)
                    .keyboardType(.numberPad)
                Spacer()
                Text(trackedReadout).font(.caption).foregroundStyle(trackedColor)
            }
        }
    }

    private var snoozeSection: some View {
        Section(String(localized: "Snooze")) {
            if let snoozeDate = presentation.snoozedUntil, snoozeDate > .now {
                HStack {
                    Text(RelativeDate.remainingString(until: snoozeDate))
                    Spacer()
                    Button(String(localized: "Clear"), role: .destructive) {
                        presentation.snoozedUntil = nil
                    }
                }
            }
            Menu(String(localized: "Snooze for…")) {
                ForEach(snoozeMenuPresets, id: \.0) { label, preset in
                    Button(label) {
                        presentation.snoozedUntil = Date.now.addingTimeInterval(
                            min(preset.interval, FieldLimits.maxSnoozeInterval))
                    }
                }
            }
        }
    }

    /// Reminder controls (product spec §9) — shown only when a due date is set. The picker's
    /// `None` selection disables the reminder; any offset enables it with that `notifyBefore`.
    /// Offsets are the canonical §5.4 presets; an off-list stored value (0 or 5 from an older
    /// editor, or anything synced) renders as its own row rather than snapping — mirroring the
    /// web's reminder control, so editing never silently rewrites the user's choice.
    @ViewBuilder private var reminderSection: some View {
        if presentation.dueDate != nil {
            Section(String(localized: "Reminder")) {
                Picker(String(localized: "Remind me"), selection: reminderSelection) {
                    Text(String(localized: "None")).tag(ReminderOption.none)
                    ForEach(NotificationSettings.reminderOptions(including: presentation.notifyBefore), id: \.self) { minutes in
                        Text(reminderLabel(minutes)).tag(ReminderOption.offset(minutes))
                    }
                }
                .tint(Surface.ink3)   // value graphite
            }
        }
    }

    /// Label for a reminder offset. Exact hour/day multiples read naturally; anything else
    /// stays in minutes so the label never misstates the stored value.
    private func reminderLabel(_ minutes: Int) -> String {
        if minutes == 0 { return String(localized: "At due time") }
        if minutes == 1 { return String(localized: "1 minute before") }
        if minutes < 60 || minutes % 60 != 0 { return String(localized: "\(minutes) minutes before") }
        if minutes < 1440 {
            let hours = minutes / 60
            return hours == 1 ? String(localized: "1 hour before")
                              : String(localized: "\(hours) hours before")
        }
        if minutes % 1440 != 0 { return String(localized: "\(minutes / 60) hours before") }
        let days = minutes / 1440
        return days == 1 ? String(localized: "1 day before")
                         : String(localized: "\(days) days before")
    }

    /// The reminder picker's options. `.none` = no reminder; `.offset(m)` = m minutes before due.
    private enum ReminderOption: Hashable { case none, offset(Int) }

    /// Binds the picker to `notificationEnabled` + `notifyBefore`. Selecting `.none` disables;
    /// selecting an offset enables with that value. When enabled but `notifyBefore` is nil
    /// (legacy/new), the displayed selection falls back to the store's `defaultReminder` — always
    /// one of `NotificationSettings.allowedReminders`, and the offered rows come from
    /// `reminderOptions(including:)` (presets + the stored value if off-list), so the Picker
    /// never renders blank. Enabling a reminder requests OS authorization contextually (§9.2:
    /// "when the user … sets a due date with a reminder") — a no-op if already asked/determined.
    private var reminderSelection: Binding<ReminderOption> {
        Binding(
            get: {
                guard presentation.notificationEnabled else { return .none }
                return .offset(presentation.notifyBefore ?? store.notificationSettings.defaultReminder)
            },
            set: { option in
                switch option {
                case .none:
                    presentation.notificationEnabled = false   // Off keeps the number (D-10), so turning it back on restores it
                case .offset(let minutes):
                    presentation.notificationEnabled = true
                    presentation.notifyBefore = minutes
                    _Concurrency.Task { await store.requestNotificationAuthorization() }
                }
            }
        )
    }

    private var dependenciesSection: some View {
        Section(String(localized: "Dependencies")) {
            ForEach(presentation.dependencies, id: \.self) { depID in
                HStack {
                    Text(store.tasks.first { $0.id == depID }?.title
                         ?? String(localized: "Unknown task"))
                    Spacer()
                    Button(role: .destructive) {
                        presentation.dependencies.removeAll { $0 == depID }
                    } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Remove dependency"))
                }
            }
            Button(String(localized: "Add dependency…")) { presentation.showingDependencyPicker = true }
                .disabled(presentation.dependencies.count >= FieldLimits.maxDependencies)
        }
    }

    private func addSubtask() {
        let subtaskTitle = presentation.subtaskDraft.trimmingCharacters(in: .whitespaces)
        presentation.subtaskDraft = ""
        guard !subtaskTitle.isEmpty, presentation.subtasks.count < FieldLimits.maxSubtasks else { return }
        presentation.subtasks.append(Subtask(id: IDGenerator.generate(size: IDGenerator.Size.task),
                                title: String(subtaskTitle.prefix(FieldLimits.subtaskTitleRange.upperBound)),
                                completed: false))
    }

    /// "Tracked Xm of Ym estimated" — over-estimate styled in the alert color (§6.9).
    private var trackedMinutes: Int { TimeTracking.timeSpentMinutes(presentation.original?.timeEntries ?? []) }
    private var trackedReadout: String {
        let tracked = TimeTracking.format(minutes: trackedMinutes)
        guard let estimate = Int(presentation.estimateText), estimate > 0 else {
            return String(localized: "Tracked \(tracked)")
        }
        return String(localized: "Tracked \(tracked) of \(TimeTracking.format(minutes: estimate))")
    }
    private var trackedColor: Color {
        guard let estimate = Int(presentation.estimateText), estimate > 0 else { return Surface.ink3 }
        return trackedMinutes > estimate ? Surface.alert : Surface.ink3
    }

    /// The six §6.7 snooze presets, labels localized. (The matrix row in Group D
    /// uses the same list; a six-entry UI literal is clearer duplicated than shared.)
    private var snoozeMenuPresets: [(String, SnoozePreset)] {
        [(String(localized: "15 minutes"), .fifteenMinutes),
         (String(localized: "30 minutes"), .thirtyMinutes),
         (String(localized: "1 hour"), .oneHour),
         (String(localized: "3 hours"), .threeHours),
         (String(localized: "Tomorrow"), .tomorrow),
         (String(localized: "Next week"), .nextWeek)]
    }

    private func recurrenceLabel(_ kind: RecurrenceType) -> String {
        switch kind {
        case .none:    String(localized: "Never")
        case .daily:   String(localized: "Daily")
        case .weekly:  String(localized: "Weekly")
        case .monthly: String(localized: "Monthly")
        }
    }

    private func addTag() {
        let t = presentation.tagDraft.trimmingCharacters(in: CharacterSet(charactersIn: " ,#")).lowercased()
        presentation.tagDraft = ""
        guard !t.isEmpty, FieldLimits.tagLengthRange.contains(t.count), !presentation.tags.contains(t), presentation.tags.count < FieldLimits.maxTags else { return }
        presentation.tags.append(t)
    }

    private func save() {
        EditorRoutingDiagnostic.record("save-invoked", editorID: presentation.editingTaskID,
            allowed: canSave, hasTitle: !presentation.title.isEmpty)
        guard canSave else { return }
        presentation.isSaving = true
        _Concurrency.Task { @MainActor in
            do {
                let operation = TaskEditorSave(store: store, isActive: isActive)
                let saved = try await operation.save(openedAs: presentation.original) {
                    // The original renderer acknowledges every pending field before this draft is read.
                    EditorRoutingDiagnostic.record("prepare-renderer-began", editorID: presentation.editingTaskID)
                    try await presentation.richController.commitPendingChanges()
                    EditorRoutingDiagnostic.record("prepare-renderer-returned", editorID: presentation.editingTaskID)
                    // Flush typed-but-unsubmitted draft entries: the tag/subtask fields only commit
                    // on return (or a trailing comma, for tags), so tapping Save with a pending draft
                    // would otherwise silently drop it. Both adders no-op when their draft is empty.
                    addTag()
                    addSubtask()
                    var task: Task
                    if let openedTask = presentation.original {
                        // Keep these tidy-ups in step with `EditorMerge.untouched`, which the merge compares
                        // against so they don't count as edits.
                        task = openedTask
                        task.title = presentation.title.trimmingCharacters(in: .whitespaces)
                        task.description = presentation.description
                        task.richContent = presentation.richContent
                        task.urgent = presentation.quadrant.isUrgent
                        task.important = presentation.quadrant.isImportant
                        task.tags = presentation.tags
                        // C2: due date + recurrence
                        task.dueDate = presentation.dueDate
                        // Phase-4: the editor's reminder controls drive these (§9). Clearing the due date
                        // also clears the reminder (a reminder is meaningless without a due date).
                        // D-10: the offset is always a number and Off keeps it. This stays in step with
                        // `EditorMerge.untouched`, which resolves a null offset the same way.
                        task.notificationEnabled = presentation.dueDate != nil && presentation.notificationEnabled
                        task.notifyBefore = presentation.notifyBefore ?? store.notificationSettings.defaultReminder
                        task.recurrence = presentation.recurrence
                        task.snoozedUntil = presentation.snoozedUntil
                        task.estimatedMinutes = FieldLimits.normalizedEstimate(Int(presentation.estimateText))
                        // C3: subtasks
                        task.subtasks = presentation.subtasks
                        // C4: dependencies
                        task.dependencies = presentation.dependencies
                    } else {
                        let now = Date.now
                        task = Task(id: presentation.editingTaskID,
                                    title: presentation.title.trimmingCharacters(in: .whitespaces),
                                    description: presentation.description,
                                    urgent: presentation.quadrant.isUrgent, important: presentation.quadrant.isImportant,
                                    createdAt: now, updatedAt: now,
                                    dueDate: presentation.dueDate,
                                    recurrence: presentation.recurrence,
                                    tags: presentation.tags,
                                    subtasks: presentation.subtasks,
                                    dependencies: presentation.dependencies,
                                    notifyBefore: presentation.notifyBefore,   // nil here: the store resolves it to the Default reminder (D-10)
                                    notificationEnabled: presentation.dueDate != nil && presentation.notificationEnabled,
                                    snoozedUntil: presentation.snoozedUntil,
                                    estimatedMinutes: FieldLimits.normalizedEstimate(Int(presentation.estimateText)), richContent: presentation.richContent)
                    }
                    return task
                }
                EditorRoutingDiagnostic.record("canonical-save-returned", editorID: presentation.editingTaskID, allowed: saved)
                guard saved else {
                    presentation.saveError = String(localized: "That task no longer exists, so your changes weren't saved.")
                    presentation.isSaving = false
                    return
                }
                EditorRoutingDiagnostic.record("editor-dismiss-requested", editorID: presentation.editingTaskID)
                dismiss()
            } catch let error as ValidationError {
                EditorRoutingDiagnostic.record("save-failed", editorID: presentation.editingTaskID, state: "validation")
                presentation.saveError = error.message
                presentation.isSaving = false
            } catch {
                EditorRoutingDiagnostic.record("save-failed", editorID: presentation.editingTaskID,
                    state: String(describing: type(of: error)))
                presentation.saveError = String(localized: "Couldn't save. Please try again.")
                presentation.isSaving = false
            }
        }
    }
}

extension View {
    /// Keeps the sheet's bar, and with it Cancel and Save, through a scroll. On the iPhone
    /// Duo's outer display the system minimizes a sheet's horizontal bar as the form scrolls
    /// (iOS 27.1), and text-only items have no vertical home, so they vanished with it.
    @ViewBuilder func editorBarNeverMinimizes() -> some View {
        if #available(iOS 27, macOS 27, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}
