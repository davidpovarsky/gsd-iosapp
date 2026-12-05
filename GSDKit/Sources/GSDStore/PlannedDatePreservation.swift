import Foundation
import GRDB
import GSDModel

/// Retain represented planning only when an older caller did not read the field.
/// The caller supplies the existing transaction and its explicit source priority.
enum PlannedDatePreservation {
    enum Source: String {
        case live = "tasks"
        case archive = "archivedTasks"
        case trash = "deletedTasks"
    }

    private struct StoredPlanning: Decodable, FetchableRecord {
        var plannedDate: Date?
        var plannedDateKnown: Bool
    }

    static func resolve(_ incoming: GSDModel.Task, current: GSDModel.Task) -> GSDModel.Task {
        guard !incoming.hasReadPlannedDate, current.hasReadPlannedDate else { return incoming }
        var resolved = incoming
        resolved.plannedDate = current.plannedDate
        return resolved
    }

    static func resolve(
        _ incoming: GSDModel.Task, from sources: [Source], in db: Database
    ) throws -> GSDModel.Task {
        guard !incoming.hasReadPlannedDate else { return incoming }
        for source in sources {
            // Read only these two columns: malformed unrelated embedded JSON is
            // not decoded as a side effect of preserving a field.
            guard let stored = try StoredPlanning.fetchOne(
                db, sql: "SELECT plannedDate, plannedDateKnown FROM \(source.rawValue) WHERE id = ?",
                arguments: [incoming.id]
            ), stored.plannedDateKnown || stored.plannedDate != nil else { continue }
            var resolved = incoming
            // A known clear stops fallback just like a known date.
            resolved.plannedDate = stored.plannedDate
            return resolved
        }
        return incoming
    }
}
