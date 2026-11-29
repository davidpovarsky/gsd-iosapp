import SwiftUI
import GSDModel
import GSDStore
import GSDHanlinAgent
import HanlinPresentationKit
import HanlinChatUI

/// The same content is shown when opening a task, its reminder, or Saved notes.
struct TaskRichContentSection: View {
    enum Presentation { case section, editor }
    @Environment(TaskStore.self) private var store
    @Environment(\.openURL) private var openURL
    let taskID: String
    let isExistingTask: Bool
    var isSaved = false
    var openedAs: GSDModel.Task? = nil
    @Binding var richContent: String?
    @Binding var description: String
    @Binding var isEditorPresented: Bool
    var presentation: Presentation = .section
    @State private var failure: String?
    @State private var confirmingClear = false

    private var document: HanlinRichDocument? {
        try? GSDRichContent.document(taskID: taskID, richContent: richContent, description: description)
    }

    var body: some View {
        switch presentation {
        case .section: section
        case .editor: editor
        }
    }

    private var section: some View {
        Section {
            if let document {
                if richContent?.isEmpty == false {
                    HanlinRichDocumentView(document: document, onChange: acceptChange, perform: perform)
                }
                Button {
                    isEditorPresented = true
                } label: {
                    Label(richContent?.isEmpty != false ? String(localized: "Add rich content") : String(localized: "Edit rich content"),
                          systemImage: "doc.richtext")
                }
                .accessibilityIdentifier("task-rich-content-edit")
            } else {
                if !description.isEmpty { Text(description).textSelection(.enabled) }
                Text(String(localized: "This content needs a newer version of GSD. Your original content is preserved."))
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("task-rich-content-unavailable")
            }
            if richContent?.isEmpty == false || (isExistingTask && richContent == nil) {
                Button(String(localized: "Use plain notes"), role: .destructive) { confirmingClear = true }
                    .accessibilityIdentifier("task-rich-content-clear")
            }
            if let failure {
                Text(failure).font(.callout).foregroundStyle(Surface.alert)
                    .accessibilityIdentifier("task-rich-content-error")
            }
        } header: {
            Text(String(localized: "Rich content"))
        } footer: {
            if richContent?.isEmpty != false {
                Text(String(localized: "Add text, checklists, cards, tables, charts or forms inside this task and its reminder."))
            }
        }
        .alert(String(localized: "Use plain notes?"), isPresented: $confirmingClear) {
            Button(String(localized: "Use plain notes"), role: .destructive) { richContent = ""; failure = nil }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Keep the notes shown on this device. When you save, they will replace any rich content for this task, including its cloud copy when you sync."))
        }
    }

    // Presentation is owned by the stable task/saved editor root. A Form section
    // can leave the rendered row tree while a nested sheet is being presented.
    @ViewBuilder private var editor: some View {
        if let document {
            TaskRichContentEditor(document: document,
                actions: isExistingTask ? GSDRichContent.actions.filter { !isSaved || $0.id == "save_content" } : [],
                save: accept, perform: perform)
        } else {
            ContentUnavailableView(String(localized: "Rich content"), systemImage: "doc.richtext",
                description: Text(String(localized: "This content needs a newer version of GSD. Your original content is preserved.")))
        }
    }

    private func accept(_ next: HanlinRichDocument) throws {
        let normalized = try next.updatingSnapshot(next.snapshot)
        try normalized.validate(expectedIdentity: GSDRichContent.identity(taskID: taskID))
        let encoded = try normalized.encodedJSON()
        richContent = encoded
        description = GSDRichContent.fallback(normalized.plainText)
        failure = nil
    }

    private func acceptChange(_ next: HanlinRichDocument) {
        do { try accept(next) } catch { failure = error.localizedDescription }
    }

    private func perform(_ action: PresentationAction) async throws -> PresentationValue {
        let current = try GSDRichContent.document(taskID: taskID, richContent: richContent, description: description)
        return try await perform(action, document: current)
    }

    private func perform(_ action: PresentationAction, document: HanlinRichDocument) async throws -> PresentationValue {
        try GSDRichContent.validate(action: action, document: document, taskID: taskID)
        if let url = action.richDocumentURL {
            guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil, url.user == nil, url.password == nil else {
                throw GSDRichContentError.unsupportedURL
            }
            let accepted = await withCheckedContinuation { continuation in
                openURL(url) { continuation.resume(returning: $0) }
            }
            guard accepted else { throw GSDRichContentError.unsupportedURL }
            return .object(["opened": .bool(true)])
        }
        if GSDRichContent.isLocalStateCommit(action) {
            return try await GSDTaskRichContentActions(store: store)
                .perform(action, document: document, taskID: taskID, openedAs: openedAs)
        }
        guard isExistingTask else { throw GSDRichContentError.missingTask }
        let result = try await GSDTaskRichContentActions(store: store)
            .perform(action, document: document, taskID: taskID, openedAs: openedAs)
        if case .object(let metadata) = result, metadata["contentSaved"] == .bool(true) {
            try accept(document)
        }
        return result
    }
}

/// The original SDK owns the controls. GSD owns draft history and the save boundary.
private struct TaskRichContentEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var history: GSDRichDocumentHistory
    @State private var confirmingDiscard = false
    @State private var failure: String?
    private let initial: HanlinRichDocument
    private let actions: [HanlinRichDocumentAction]
    private let save: (HanlinRichDocument) throws -> Void
    private let perform: (PresentationAction, HanlinRichDocument) async throws -> PresentationValue

    init(document: HanlinRichDocument, actions: [HanlinRichDocumentAction],
         save: @escaping (HanlinRichDocument) throws -> Void,
         perform: @escaping (PresentationAction, HanlinRichDocument) async throws -> PresentationValue) {
        initial = document; self.actions = actions; self.save = save; self.perform = perform
        _history = State(initialValue: GSDRichDocumentHistory(document: document))
    }

    private var document: Binding<HanlinRichDocument> {
        Binding(get: { history.document }, set: { history.apply($0) })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HanlinRichDocumentEditor(document: document, actions: actions) { action in
                        try await perform(action, history.document)
                    }
                    if let failure { Text(failure).foregroundStyle(Surface.alert) }
                }
                .padding()
            }
            .accessibilityIdentifier("task-rich-editor-scroll")
            .background(Surface.paper)
            .navigationTitle(String(localized: "Rich content"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) {
                        if history.document == initial { dismiss() } else { confirmingDiscard = true }
                    }
                    .accessibilityIdentifier("task-rich-editor-cancel")
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { history.undo() } label: { Label(String(localized: "Undo"), systemImage: "arrow.uturn.backward") }
                        .disabled(!history.canUndo).accessibilityIdentifier("task-rich-editor-undo")
                    Button { history.redo() } label: { Label(String(localized: "Redo"), systemImage: "arrow.uturn.forward") }
                        .disabled(!history.canRedo).accessibilityIdentifier("task-rich-editor-redo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) {
                        do { try save(history.document); dismiss() } catch { failure = error.localizedDescription }
                    }
                    .accessibilityIdentifier("task-rich-editor-done")
                }
            }
            .editorBarNeverMinimizes()
            .interactiveDismissDisabled(history.document != initial)
            .alert(String(localized: "Discard changes?"), isPresented: $confirmingDiscard) {
                Button(String(localized: "Discard Changes"), role: .destructive) { dismiss() }
                Button(String(localized: "Keep Editing"), role: .cancel) {}
            } message: {
                Text(String(localized: "Your content edits will be lost."))
            }
        }
        .presentationDetents([.large])
        .presentationSizing(.page)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task-rich-editor")
    }
}
