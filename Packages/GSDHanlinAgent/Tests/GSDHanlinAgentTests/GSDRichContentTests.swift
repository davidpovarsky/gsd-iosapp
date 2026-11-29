import Foundation
import Testing
import GSDModel
import GSDStore
import HanlinPresentationKit
@testable import GSDHanlinAgent

@MainActor
struct GSDRichContentTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func task(_ id: String = "rich-wire") -> GSDModel.Task {
        GSDModel.Task(id: id, title: "Plan", description: "Legacy notes", urgent: false,
            important: true, createdAt: now, updatedAt: now, dueDate: now.addingTimeInterval(3600), notifyBefore: 15)
    }
    private func store() throws -> TaskStore {
        let db = try AppDatabase.inMemory(), time = now
        return TaskStore(repository: GRDBTaskRepository(db), smartViewRepository: GRDBSmartViewRepository(db),
            archiveRepository: GRDBArchiveRepository(db), trashRepository: GRDBTrashRepository(db),
            defaults: UserDefaults(suiteName: "rich-actions-\(UUID().uuidString)")!, clock: { time },
            syncQueue: GRDBSyncQueueRepository(db))
    }
    private func actionDocument(taskID: String, actionID: String = "complete") throws -> HanlinRichDocument {
        try HanlinRichDocumentAuthoring.appending(.action,
            input: .init(action: .init(id: actionID, title: "Task action")),
            to: GSDRichContent.make(taskID: taskID))
    }
    private func action(_ id: String, document: HanlinRichDocument,
                        identity: PresentationMessageIdentity? = nil) throws -> PresentationAction {
        let part = try #require(document.parts.last)
        return PresentationAction(identity: identity ?? document.identity, partID: part.id,
            name: "action", parameters: ["event": .object([
                "type": .string("continue_conversation"),
                "params": .object(["context": .object(["hanlinDocumentAction": .string(id)])])])])
    }

    @Test func identityMatchesThePortableSDKHostContract() {
        let identity = GSDRichContent.identity(taskID: "rich-wire")
        #expect(identity.appID == "gsd")
        #expect(identity.conversationID.uuidString == "5F4C6B45-6446-8A67-B150-1E134CCFBE0B")
        #expect(identity.messageID.uuidString == "3B330014-CFE4-8CC6-B78C-CBB5A21F6850")
    }

    @Test func legacyNotesBecomeAnOriginalSDKDocumentOnlyWhenSaved() throws {
        let original = task()
        let document = try GSDRichContent.document(for: original)
        #expect(document.source == original.description && document.plainText == original.description)
        #expect(original.richContent == nil)
        let saved = try GSDRichContent.applying(document, to: original)
        let reopened = try HanlinRichDocument.decodeJSON(#require(saved.richContent))
        #expect(reopened.source == document.source && reopened.plainText == document.plainText)
        #expect(reopened.snapshot == document.snapshot && reopened.plainTextBase == original.description)
    }

    @Test func duplicateRebindsAnIndependentStateWithoutChangingOriginalBytes() throws {
        var document = try GSDRichContent.make(taskID: "first", source: "Notes", plainText: "Notes")
        document.snapshot.values["field"] = .string("Original value")
        let original = try GSDRichContent.applying(document, to: task("first"))
        var copy = original; copy.id = "second"
        var rebound = try GSDRichContent.document(for: copy)
        #expect(rebound.identity == GSDRichContent.identity(taskID: copy.id))
        #expect(rebound.snapshot.values == document.snapshot.values)
        rebound.snapshot.values["field"] = .string("Copy value")
        copy = try GSDRichContent.applying(rebound, to: copy)
        #expect(try GSDRichContent.document(for: original).snapshot.values["field"] == .string("Original value"))
        #expect(copy.richContent != original.richContent)
    }

    @Test func unsupportedVersionIsPreservedThroughAnUnrelatedEdit() throws {
        var original = task(); original.richContent = "{\"schemaVersion\":99,\"keep\":true}"
        #expect(throws: HanlinRichDocument.ValidationError.unsupportedVersion(99)) {
            try GSDRichContent.document(for: original)
        }
        var edited = original; edited.title = "Renamed"
        #expect(EditorMerge.merge(current: original, original: original, edited: edited).richContent == original.richContent)
    }

    @Test func readableFallbackKeepsWholeEmojiWhileTheDocumentKeepsAllText() throws {
        let text = String(repeating: "🙂", count: 400)
        let saved = try GSDRichContent.replacing(task: task(), source: text, plainText: text)
        #expect(saved.description.utf16.count == 600)
        #expect(saved.description.count == 300)
        #expect(try GSDRichContent.document(for: saved).plainText == text)
    }

    @Test func canonicalCompletionPersistsContentAndDoesNotRepeatRecurrenceOnReplay() async throws {
        let store = try store()
        var original = task(); original.recurrence = .daily
        try await store.create(original)
        let document = try actionDocument(taskID: original.id)
        let event = try action("complete", document: document)
        let handler = GSDTaskRichContentActions(store: store)
        _ = try await handler.perform(event, document: document, taskID: original.id)
        _ = try await handler.perform(event, document: document, taskID: original.id)
        let saved = try #require(try await store.fetchTask(id: original.id))
        #expect(saved.completed && saved.richContent != nil)
        #expect(try await store.fetchAllTasks().count == 2)
    }

    @Test func foreignIdentityAndUnknownActionCannotWrite() async throws {
        let store = try store(), original = task()
        try await store.create(original)
        let document = try actionDocument(taskID: original.id)
        let wrong = try action("complete", document: document, identity: GSDRichContent.identity(taskID: "other"))
        let unknown = try action("delete_all", document: document)
        let handler = GSDTaskRichContentActions(store: store)
        await #expect(throws: GSDRichContentError.invalidAction) {
            try await handler.perform(wrong, document: document, taskID: original.id)
        }
        await #expect(throws: GSDRichContentError.invalidAction) {
            try await handler.perform(unknown, document: document, taskID: original.id)
        }
        let saved = try #require(try await store.fetchTask(id: original.id))
        #expect(!saved.completed && saved.richContent == nil)
    }

    @Test func savedTaskRejectsCompletionBeforeAnyContentWrite() async throws {
        let store = try store()
        var original = task(); original.savedAt = now
        try await store.create(original)
        let document = try actionDocument(taskID: original.id)
        let event = try action("complete", document: document)
        await #expect(throws: GSDRichContentError.savedTask) {
            try await GSDTaskRichContentActions(store: store).perform(event, document: document, taskID: original.id)
        }
        #expect(try await store.fetchTask(id: original.id)?.richContent == nil)
    }
    @Test func undoRedoRestoresSourceFallbackAndOriginalFieldStateTogether() throws {
        let original = try GSDRichContent.make(taskID: "history", source: "First", plainText: "First")
        var edited = original
        edited.source = "Second"; edited.plainText = "Second"
        edited.snapshot.values["answer"] = .string("Value")
        var history = GSDRichDocumentHistory(document: original)
        history.apply(edited)
        #expect(history.canUndo && !history.canRedo)
        history.undo()
        #expect(history.document == original && history.canRedo)
        history.redo()
        #expect(history.document == edited)
        history.undo()
        var alternative = original; alternative.plainText = "Alternative"
        history.apply(alternative)
        #expect(!history.canRedo)
    }

    @Test func appFilterSearchesReadableTextBeyondNotificationFallbackWithoutExposingDSL() throws {
        let plain = String(repeating: "a", count: 650) + " hidden sentence"
        let rich = try GSDRichContent.replacing(task: task(), source: "internal_component_id", plainText: plain)
        let matches = TaskFilter.apply(FilterCriteria(searchQuery: "hidden sentence"),
            to: [rich], now: now, calendar: .current, contentSearchText: GSDRichContent.searchableText)
        #expect(matches.map(\.id) == [rich.id])
        let internalMatches = TaskFilter.apply(FilterCriteria(searchQuery: "internal_component_id"),
            to: [rich], now: now, calendar: .current, contentSearchText: GSDRichContent.searchableText)
        #expect(internalMatches.isEmpty)
    }

    @Test func originalSnapshotProjectionDrivesTheNotificationFallback() throws {
        var document = try GSDRichContent.make(taskID: "projection", source: "Contact notes", plainText: "Contact notes")
        document.snapshot.values["contact"] = .string("Updated contact")
        let saved = try GSDRichContent.applying(document, to: task("projection"))
        #expect(saved.description.contains("Updated contact"))
        let reopened = try GSDRichContent.document(for: saved)
        #expect(reopened.plainText.contains("Updated contact"))
        #expect(reopened.snapshot.values["contact"] == .string("Updated contact"))
        #expect(reopened.source == "Contact notes")
        let replaced = try GSDRichContent.replacing(task: saved, source: "New heading", plainText: "New heading")
        #expect(replaced.description.contains("Updated contact"))
        let reset = try GSDRichContent.replacing(task: saved, source: "New heading", plainText: "New heading", resetState: true)
        #expect(reset.description == "New heading")
    }

    @Test func originalTableSaveAcknowledgesDraftStateWithoutMutatingCanonicalTasks() async throws {
        let store = try store()
        let document = try HanlinRichDocumentAuthoring.appending(.table,
            input: .init(title: "Item | Value", content: "Travel | 25"),
            to: GSDRichContent.make(taskID: "unsaved-table"))
        let part = try #require(document.parts.last)
        let action = PresentationAction(identity: document.identity, partID: part.id, name: "action",
            parameters: ["kind": .string("action"), "event": .object([
                "type": .string("continue_conversation"), "params": .object([:]),
                "humanFriendlyMessage": .string("Save Changes"), "formName": .string("table"),
                "formState": .object(["rows": .array([])])
            ])])
        #expect(GSDRichContent.isLocalStateCommit(action))
        let result = try await GSDTaskRichContentActions(store: store)
            .perform(action, document: document, taskID: "unsaved-table")
        #expect(result == .object(["accepted": .bool(true), "scope": .string("document")]))
        #expect(try await store.fetchAllTasks().isEmpty,
                "A renderer-local table save must not create a task or invoke canonical task actions")
    }

    @Test func anUntouchedOldEditorCannotOverwriteNewerSyncedContentWhenCompleting() async throws {
        let store = try store()
        let document = try actionDocument(taskID: "stale-body")
        let opened = try GSDRichContent.applying(document, to: task("stale-body"))
        try await store.create(opened)
        let current = try #require(try await store.fetchTask(id: opened.id))
        let newer = try GSDRichContent.replacing(task: current, source: "Newer synced content",
                                                 plainText: "Newer synced content")
        try await store.save(newer)
        let event = try action("complete", document: document)
        _ = try await GSDTaskRichContentActions(store: store)
            .perform(event, document: document, taskID: opened.id, openedAs: opened)
        let result = try #require(try await store.fetchTask(id: opened.id))
        #expect(result.completed)
        #expect(result.richContent == newer.richContent && result.description == newer.description)
    }

}
