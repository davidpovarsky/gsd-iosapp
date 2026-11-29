import Foundation
import GSDModel
import GSDStore
import HanlinPresentationKit

/// A visible SDK control is an explicit user action. It can only affect the
/// canonical task whose current document and identity the host supplies.
@MainActor
public struct GSDTaskRichContentActions {
    private let store: TaskStore
    public init(store: TaskStore) { self.store = store }

    public func perform(_ action: PresentationAction, document: HanlinRichDocument,
                        taskID: String, openedAs: GSDModel.Task? = nil) async throws -> PresentationValue {
        try GSDRichContent.validate(action: action, document: document, taskID: taskID)
        if let openedAs, openedAs.id != taskID { throw GSDRichContentError.invalidAction }
        if GSDRichContent.isLocalStateCommit(action) {
            return .object(["accepted": .bool(true), "scope": .string("document")])
        }
        guard let actionID = action.richDocumentActionID,
              GSDRichContent.actions.contains(where: { $0.id == actionID }) else {
            throw GSDRichContentError.invalidAction
        }
        guard let original = try await store.fetchTask(id: taskID) else { throw GSDRichContentError.missingTask }
        guard actionID == "save_content" || !original.isSaved else { throw GSDRichContentError.savedTask }
        // Unchanged content in an old editor must not replace a newer cloud body
        // merely because the user completed, snoozed or started this task's timer.
        let baseline = openedAs ?? original
        let baselineDocument = try GSDRichContent.document(for: baseline)
        let normalizedBaseline = try baselineDocument.updatingSnapshot(baselineDocument.snapshot)
        let normalized = try document.updatingSnapshot(document.snapshot)
        let contentChanged = normalized != normalizedBaseline
        if contentChanged {
            if original.richContent != baseline.richContent {
                // Preserve an unsupported newer body until an explicit clear.
                _ = try GSDRichContent.document(for: original)
            }
            let edited = try GSDRichContent.applying(normalized, to: baseline)
            guard try await store.saveEdits(edited, openedAs: baseline) else { throw GSDRichContentError.missingTask }
        }
        guard let current = try await store.fetchTask(id: taskID) else { throw GSDRichContentError.missingTask }
        switch actionID {
        case "save_content": break
        case "complete": if !current.completed { try await store.toggleComplete(current) }
        case "reopen": if current.completed { try await store.toggleComplete(current) }
        case "mark_urgent":
            try await store.move(current, to: Quadrant(urgent: true, important: current.important))
        case "snooze_1h": try await store.snooze(current, by: .oneHour)
        case "start_timer": try await store.startTimer(current)
        case "stop_timer": try await store.stopTimer(current)
        default: throw GSDRichContentError.invalidAction
        }
        return .object(["taskID": .string(taskID), "action": .string(actionID), "saved": .bool(true),
                        "contentSaved": .bool(contentChanged)])
    }
}
