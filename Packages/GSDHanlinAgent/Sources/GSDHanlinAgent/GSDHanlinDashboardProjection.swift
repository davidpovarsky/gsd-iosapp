import Foundation
import GSDModel

public extension GSDHanlinDashboard {
    /// The original get_dashboard projection, shared by tool results and the live chart.
    init(tasks: [GSDModel.Task], now: Date) {
        let open = tasks.filter { !$0.completed && !$0.isSaved }
        self.init(
            total: tasks.count, open: open.count,
            completed: tasks.filter(\.completed).count,
            overdue: open.filter { ($0.dueDate ?? .distantFuture) < now }.count,
            saved: tasks.filter(\.isSaved).count,
            estimatedOpenMinutes: open.reduce(0) { $0 + ($1.estimatedMinutes ?? 0) },
            byQuadrant: Dictionary(grouping: open, by: { $0.quadrant.rawValue }).mapValues(\.count))
    }

    /// Resolve a chart bucket against current rows when the user opens it.
    static func workspaceRequest(bucket: String, mode: String,
                                 tasks: [GSDModel.Task]) -> GSDTaskWorkspaceRequest? {
        let selected: [GSDModel.Task]
        if mode == "status" {
            switch bucket {
            case "Open": selected = tasks.filter { !$0.completed && !$0.isSaved }
            case "Completed": selected = tasks.filter(\.completed)
            case "Saved": selected = tasks.filter(\.isSaved)
            default: return nil
            }
        } else {
            guard let quadrant = Quadrant(rawValue: bucket) else { return nil }
            selected = tasks.filter { !$0.completed && !$0.isSaved && $0.quadrant == quadrant }
        }
        return .init(presentation: .table, taskIDs: selected.map(\.id))
    }
}
