import Foundation
import Testing
@testable import GSDModel

struct RichContentModelTests {
    private let time = Date(timeIntervalSince1970: 1_800_000_000)
    private func task(_ content: String? = nil) -> Task {
        Task(id: "rich-model", title: "Plan", description: "Readable notes", urgent: false,
             important: true, createdAt: time, updatedAt: time, richContent: content)
    }

    @Test func legacyDecodeKeepsNotesAndDoesNotInventADocument() throws {
        let original = task()
        let decoded = try JSONDecoder().decode(Task.self, from: JSONEncoder().encode(original))
        #expect(decoded == original)
        #expect(decoded.richContent == nil)
    }

    @Test func unrelatedEditPreservesNewerContentAndItsFallback() {
        let original = task("opened")
        var current = original
        current.richContent = "newer document"; current.description = "Newer fallback"
        var edited = original; edited.title = "Renamed"
        let merged = EditorMerge.merge(current: current, original: original, edited: edited)
        #expect(merged.richContent == "newer document")
        #expect(merged.description == "Newer fallback")
        #expect(merged.title == "Renamed")
    }

    @Test func changedRichContentAndFallbackMoveTogether() {
        let original = task("opened")
        var current = original; current.completed = true
        var edited = original
        edited.richContent = "edited document"; edited.description = "Edited fallback"
        let merged = EditorMerge.merge(current: current, original: original, edited: edited)
        #expect(merged.richContent == edited.richContent && merged.description == edited.description)
        #expect(merged.completed)
    }

    @Test func legacyPlainEditClearsOnlyItsSupersededRichRepresentation() {
        let original = task("old document")
        var edited = original; edited.description = "Plain replacement"
        let merged = EditorMerge.merge(current: original, original: original, edited: edited)
        #expect(merged.richContent == "")
        #expect(merged.description == "Plain replacement")
    }

    @Test func recurrenceRetainsContentForIndependentHostIdentity() throws {
        var original = task("opaque original SDK document")
        original.recurrence = .daily; original.dueDate = time
        let next = try #require(RecurrenceEngine.spawnNext(from: original, now: time,
            newID: "next-rich", calendar: Calendar(identifier: .gregorian)))
        #expect(next.id != original.id)
        #expect(next.richContent == original.richContent)
        #expect(next.description == original.description)
    }

    @Test func explicitNilClearBecomesKnownPlainButUnrelatedEditKeepsUnreadNil() {
        let original = task("opened document")
        var cleared = original; cleared.richContent = nil
        #expect(EditorMerge.merge(current: original, original: original, edited: cleared).richContent == "")
        let unread = task()
        var renamed = unread; renamed.title = "Renamed"
        #expect(EditorMerge.merge(current: unread, original: unread, edited: renamed).richContent == nil)
    }

    @Test func backupPreservesFutureAndMalformedDocumentsInEveryStore() throws {
        let future = task("{\"schemaVersion\":99,\"unknown\":\"keep\"}")
        var malformed = task("not currently decodable"); malformed.id = "malformed"
        let envelope = TaskExport(tasks: [future], exportedAt: time,
            archivedTasks: [.init(task: malformed, stampedAt: time)],
            deletedTasks: [.init(task: future, stampedAt: time, stampKey: .deletedAt)])
        let decoded = try TaskExport.decode(TaskExport.encode(envelope))
        #expect(decoded == envelope)
    }

    @Test func richContentParticipatesInDraftDiscardAndUndoComparison() {
        let baseline = EditorDraft(title: "Plan", description: "Readable", quadrant: .urgentImportant,
            tags: [], dueDate: nil, recurrence: .none, snoozedUntil: nil, notificationEnabled: false,
            notifyBefore: nil, estimateText: "", subtasks: [], dependencies: [], tagDraft: "", subtaskDraft: "")
        var edited = baseline; edited.richContent = "changed state"
        #expect(edited.isDirty(since: baseline))
        edited.richContent = baseline.richContent
        #expect(!edited.isDirty(since: baseline))
    }
}
