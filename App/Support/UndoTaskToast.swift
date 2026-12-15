import SwiftUI
import GSDModel
import GSDStore

enum UndoTaskAction {
    case deleted(Task)
    case saved(Task)
    case committed(TaskMutationReceipt)

    var task: Task {
        switch self {
        case .deleted(let task), .saved(let task): task
        case .committed(let receipt): receipt.after
        }
    }
    var message: String {
        switch self {
        case .deleted(let task): String(localized: "Deleted “\(task.title)”")
        case .saved(let task): String(localized: "Moved “\(task.title)” to Saved")
        case .committed(let receipt):
            if receipt.changedFields.contains(.completion) {
                receipt.after.completed
                    ? String(localized: "Completed “\(receipt.after.title)”")
                    : String(localized: "Marked “\(receipt.after.title)” incomplete")
            } else if receipt.changedFields.contains(.plannedDate) {
                String(localized: "Updated the planned date for “\(receipt.after.title)”")
            } else if receipt.changedFields.contains(.dueDate) || receipt.changedFields.contains(.notificationEnabled) {
                String(localized: "Updated the due date for “\(receipt.after.title)”")
            } else if receipt.changedFields.contains(.dependencies) {
                String(localized: "Updated dependencies for “\(receipt.after.title)”")
            } else {
                String(localized: "Moved “\(receipt.after.title)” to \(receipt.after.quadrant.title)")
            }
        }
    }
}

/// One recovery window across surfaces. Deleted items restore from trash; a move to Saved
/// can be undone only while the saved transition is unchanged, including by another device.
@MainActor @Observable
final class UndoTaskController {
    private(set) var action: UndoTaskAction?
    var failure: TaskActionFailure?
    private var expiry: _Concurrency.Task<Void, Never>?
    private var offerID = UUID()
    private(set) var admissionID = UUID()
    private var compactAccessoryHold: (owner: UUID, visible: Bool)?

    var isCompactAccessoryVisible: Bool {
        compactAccessoryHold?.visible ?? (action != nil)
    }

    /// The presenting host holds only the layout. The real offer can still expire.
    func holdCompactAccessory(for owner: UUID) {
        guard compactAccessoryHold?.owner != owner else { return }
        compactAccessoryHold = (owner, isCompactAccessoryVisible)
    }

    func releaseCompactAccessory(for owner: UUID) {
        guard compactAccessoryHold?.owner == owner else { return }
        compactAccessoryHold = nil
    }

    /// Opens the window for `task` and schedules its close.
    func noteDeleted(_ task: Task, admitted: UUID? = nil) {
        note(.deleted(task), admitted: admitted)
    }

    func noteSaved(_ task: Task, admitted: UUID? = nil) {
        note(.saved(task), admitted: admitted)
    }

    /// The caller owns this window; only the original Store can issue this receipt.
    func noteCommitted(_ receipt: TaskMutationReceipt, admitted: UUID? = nil) {
        guard !receipt.changedFields.isEmpty else { return }
        note(.committed(receipt), admitted: admitted)
    }

    func discardOffers() {
        admissionID = UUID()
        expiry?.cancel()
        expiry = nil
        offerID = UUID()
        action = nil
        failure = nil
    }

    private func note(_ next: UndoTaskAction, admitted: UUID? = nil) {
        guard admitted == nil || admitted == admissionID else { return }
        let nextID = UUID()
        offerID = nextID
        failure = nil
        withAnimation { action = next }
        UIAccessibility.post(
            notification: .announcement,
            argument: String(localized: "\(next.message). Undo is available."))
        expiry?.cancel()
        expiry = _Concurrency.Task { [weak self] in
            // VoiceOver users navigate slower than sighted users tap: hold longer.
            let seconds: Double = UIAccessibility.isVoiceOverRunning ? 12 : 6
            try? await _Concurrency.Task.sleep(for: .seconds(seconds))
            guard !_Concurrency.Task.isCancelled, let self, self.offerID == nextID else { return }
            withAnimation { self.action = nil }
        }
    }

    func restore(into store: TaskStore) {
        guard let action else { return }
        let attemptedOfferID = offerID
        let attemptedAdmissionID = admissionID
        expiry?.cancel()
        expiry = nil
        withAnimation { self.action = nil }
        _Concurrency.Task { @MainActor in
            do {
                switch action {
                case .deleted(let task): try await store.restoreFromTrash(id: task.id)
                case .saved(let task): try await store.undoMoveToSaved(task)
                case .committed(let receipt):
                    let restored = try await store.undo(receipt)
                    guard admissionID == attemptedAdmissionID, offerID == attemptedOfferID else { return }
                    guard restored else {
                        let message = String(localized: "That action can no longer be undone because the task changed.")
                        failure = TaskActionFailure(message)
                        UIAccessibility.post(notification: .announcement, argument: message)
                        return
                    }
                }
            } catch {
                // A completed old attempt must not replace a new window/account's feedback.
                guard admissionID == attemptedAdmissionID, offerID == attemptedOfferID else { return }
                failure = TaskActionFailure(String(localized: "Couldn’t undo that action: \(error.localizedDescription)"))
            }
        }
    }
}

/// The ink capsule for the regular root (iPad, Mac), overlaid above the bottom edge.
struct UndoTaskToast: View {
    let undo: UndoTaskController
    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let action = undo.action {
            HStack(spacing: 14) {
                Text(action.message)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button(String(localized: "Undo")) { undo.restore(into: store) }
                    .accessibilityIdentifier("task.undo")
                    .fontWeight(.bold)
                    .foregroundStyle(Surface.paper)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Surface.paper)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Surface.ink, in: Capsule())
            .shadow(color: Surface.shadow.opacity(0.18), radius: 12, x: 0, y: 5)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// The compact counterpart: the tab bar's bottom accessory (iOS 26). The system draws the
/// glass, keeps the accessory clear of the bar, and folds it beside the bar when the bar
/// minimizes on scroll, which retires the old fixed 72-point clearance. Expanded: the title
/// and Undo; inline (beside the minimized bar): Undo alone.
struct UndoTaskAccessory: View {
    let undo: UndoTaskController
    @Environment(TaskStore.self) private var store
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if undo.isCompactAccessoryVisible {
            let action = undo.action
            HStack(spacing: 12) {
                if placement != .inline {
                    Text(action?.message ?? " ")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(Surface.ink)
                }
                Button(String(localized: "Undo")) { undo.restore(into: store) }
                    .accessibilityIdentifier("task.undo")
                    .fontWeight(.bold)
                    .foregroundStyle(Surface.tint)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            // Retain the row's height if the offer expires underneath the editor sheet.
            .opacity(action == nil ? 0 : 1)
            .disabled(action == nil)
            .allowsHitTesting(action != nil)
            .accessibilityHidden(action == nil)
        }
    }
}
