import Foundation
import CryptoKit
import GSDModel
import HanlinPresentationKit
import HanlinRichUI

/// The original SDK owns document parsing, catalog, rendering and field state.
/// This adapter binds that document to GSD identity and its readable fallback.
public enum GSDRichContent {
    public static let appID = "gsd"
    public static var containerID: UUID { stableUUID("gsd.rich-content.tasks") }

    public static func identity(taskID: String) -> PresentationMessageIdentity {
        .init(appID: appID, conversationID: containerID,
              messageID: stableUUID("gsd.rich-content.task:" + taskID))
    }

    public static func make(taskID: String, source: String = "", plainText: String = "") throws -> HanlinRichDocument {
        let id = identity(taskID: taskID)
        return try OpenUICatalogs.richDocument(appID: appID, containerID: id.conversationID,
            documentID: id.messageID, source: source, plainText: plainText)
    }

    /// Rebinding a same-app copied task changes identity, never the stored original.
    /// The caller retains raw JSON and shows its legacy notes when decoding fails.
    public static func document(taskID: String, richContent: String?, description: String) throws -> HanlinRichDocument {
        guard let raw = richContent, !raw.isEmpty else {
            return try make(taskID: taskID, source: description, plainText: description)
        }
        let document = try HanlinRichDocument.decodeJSON(raw)
        let expected = identity(taskID: taskID)
        if document.identity != expected { return try document.reidentified(to: expected) }
        return document
    }

    public static func document(for task: GSDModel.Task) throws -> HanlinRichDocument {
        try document(taskID: task.id, richContent: task.richContent, description: task.description)
    }

    public static func applying(_ document: HanlinRichDocument, to task: GSDModel.Task) throws -> GSDModel.Task {
        let normalized = try document.updatingSnapshot(document.snapshot)
        try normalized.validate(expectedIdentity: identity(taskID: task.id))
        var edited = task
        edited.richContent = try normalized.encodedJSON()
        edited.description = fallback(normalized.plainText)
        return edited
    }

    public static func replacing(task: GSDModel.Task, source: String, plainText: String, resetState: Bool = false) throws -> GSDModel.Task {
        // Decode before resetting: unsupported data remains recoverable until explicit clear.
        let existing = try Self.document(for: task)
        var document = resetState ? try make(taskID: task.id) : existing
        document.source = source
        document.plainText = plainText
        return try applying(document, to: task)
    }

    /// Search readable content through the original SDK, never catalog/DSL bytes.
    public static func searchableText(for task: GSDModel.Task) -> String {
        guard task.richContent?.isEmpty == false,
              let document = try? Self.document(for: task) else { return task.description }
        return document.plainText
    }

    public static func fallback(_ text: String) -> String {
        var result = "", length = 0
        for character in text {
            let next = String(character)
            guard length + next.utf16.count <= FieldLimits.descriptionMax else { break }
            result.append(character); length += next.utf16.count
        }
        return result
    }

    public static var actions: [HanlinRichDocumentAction] {
        [
            .init(id: "save_content", title: String(localized: "Save content")),
            .init(id: "complete", title: String(localized: "Complete task")),
            .init(id: "reopen", title: String(localized: "Reopen task")),
            .init(id: "mark_urgent", title: String(localized: "Mark urgent")),
            .init(id: "snooze_1h", title: String(localized: "Snooze 1 hour")),
            .init(id: "start_timer", title: String(localized: "Start timer")),
            .init(id: "stop_timer", title: String(localized: "Stop timer"))
        ]
    }

    /// Exact original EditableTable event. Its field values arrive through the
    /// SDK state callback; acknowledging this never executes a canonical mutation.
    public static func isLocalStateCommit(_ action: PresentationAction) -> Bool {
        guard action.name == "action", action.parameters["kind"] == .string("action"),
              case .object(let event)? = action.parameters["event"],
              event["type"] == .string("continue_conversation"),
              case .object(let params)? = event["params"], params.isEmpty,
              event["humanFriendlyMessage"] == .string("Save Changes"),
              case .string(let formName)? = event["formName"], !formName.isEmpty else { return false }
        return true
    }

    public static func validate(action: PresentationAction, document: HanlinRichDocument, taskID: String) throws {
        let expected = identity(taskID: taskID)
        try document.validate(expectedIdentity: expected)
        guard action.identity == expected, document.parts.contains(where: { $0.id == action.partID }) else {
            throw GSDRichContentError.invalidAction
        }
    }

    public static func catalog() throws -> Catalog {
        let document = try make(taskID: "catalog")
        return Catalog(instructions: OpenUICatalogs.instructions(for: document.snapshot.profile),
            components: document.snapshot.profile.catalogs.flatMap(\.componentNames),
            renderTargets: document.snapshot.profile.renderTargets.map(\.rawValue).sorted(), actions: actions)
    }

    public struct Catalog: Encodable, Sendable {
        public let instructions: String
        public let components: [String]
        public let renderTargets: [String]
        public let actions: [HanlinRichDocumentAction]
        public let maximumSourceBytes = HanlinRichDocument.maximumSourceBytes
        public let maximumStateBytes = HanlinRichDocument.maximumStateBytes
        public let maximumDocumentBytes = HanlinRichDocument.maximumDocumentBytes
        public let maximumParts = HanlinRichDocument.maximumParts
    }

    private static func stableUUID(_ value: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(value.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

public enum GSDRichContentError: Error, Equatable, LocalizedError {
    case invalidAction, missingTask, savedTask, unsupportedURL, invalidArguments
    public var errorDescription: String? {
        switch self {
        case .invalidAction: String(localized: "This content action is not available for this task.")
        case .missingTask: String(localized: "Save this task before using its content actions.")
        case .savedTask: String(localized: "Return this item to the matrix before using this action.")
        case .unsupportedURL: String(localized: "This link cannot be opened from task content.")
        case .invalidArguments: String(localized: "Provide content and readable text, or clear the rich content.")
        }
    }
}
