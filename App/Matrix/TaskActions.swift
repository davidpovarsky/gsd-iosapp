import SwiftUI
import GSDModel
import GSDStore

/// Bundles the row mutation handlers so the iPhone section and iPad cell share them.
@MainActor
struct TaskActions {
    let store: TaskStore
    private let undo: UndoTaskController?
    let onCompleted: () -> Void   // fire confetti when a task becomes complete
    let onError: (String) -> Void

    init(
        store: TaskStore,
        undo: UndoTaskController? = nil,
        onCompleted: @escaping () -> Void,
        onError: @escaping (String) -> Void = { _ in }
    ) {
        self.store = store
        self.undo = undo
        self.onCompleted = onCompleted
        self.onError = onError
    }

    /// `then` runs only after the write succeeds, so the weekly sweep moves to its next card on a
    /// success and stays put on an error.
    func toggle(_ task: Task, then: @escaping () -> Void = {}) {
        let admission = undo?.admissionID
        run(String(localized: "Couldn’t update that task")) {
            if let receipt = try await store.performUndoable(.completed(!task.completed), taskID: task.id) {
                undo?.noteCommitted(receipt, admitted: admission)
                if receipt.after.completed { onCompleted() }
            }
        } onSuccess: {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            then()
        }
    }

    func delete(_ task: Task, then: @escaping () -> Void = {}) {
        let admission = undo?.admissionID
        run(String(localized: "Couldn’t delete that task")) {
            try await store.delete(task)
        } onSuccess: {
            undo?.noteDeleted(task, admitted: admission)
            then()
        }
    }

    func move(_ task: Task, to quadrant: Quadrant, then: @escaping () -> Void = {}) {
        let admission = undo?.admissionID
        run(String(localized: "Couldn’t move that task")) {
            if let receipt = try await store.performUndoable(.quadrant(quadrant), taskID: task.id) {
                undo?.noteCommitted(receipt, admitted: admission)
            }
        } onSuccess: { then() }
    }

    /// Escalation uses the same transaction-current move and conditional inverse.
    func markUrgent(_ task: Task, target: Escalation.Target, then: @escaping () -> Void = {}) {
        let admission = undo?.admissionID
        run(String(localized: "Couldn’t mark that task urgent")) {
            if let receipt = try await store.performUndoable(.quadrant(target.quadrant), taskID: task.id) {
                undo?.noteCommitted(receipt, admitted: admission)
            }
        } onSuccess: { then() }
    }

    func moveToSaved(_ task: Task, then: @escaping () -> Void = {}) {
        let admission = undo?.admissionID
        run(String(localized: "Couldn’t move that task to Saved")) {
            let saved = try await store.moveToSaved(task)
            undo?.noteSaved(saved, admitted: admission)
        } onSuccess: { then() }
    }

    func duplicate(_ t: Task) {
        run(String(localized: "Couldn’t duplicate that task")) {
            _ = try await store.duplicate(t)
        }
    }

    func snooze(_ t: Task, by preset: SnoozePreset) {
        run(String(localized: "Couldn’t snooze that task")) {
            try await store.snooze(t, by: preset)
        }
    }

    func startTimer(_ t: Task) {
        run(String(localized: "Couldn’t start the timer")) {
            try await store.startTimer(t)
        }
    }

    func stopTimer(_ t: Task) {
        run(String(localized: "Couldn’t stop the timer")) {
            try await store.stopTimer(t)
        }
    }

    // MARK: Top three (D-13)
    // Each is an ordinary edit through `store.save`, which stamps `updatedAt` and queues the push.
    // Nothing here writes at midnight or on its own.

    func addToToday(_ t: Task) {
        run(TodayError.add, appendDetail: false) {
            let now = Date(), zone = TimeZone.current
            // The add is hidden once the day is full, so this is a race only.
            guard let rank = TopThree.nextRank(store.tasks, now: now, timeZone: zone) else {
                onError(TodayError.full)
                return
            }
            try await setFocus(id: t.id, date: TopThree.localDate(now, timeZone: zone), rank: rank)
        }
    }

    func removeFromToday(_ t: Task) {
        run(TodayError.remove, appendDetail: false) {
            try await setFocus(id: t.id, date: nil, rank: nil)
        }
    }

    /// Swaps ranks with the neighbor. Offered only while there is nothing to tidy.
    func moveInToday(_ t: Task, by delta: Int) {
        run(TodayError.reorder, appendDetail: false) {
            let picks = TopThree.todaysPicks(store.tasks, now: Date(), timeZone: .current)
            guard !picks.needsTidy, let index = picks.picks.firstIndex(of: t.id),
                  picks.picks.indices.contains(index + delta),
                  let mine = store.tasks.first(where: { $0.id == t.id }),
                  let other = store.tasks.first(where: { $0.id == picks.picks[index + delta] })
            else { return }
            try await setFocus(id: mine.id, date: mine.focusDate, rank: other.focusRank)
            try await setFocus(id: other.id, date: other.focusDate, rank: mine.focusRank)
        }
    }

    /// Accepting "Tidy up?" only. Rows already correct aren't written.
    func tidyToday() {
        run(TodayError.tidy, appendDetail: false) {
            for write in TopThree.tidy(store.tasks, now: Date(), timeZone: .current) {
                try await setFocus(id: write.id, date: write.focusDate, rank: write.focusRank)
            }
        }
    }

    private func setFocus(id: String, date: String?, rank: Int?) async throws {
        try await store.setFocus(id: id, date: date, rank: rank)
    }

    private func run(
        _ failureMessage: String,
        appendDetail: Bool = true,
        operation: @escaping () async throws -> Void,
        onSuccess: @escaping () -> Void = {}
    ) {
        _Concurrency.Task { @MainActor in
            do {
                try await operation()
                onSuccess()
            } catch {
                onError(appendDetail ? String(localized: "\(failureMessage): \(error.localizedDescription)") : failureMessage)
            }
        }
    }
}

/// The top three errors, in web's words. No top three error says "failed", so these get a title
/// without it too (`TaskActionFailure.title`) and carry no raw error text.
enum TodayError {
    static let full = String(localized: "Today is full")
    static let add = String(localized: "Couldn’t add to today. Try again.")
    static let remove = String(localized: "Couldn’t remove that from today. Try again.")
    static let reorder = String(localized: "Couldn’t reorder today. Try again.")
    static let tidy = String(localized: "Couldn’t tidy today. Try again.")
    static var all: Set<String> { [full, add, remove, reorder, tidy] }
}

struct TaskActionFailure: Identifiable, Equatable {
    let id = UUID()
    let message: String
    /// "Today" for a top three error, so the alert never reads "Action failed" over it.
    let title: String

    init(_ message: String) {
        self.message = message
        self.title = TodayError.all.contains(message) ? String(localized: "Today") : String(localized: "Action failed")
    }
}

extension View {
    @MainActor
    func taskActionFailureAlert(_ failure: Binding<TaskActionFailure?>) -> some View {
        alert(failure.wrappedValue?.title ?? String(localized: "Action failed"),
              isPresented: Binding(get: { failure.wrappedValue != nil },
                                   set: { if !$0 { failure.wrappedValue = nil } })) {
            Button(String(localized: "OK"), role: .cancel) {
                failure.wrappedValue = nil
            }
        } message: {
            Text(failure.wrappedValue?.message ?? "")
        }
    }
}
