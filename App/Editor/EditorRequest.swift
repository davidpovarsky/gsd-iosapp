import GSDModel
import GSDStore
import HanlinHostContracts

/// What the editor sheet was opened to do. `Identifiable` so it drives `.sheet(item:)`.
enum EditorRequest: Identifiable {
    case new(Quadrant, prefill: ParsedCapture?)
    case edit(Task)

    var id: String {
        switch self {
        case .new(let q, _): "new-\(q.rawValue)"
        case .edit(let t): t.id
        }
    }
}

/// The editor prepares its latest renderer-backed draft before entering the original Store.
/// The opening presentation predicate is retained for the whole asynchronous save.
@MainActor
struct TaskEditorSave {
    let store: TaskStore
    var isActive: @MainActor () -> Bool = { true }

    func save(openedAs original: GSDModel.Task?,
              prepare: @MainActor () async throws -> GSDModel.Task) async throws -> Bool {
        guard isActive() else { throw HanlinHostError.staleContext }
        let task = try await prepare()
        // Preparation can suspend while the opening account/root/host lease is revoked.
        // Admit the original Store dispatch only; a transaction already entered remains its responsibility.
        guard isActive() else { throw HanlinHostError.staleContext }
        if let original {
            return try await store.saveEdits(task, openedAs: EditorMerge.untouched(
                original, defaultReminder: store.notificationSettings.defaultReminder))
        }
        try await store.create(task)
        return true
    }
}
