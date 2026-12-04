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
    let controller: HanlinRichDocumentController
    var presentation: Presentation = .section
    @State private var failure: String?
    @State private var confirmingClear = false
    @State private var preparingEditor = false
    @State private var lastRendererDocument: RendererDocument?

    private struct RendererDocument {
        let value: HanlinRichDocument
        let encoded: String
    }

    private var document: HanlinRichDocument? {
        // Preserve the original SDK's transient emission provenance across our
        // String storage boundary. Actual external bytes still use the codec.
        if let cached = lastRendererDocument, let richContent,
           cached.encoded.utf8.elementsEqual(richContent.utf8) {
            return cached.value
        }
        return try? GSDRichContent.document(taskID: taskID, richContent: richContent, description: description)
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
                    HanlinRichDocumentView(document: document, controller: controller,
                                           onChange: acceptChange, perform: perform)
                }
                Button(action: openEditor) {
                    Label(richContent?.isEmpty != false ? String(localized: "Add rich content") : String(localized: "Edit rich content"),
                          systemImage: "doc.richtext")
                }
                .disabled(preparingEditor || controller.isCommitting)
                .accessibilityIdentifier("task-rich-content-edit")
            } else {
                if !description.isEmpty { Text(description).textSelection(.enabled) }
                Text(String(localized: "This content needs a newer version of GSD. Your original content is preserved."))
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("task-rich-content-unavailable")
            }
            if richContent?.isEmpty == false || (isExistingTask && richContent == nil) {
                Button(String(localized: "Use plain notes"), role: .destructive) { confirmingClear = true }
                    .disabled(preparingEditor || controller.isCommitting)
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
            Button(String(localized: "Use plain notes"), role: .destructive, action: usePlainNotes)
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Keep the notes shown on this device. When you save, they will replace any rich content for this task, including its cloud copy when you sync."))
        }
    }

    private func openEditor() {
        guard !preparingEditor, !controller.isCommitting else { return }
        preparingEditor = true
        _Concurrency.Task { @MainActor in
            defer { preparingEditor = false }
            do {
                // The nested editor must start from the latest acknowledged preview value.
                try await controller.commitPendingChanges()
                failure = nil
                isEditorPresented = true
            } catch { failure = error.localizedDescription }
        }
    }

    private func usePlainNotes() {
        _Concurrency.Task { @MainActor in
            do {
                try await controller.commitPendingChanges()
                let plain = try GSDRichContent.document(taskID: taskID, richContent: "", description: description)
                try controller.replaceDocument(plain)
                lastRendererDocument = nil
                richContent = ""
                failure = nil
            } catch { failure = error.localizedDescription }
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
        lastRendererDocument = RendererDocument(value: normalized, encoded: encoded)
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
    @State private var controller = HanlinRichDocumentController()
    @State private var isSaving = false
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

    private var hasUnsavedChanges: Bool {
        controller.hasPendingChanges || history.document != initial
    }

    private func saveAndDismiss() {
        guard !isSaving, !controller.isCommitting, !confirmingDiscard else { return }
        isSaving = true
        failure = nil
        _Concurrency.Task { @MainActor in
            do {
                try await controller.commitPendingChanges()
                // The acknowledgement updates history through the original Binding before this read.
                // Merely opening/closing must preserve legacy absence and unchanged raw content.
                if history.document != initial { try save(history.document) }
                dismiss()
            } catch {
                failure = error.localizedDescription
                isSaving = false
            }
        }
    }

    private func restoreHistory(_ proposed: GSDRichDocumentHistory) {
        guard !isSaving, !controller.isCommitting, !controller.hasPendingChanges else { return }
        do {
            // Explicit restoration is distinct from a delayed echo of an emitted document.
            try controller.replaceDocument(proposed.document)
            history = proposed
            failure = nil
        } catch { failure = error.localizedDescription }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HanlinRichDocumentEditor(document: document, controller: controller, actions: actions) { action in
                        let result = try await perform(action, history.document)
                        #if DEBUG && canImport(UIKit)
                        if GSDRichContent.isLocalStateCommit(action) {
                            RichInputObservation.armAfterSuccessfulLocalStateCommit()
                        }
                        #endif
                        return result
                    }
                    if let failure { Text(failure).foregroundStyle(Surface.alert) }
                }
                .padding()
            }
            .disabled(isSaving)
            .accessibilityIdentifier("task-rich-editor-scroll")
            .background(Surface.paper)
            .navigationTitle(String(localized: "Rich content"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) {
                        if hasUnsavedChanges { confirmingDiscard = true } else { dismiss() }
                    }
                    .disabled(isSaving || controller.isCommitting)
                    .accessibilityIdentifier("task-rich-editor-cancel")
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        var proposed = history; proposed.undo(); restoreHistory(proposed)
                    } label: { Label(String(localized: "Undo"), systemImage: "arrow.uturn.backward") }
                        .disabled(isSaving || controller.isCommitting || controller.hasPendingChanges || !history.canUndo)
                        .accessibilityIdentifier("task-rich-editor-undo")
                    Button {
                        var proposed = history; proposed.redo(); restoreHistory(proposed)
                    } label: { Label(String(localized: "Redo"), systemImage: "arrow.uturn.forward") }
                        .disabled(isSaving || controller.isCommitting || controller.hasPendingChanges || !history.canRedo)
                        .accessibilityIdentifier("task-rich-editor-redo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? String(localized: "Saving…") : String(localized: "Done"), action: saveAndDismiss)
                    .disabled(isSaving || controller.isCommitting || confirmingDiscard)
                    .accessibilityIdentifier("task-rich-editor-done")
                }
            }
            .editorBarNeverMinimizes()
            .interactiveDismissDisabled(isSaving || controller.isCommitting || hasUnsavedChanges)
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
        .richInputObservationHost()
    }
}
