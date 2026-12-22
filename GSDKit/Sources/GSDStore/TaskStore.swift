import Foundation
import Observation
import Synchronization
import os
import GSDModel

/// Snooze durations (product spec §6.7). `.custom` supports arbitrary intervals
/// (clamped to `FieldLimits.maxSnoozeInterval`).
public enum SnoozePreset: Equatable, Sendable {
    case fifteenMinutes, thirtyMinutes, oneHour, threeHours, tomorrow, nextWeek
    case custom(TimeInterval)

    public var interval: TimeInterval {
        switch self {
        case .fifteenMinutes: 15 * 60
        case .thirtyMinutes:  30 * 60
        case .oneHour:        60 * 60
        case .threeHours:     3 * 60 * 60
        case .tomorrow:       24 * 60 * 60
        case .nextWeek:       7 * 24 * 60 * 60
        case .custom(let seconds): seconds
        }
    }
}

/// Lifecycle of the task snapshot stream. A failed or stopped observer retains
/// its last snapshot and can be explicitly restarted without mutating tasks.
public enum TaskObservationState: Equatable, Sendable {
    case idle, observing, stopped, failed
}

public struct BulkActionFailure: Equatable, Sendable {
    public let taskID: String
    public let message: String

    public init(taskID: String, message: String) {
        self.taskID = taskID
        self.message = message
    }
}

public struct BulkActionResult: Equatable, Sendable {
    /// IDs the caller can remove from selection: mutated, already in the requested state,
    /// or no longer present in the active snapshot.
    public let completedIDs: Set<String>
    public let failures: [BulkActionFailure]

    public init(completedIDs: Set<String>, failures: [BulkActionFailure]) {
        self.completedIDs = completedIDs
        self.failures = failures
    }

    public var failedIDs: Set<String> { Set(failures.map(\.taskID)) }
    public var hasFailures: Bool { !failures.isEmpty }
}

public enum TaskStoreError: Error, LocalizedError, Equatable {
    /// A delete could not be recorded for sync (the one write that queues it and moves the row into
    /// Trash failed), so the local row was KEPT rather than deleted. Deleting it would let the next
    /// pull resurrect the task (a deleted row is gone, so the next sync's seed cannot re-enqueue the
    /// lost delete). Surfaced so the user can retry, instead of a silent delete-then-resurrect.
    case deleteNotRecorded
    /// An archive's server delete could not be queued. The whole archive transaction rolls back,
    /// preserving the live task, any previous recovery row, and the original queue.
    case archiveNotRecorded
    case completedTaskCannotBeSaved
    case stopTimerBeforeSaving
    case savedItemRequiresReturn
    case savedItemUnavailable

    public var errorDescription: String? {
        switch self {
        case .deleteNotRecorded:
            String(localized: "Couldn't delete the task right now. Please try again.")
        case .archiveNotRecorded:
            // Shown after "Couldn't run auto-archive:" in Settings and Archive, so it doesn't repeat it.
            // No mention of sync: signed out, nothing leaves the device (offline-first copy rule).
            String(localized: "A task couldn't be archived. Please try again.")
        case .completedTaskCannotBeSaved:
            String(localized: "Only incomplete tasks can be moved to Saved.")
        case .stopTimerBeforeSaving:
            String(localized: "Stop the timer before moving this task to Saved.")
        case .savedItemRequiresReturn:
            String(localized: "Return this item to the matrix before completing it or starting a timer.")
        case .savedItemUnavailable:
            String(localized: "This item has changed or is no longer in Saved. Reopen it to see the latest details.")
        }
    }
}

/// Carries a transaction-current successful no-op without changing the repository contract.
private enum SavedTransitionNoop: Error, Sendable {
    case alreadySaved(Task)
}

/// Ends only an auto-archive candidate that became ineligible before its write.
private enum AutoArchiveEligibilitySkip: Error, Sendable {
    case noLongerEligible
}

/// Stops a matching desired completion before any clock, identity or queue evaluation.
private enum CompletionMutationNoop: Error, Sendable {
    case alreadyDesiredState
}

/// One action keeps the original successor/checklist identities across transaction retries.
private final class CompletionMutationIDs: Sendable {
    private struct State: Sendable {
        var successor: String?
        var subtasks: [String] = []
    }
    private let state = Mutex(State())

    func successor(using makeID: @Sendable () -> String) -> String {
        state.withLock { state in
            if let id = state.successor { return id }
            let id = makeID()
            state.successor = id
            return id
        }
    }

    func subtask(at index: Int) -> String {
        state.withLock { state in
            while state.subtasks.count <= index {
                state.subtasks.append(IDGenerator.generate(size: IDGenerator.Size.task))
            }
            return state.subtasks[index]
        }
    }
}

/// The single mutation path and observable task snapshot for the UI. Bridges
/// `TaskRepository.observeAll()` into `tasks`, and stamps `updatedAt` (via an
/// injected clock) on every PRIMARY mutation — satisfying the §3.3 invariant at
/// the use-case layer (the repository only stamps its own cascade side-effects).
@MainActor
@Observable
public final class TaskStore {
    private static let log = Logger(subsystem: "com.itorah.gsd", category: "store")
    public private(set) var tasks: [Task] = []
    /// True once the task observer has delivered its first snapshot. Lets the UI tell
    /// "loaded, and empty" apart from "not loaded yet" — `tasks` starts empty either way.
    public private(set) var hasLoadedTasks = false
    public private(set) var taskObservationState: TaskObservationState = .idle
    public private(set) var customViews: [SmartView] = []
    public private(set) var archivedTasks: [Task] = []
    public var matrixTasks: [Task] { tasks.filter { !$0.isSaved } }
    public var savedTasks: [Task] {
        tasks.filter(\.isSaved).sorted { ($0.savedAt ?? .distantPast) > ($1.savedAt ?? .distantPast) }
    }

    private let repository: any TaskRepository
    private let smartViewRepository: any SmartViewRepository
    private let archiveRepository: any ArchiveRepository
    private let trashRepository: any TrashRepository
    private let defaults: UserDefaults
    private let feedbackDefaults: UserDefaults
    private let clock: @Sendable () -> Date
    private let newID: @Sendable () -> String
    private let calendar: Calendar
    private let reminders: any ReminderScheduling
    private let syncQueue: any SyncQueueRepository
    private let taskUndoScope = TaskUndoScope()
    // Stored var so @Observable tracks mutations; UserDefaults is the persistence backing.
    private var pinnedIDs: [String] = []
    /// Fired after every enqueue so the App can schedule a debounced push (5d). Not observed.
    @ObservationIgnored public var onMutation: (() -> Void)?
    /// Fired after every observed task-set change (local + remote + background sync), with the
    /// new value already committed to `tasks`. Drives the widget snapshot (6a). Not observed.
    @ObservationIgnored public var onTasksChanged: (() -> Void)?
    // ObservationIgnored because lifecycle task handles are not UI state.
    @ObservationIgnored private var observerTask: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var smartViewObserverTask: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var archiveObserverTask: _Concurrency.Task<Void, Never>?
    // Only queued mutation critical sections share this FIFO. Reads and system callbacks stay outside.
    @ObservationIgnored private var queuedMutationActive = false
    @ObservationIgnored private var queuedMutationWaiters: [CheckedContinuation<Void, Never>] = []

    /// Trash, Undo from Trash, and Import Replace skip `syncQueue` and write their queue rows through
    /// `trashRepository` and `repository`, in the same write as the move, so all three must share one
    /// database, as `App/GSDApp.swift` does.
    public init(
        repository: any TaskRepository,
        smartViewRepository: any SmartViewRepository,
        archiveRepository: any ArchiveRepository,
        trashRepository: any TrashRepository,
        defaults: UserDefaults = AppGroupDefaults.shared,
        feedbackDefaults: UserDefaults = .standard,
        clock: @escaping @Sendable () -> Date = { Date() },
        newID: @escaping @Sendable () -> String = { IDGenerator.generate(size: IDGenerator.Size.smartView) },
        calendar: Calendar = .current,
        reminders: any ReminderScheduling = NoopReminderScheduler(),
        syncQueue: any SyncQueueRepository = NoopSyncQueueRepository()
    ) {
        self.repository = repository
        self.smartViewRepository = smartViewRepository
        self.archiveRepository = archiveRepository
        self.trashRepository = trashRepository
        self.defaults = defaults
        self.feedbackDefaults = feedbackDefaults
        self.clock = clock
        self.newID = newID
        self.calendar = calendar
        self.reminders = reminders
        self.syncQueue = syncQueue
        self.pinnedIDs = defaults.stringArray(forKey: AppGroupDefaults.Key.pinnedSmartViewIds) ?? []
    }

    /// Whether this device holds any task. `tasks` is empty until the first snapshot, so before
    /// that this reads the database. A launch-time caller can't take "not loaded yet" for "none".
    public func hasStoredTasks() async throws -> Bool {
        if hasLoadedTasks { return !tasks.isEmpty }
        return try await !repository.fetchAll().isEmpty
    }

    /// Begin observing all repositories. Idempotent; call once from the app root.
    public func start() {
        startTaskObserver()
        startSmartViewObserver()
        startArchiveObserver()
    }

    /// Retry only the task snapshot stream. Active observation, including its
    /// original bounded error backoff, makes this call a no-op.
    public func retryTaskObservation() {
        startTaskObserver()
    }

    /// Observation streams retry on error (bounded): a transient I/O failure must not freeze
    /// the UI for the session (design 2026-06-10 Fix D). The failure counter resets on any
    /// successful emission; on final give-up the last good snapshot stays visible. Each
    /// repository is captured strongly (an immutable seam); `self` stays weak so
    /// deinit-cancellation still works.
    private static let observerMaxConsecutiveFailures = 5

    private func startTaskObserver() {
        guard observerTask == nil else { return }
        let repository = self.repository
        observerTask = _Concurrency.Task { [weak self] in
            var failures = 0
            var terminalState = TaskObservationState.stopped
            defer { self?.finishTaskObservation(terminalState) }
            while !_Concurrency.Task.isCancelled && failures < Self.observerMaxConsecutiveFailures {
                do {
                    for try await snapshot in repository.observeAll() {
                        failures = 0
                        self?.tasks = snapshot
                        self?.hasLoadedTasks = true
                        self?.onTasksChanged?()
                    }
                    return   // stream ended cleanly (cancellation/termination) — stop
                } catch {
                    failures += 1
                    try? await _Concurrency.Task.sleep(for: .seconds(1))
                }
            }
            if !_Concurrency.Task.isCancelled && failures >= Self.observerMaxConsecutiveFailures {
                terminalState = .failed
            }
        }
        // A synchronous Observation callback may retry here. Install the active
        // handle first, so that callback cannot start a second subscription.
        taskObservationState = .observing
    }

    private func finishTaskObservation(_ terminalState: TaskObservationState) {
        observerTask = nil
        taskObservationState = terminalState
        // Observation notifies before a property is written. A terminal-state
        // callback can already have installed a replacement; retain its handle
        // and restore its state after the older terminal publication unwinds.
        if observerTask != nil { taskObservationState = .observing }
    }
    private func startSmartViewObserver() {
        guard smartViewObserverTask == nil else { return }
        let repository = self.smartViewRepository
        smartViewObserverTask = _Concurrency.Task { [weak self] in
            var failures = 0
            while !_Concurrency.Task.isCancelled && failures < Self.observerMaxConsecutiveFailures {
                do {
                    for try await snapshot in repository.observeAll() { failures = 0; self?.customViews = snapshot }
                    return
                } catch {
                    failures += 1
                    try? await _Concurrency.Task.sleep(for: .seconds(1))
                }
            }
        }
    }
    private func startArchiveObserver() {
        guard archiveObserverTask == nil else { return }
        let repository = self.archiveRepository
        archiveObserverTask = _Concurrency.Task { [weak self] in
            var failures = 0
            while !_Concurrency.Task.isCancelled && failures < Self.observerMaxConsecutiveFailures {
                do {
                    for try await snapshot in repository.observeAll() { failures = 0; self?.archivedTasks = snapshot }
                    return
                } catch {
                    failures += 1
                    try? await _Concurrency.Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    deinit {
        observerTask?.cancel()
        smartViewObserverTask?.cancel()
        archiveObserverTask?.cancel()
    }

    // MARK: Reads

    /// Direct repository read, independent of the observation snapshot. Deep-link
    /// routing on a cold launch (and intents launched in the background, where no
    /// scene has started observation) must not depend on `tasks` being populated.
    public func fetchTask(id: String) async throws -> Task? {
        try await repository.fetch(id: id)
    }

    /// Direct repository read of all tasks (see `fetchTask(id:)` for why).
    public func fetchAllTasks() async throws -> [Task] {
        try await repository.fetchAll()
    }

    @discardableResult
    public func moveToSaved(_ task: Task) async throws -> Task {
        let mutationClock = clock
        do {
            let result = try await mutateCurrentTask(
                id: task.id, includingTaskGraph: false, stampUpdatedAt: false
            ) { current, _ in
                switch SavedPlacement.refusal(for: current) {
                case .completed: throw TaskStoreError.completedTaskCannotBeSaved
                case .timerRunning: throw TaskStoreError.stopTimerBeforeSaving
                case nil: break
                }
                if current.isSaved { throw SavedTransitionNoop.alreadySaved(current) }
                var updated = current
                let now = mutationClock()
                updated.savedAt = now
                updated.updatedAt = now
                return updated
            }
            guard let saved = result else { throw TaskStoreError.savedItemUnavailable }
            await reminders.cancel(taskID: saved.id)
            return saved
        } catch SavedTransitionNoop.alreadySaved(let current) {
            return current
        }
    }

    public func updateSavedNotes(id: String, notes: String) async throws {
        guard notes.utf16.count <= FieldLimits.descriptionMax else { throw ValidationError.descriptionTooLong }
        guard var current = try await repository.fetch(id: id), current.isSaved else {
            throw TaskStoreError.savedItemUnavailable
        }
        if current.description != notes { current.richContent = "" }
        current.description = notes
        current.updatedAt = clock()
        try TaskValidator.validate(current)
        try await upsertEnqueued(current, op: .update)
        await reminders.cancel(taskID: id)
    }

    public func returnToMatrix(id: String, quadrant: Quadrant, dueDate: Date?) async throws {
        let result = try await mutateCurrentTask(id: id, includingTaskGraph: false) { current, _ in
            guard current.isSaved else { throw TaskStoreError.savedItemUnavailable }
            var updated = current
            updated.savedAt = nil
            updated.urgent = quadrant.isUrgent
            updated.important = quadrant.isImportant
            updated.dueDate = dueDate
            updated.notificationSent = false
            updated.lastNotificationAt = nil
            updated.snoozedUntil = nil
            return updated
        }
        guard let returned = result else { throw TaskStoreError.savedItemUnavailable }
        await refreshReminder(returned)
    }

    public func undoMoveToSaved(_ saved: Task) async throws {
        let result = try await mutateCurrentTask(id: saved.id, includingTaskGraph: false) { current, _ in
            guard current.isSaved, current == saved else { throw TaskStoreError.savedItemUnavailable }
            var updated = current
            updated.savedAt = nil
            return updated
        }
        guard let restored = result else { throw TaskStoreError.savedItemUnavailable }
        await refreshReminder(restored)
    }

    // MARK: Mutations (all stamp updatedAt via the injected clock)

    public func add(_ parsed: ParsedCapture, override: Quadrant? = nil, dueDate: Date? = nil) async throws {
        let now = clock()
        let task = Task(
            id: newID(), title: parsed.title,
            description: parsed.descriptionAdditions.joined(separator: "\n"),
            urgent: override?.isUrgent ?? parsed.urgent,
            important: override?.isImportant ?? parsed.important,
            createdAt: now, updatedAt: now, dueDate: dueDate, tags: parsed.tags,
            notifyBefore: notificationSettings.defaultReminder
        )
        try TaskValidator.validate(task)
        try await upsertEnqueued(task, op: .create)   // capture-bar quick-add is a creation path → must enqueue (else reconcile deletes it)
        if dueDate != nil { await refreshReminder(task) }   // dated captures (Siri due date) get a reminder like create()
    }

    /// Tags are canonically lowercase and deduped (matching `CaptureParser` and the web app).
    /// Enforced here on the single mutation path so editor edits of legacy/mixed-case tags and
    /// bulk adds all converge. Sync-pulled rows go through `repository.upsert` directly and are
    /// intentionally left as the remote sent them, to avoid last-write-wins churn.
    nonisolated static func canonicalTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.compactMap { tag in
            let lower = tag.lowercased()
            return seen.insert(lower).inserted ? lower : nil
        }
    }

    /// A Share-originated creation can bind its original server generation before the task is written.
    public func create(_ task: Task, serverDatasetGeneration: String? = nil) async throws {
        var t = task
        t.tags = Self.canonicalTags(task.tags)
        t.notifyBefore = t.notifyBefore ?? notificationSettings.defaultReminder   // D-10: a new task stores a number
        let now = clock()
        t.createdAt = now
        t.updatedAt = now
        try TaskValidator.validate(t)
        try await upsertEnqueued(t, op: .create, serverDatasetGeneration: serverDatasetGeneration)
        await refreshReminder(t)
    }

    /// Land a task the server ALREADY holds — the Share Extension pushed it directly and the app
    /// is catching up (`ShareInbox` → `ingestPushed`). Same validation and tag canonicalization as
    /// `create`, but the timestamps are kept as given (they are the server copy's, so LWW sees one
    /// write, not two) and NO sync item is enqueued: a queued create would only re-PATCH the record.
    /// `onMutation` stays quiet for the same reason; the observer still fires `onTasksChanged`.
    public func ingestSynced(_ task: Task) async throws {
        var t = task
        t.tags = Self.canonicalTags(task.tags)
        t.notifyBefore = t.notifyBefore ?? notificationSettings.defaultReminder
        try TaskValidator.validate(t)
        try await repository.upsert(t)
        await refreshReminder(t)
    }

    public func duplicate(_ task: Task) async throws -> Task {
        let now = clock()
        var copy = task
        copy.id = newID()
        // Clamp: the localized prefix can push a near-limit title past titleRange.
        let prefixed = String(localized: "Copy of \(task.title)")
        copy.title = String(prefixed.prefix(FieldLimits.titleRange.upperBound))
        copy.completed = false
        copy.completedAt = nil
        copy.createdAt = now
        copy.updatedAt = now
        copy.notificationSent = false
        copy.lastNotificationAt = nil
        copy.timeSpent = nil
        copy.timeEntries = []
        copy.focusDate = nil                       // a copy is a new task, so it isn't one of today's picks
        copy.focusRank = nil
        copy.subtasks = task.subtasks.map {
            Subtask(id: newID(size: IDGenerator.Size.task), title: $0.title, completed: $0.completed)
        }
        try await create(copy)
        return copy
    }

    /// An omitted generation inherits every pending/failed binding for this task.
    public func save(_ task: Task, serverDatasetGeneration: String? = nil) async throws {
        var t = task
        if let current = try await repository.fetch(id: task.id) { t.savedAt = current.savedAt }
        guard !(t.isSaved && t.completed) else { throw TaskStoreError.savedItemRequiresReturn }
        t.tags = Self.canonicalTags(task.tags)
        t.notifyBefore = t.notifyBefore ?? notificationSettings.defaultReminder   // D-10: any write settles a legacy null
        t.updatedAt = clock()
        try TaskValidator.validate(t)
        try await upsertEnqueued(t, op: .update, serverDatasetGeneration: serverDatasetGeneration)
        await refreshReminder(t)
    }

    /// Writes (or clears) a top three pick on the transaction-current row, preserving edits
    /// by another writer. A missing row stays missing. The row and its sync intent commit
    /// together under the original bound/unbound queue policy before effects are delivered.
    public func setFocus(id: String, date: String?, rank: Int?) async throws {
        let result: (task: Task, enqueued: Bool)?
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let mutationClock = clock
            let defaultReminder = notificationSettings.defaultReminder
            result = try await repository.mutateTaskAndEnqueue(
                id: id, includingTaskGraph: false, queue: syncQueue,
                transform: { current, _ in
                    guard !(current.isSaved && current.completed) else {
                        throw TaskStoreError.savedItemRequiresReturn
                    }
                    var updated = current
                    updated.focusDate = date
                    updated.focusRank = rank
                    updated.tags = Self.canonicalTags(updated.tags)
                    updated.notifyBefore = updated.notifyBefore ?? defaultReminder
                    updated.updatedAt = mutationClock()
                    try TaskValidator.validate(updated)
                    return updated
                },
                makeQueueItem: { updated, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: id, in: queued)
                    return Self.makeQueueItem(
                        id, .update, payload: updated, at: mutationClock(),
                        serverDatasetGeneration: generation)
                }
            )
        }
        guard let result else { return }
        if result.enqueued { onMutation?() }
        await refreshReminder(result.task)
    }

    /// The editor's Save for an existing task (parity C10). Merges the fields the user changed onto
    /// the row as it is now, not the snapshot the editor opened with, so a completion, snooze, or
    /// pulled edit that landed while the sheet was open survives. `original` is the opened task as
    /// the editor would save it untouched (`EditorMerge.untouched`). Returns false and writes
    /// nothing when the task is no longer live (deleted, trashed, or archived meanwhile).
    @discardableResult
    public func saveEdits(_ edited: Task, openedAs original: Task) async throws -> Bool {
        let id = original.id
        let result: (task: Task, enqueued: Bool)?
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let mutationClock = clock
            // Capture settings when this queued command begins. Each retry rereads
            // the current task and its queued generation inside the transaction.
            let defaultReminder = notificationSettings.defaultReminder
            result = try await repository.mutateTaskAndEnqueue(
                id: id, includingTaskGraph: false, queue: syncQueue,
                transform: { current, _ in
                    var merged = EditorMerge.merge(current: current, original: original, edited: edited)
                    guard !(merged.isSaved && merged.completed) else {
                        throw TaskStoreError.savedItemRequiresReturn
                    }
                    merged.tags = Self.canonicalTags(merged.tags)
                    merged.notifyBefore = merged.notifyBefore ?? defaultReminder
                    merged.updatedAt = mutationClock()
                    try TaskValidator.validate(merged)
                    return merged
                },
                makeQueueItem: { updated, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: id, in: queued)
                    // Preserve save's independent queue-clock reading after validation/binding.
                    return Self.makeQueueItem(
                        id, .update, payload: updated, at: mutationClock(),
                        serverDatasetGeneration: generation)
                }
            )
        }
        guard let result else { return false }
        if result.enqueued { onMutation?() }
        await refreshReminder(result.task)
        return true
    }

    public func toggleComplete(_ task: Task) async throws {
        try await mutateCompletion(id: task.id, desired: nil)
    }

    /// Set the transaction-current completion state. An already matching state
    /// is a successful no-op, with no timestamp, queue entry, successor or effects.
    public func setCompleted(id: String, completed: Bool) async throws {
        try await mutateCompletion(id: id, desired: completed)
    }

    private func mutateCompletion(id: String, desired: Bool?) async throws {
        let mutationClock = clock
        let makeID = newID
        let recurrenceCalendar = calendar
        let ids = CompletionMutationIDs()
        let result: (task: Task, enqueued: Bool, successor: Task?, successorEnqueued: Bool)?
        await beginQueuedMutation()
        do {
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            result = try await repository.mutateTaskAndInsertSuccessor(
                id: id, queue: syncQueue,
                transform: { current in
                    if let desired, current.completed == desired {
                        throw CompletionMutationNoop.alreadyDesiredState
                    }
                    // Preserve the original task clock read, including a Saved refusal.
                    let now = mutationClock()
                    guard !current.isSaved else { throw TaskStoreError.savedItemRequiresReturn }
                    var updated = current
                    updated.completed.toggle()
                    updated.completedAt = updated.completed ? now : nil
                    updated.updatedAt = now

                    var successor: Task?
                    if updated.completed {
                        // The original factory is evaluated even for nonrecurring completion.
                        let successorID = ids.successor(using: makeID)
                        var subtaskIndex = 0
                        successor = RecurrenceEngine.spawnNext(
                            from: updated, now: now, newID: successorID, calendar: recurrenceCalendar,
                            subtaskID: {
                                defer { subtaskIndex += 1 }
                                return ids.subtask(at: subtaskIndex)
                            })
                    }
                    return (task: updated, successor: successor)
                },
                makeQueueItem: { updated, operation, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(
                        for: updated.id, in: queued)
                    // Keep the original separate queue clock for each admitted row.
                    return Self.makeQueueItem(
                        updated.id, operation, payload: updated, at: mutationClock(),
                        serverDatasetGeneration: generation)
                })
        } catch CompletionMutationNoop.alreadyDesiredState {
            return
        }
        guard let result else { return }

        // Both rows/outboxes are committed before any callback or asynchronous reminder.
        // Do not suppress these effects if cancellation arrives after the commit.
        if result.enqueued { onMutation?() }
        if result.task.completed { await reminders.cancel(taskID: result.task.id) }
        else { await refreshReminder(result.task) }
        if let successor = result.successor {
            if result.successorEnqueued { onMutation?() }
            await refreshReminder(successor)
        }
    }

    /// Commit a visual intent through the original task engine. The receipt contains
    /// transaction-current, storage-normalized snapshots, never the renderer's old copy.
    /// No-op/missing targets return nil. Task/outbox failures roll back the entire action.
    public func performUndoable(
        _ action: UndoableTaskAction, taskID: String
    ) async throws -> TaskMutationReceipt? {
        let mutationClock = clock
        let makeID = newID
        let recurrenceCalendar = calendar
        let ids = CompletionMutationIDs()
        let scope = taskUndoScope
        let result: TaskMutationCommit?
        // Capture the issuing account before queue admission can suspend. A waiting
        // action must not adopt a replacement account's epoch when it resumes.
        let scopeID = scope.current
        await beginQueuedMutation()
        do {
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            guard scope.matches(scopeID) else { return nil }
            result = try await repository.mutateTaskWithReceipt(
                id: taskID, includingTaskGraph: action.requiresTaskGraph, queue: syncQueue,
                transform: { current, snapshot in
                    guard scope.matches(scopeID) else { return nil }
                    // A visual action admitted against an active snapshot cannot
                    // edit a row moved to Saved while it awaited this transaction.
                    guard !current.isSaved else { throw TaskStoreError.savedItemRequiresReturn }
                    var updated = current
                    switch action {
                    case .urgent(let urgent):
                        guard current.urgent != urgent else { return nil }
                        updated.urgent = urgent
                    case .quadrant(let quadrant):
                        guard current.quadrant != quadrant else { return nil }
                        updated.urgent = quadrant.isUrgent
                        updated.important = quadrant.isImportant
                    case .dueDate(let date):
                        guard current.dueDate != date ||
                                (date == nil && current.notificationEnabled) else { return nil }
                        updated.dueDate = date
                        if date == nil { updated.notificationEnabled = false }
                    case .plannedDate(let date):
                        guard current.plannedDate != date else { return nil }
                        updated.plannedDate = date
                    case .addDependency(let dependency):
                        try DependencyGraph(tasks: snapshot).validateAdd(dependency: dependency, to: current.id)
                        guard !current.dependencies.contains(dependency) else { return nil }
                        guard current.dependencies.count < FieldLimits.maxDependencies else {
                            throw ValidationError.tooManyDependencies
                        }
                        updated.dependencies.append(dependency)
                    case .removeDependency(let dependency):
                        guard current.dependencies.contains(dependency) else { return nil }
                        updated.dependencies.removeAll { $0 == dependency }
                    case .completed(let completed):
                        guard current.completed != completed else { return nil }
                        updated.completed = completed
                    }
                    let now = mutationClock()
                    updated.updatedAt = now
                    if case .completed = action {
                        updated.completedAt = updated.completed ? now : nil
                    }
                    try TaskValidator.validate(updated)
                    var successor: Task?
                    if case .completed(true) = action {
                        // The existing recurrence engine and retry-stable ID factory are
                        // shared with desired completion; no visualization recurrence model.
                        let successorID = ids.successor(using: makeID)
                        var subtaskIndex = 0
                        successor = RecurrenceEngine.spawnNext(
                            from: updated, now: now, newID: successorID, calendar: recurrenceCalendar,
                            subtaskID: {
                                defer { subtaskIndex += 1 }
                                return ids.subtask(at: subtaskIndex)
                            })
                        if let successor { try TaskValidator.validate(successor) }
                    }
                    return TaskMutationPlan(task: updated, successor: successor)
                },
                isMeaningfulChange: { before, after in
                    scope.matches(scopeID) && !TaskMutationField.changes(from: before, to: after).isEmpty
                },
                makeQueueItem: { updated, operation, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: updated.id, in: queued)
                    return Self.makeQueueItem(
                        updated.id, operation, payload: operation == .delete ? nil : updated,
                        at: mutationClock(), serverDatasetGeneration: generation)
                })
        }
        guard let result else { return nil }
        let receipt = TaskMutationReceipt(commit: result, scopeID: scopeID)
        await finishReceiptMutation(result, fields: receipt.changedFields)
        // The committed action's effects still run if cancellation/scope change arrived
        // after commit. An old-account or reset offer is never handed back to the UI.
        guard scope.matches(scopeID) else { return nil }
        return receipt
    }

    /// Invert only the receipt's changed fields while preserving current unrelated edits.
    /// Missing/moved/stale tasks, changed recurrence successors, newly referenced successors,
    /// and invalid dependency inverses return false with no writes. Persistence errors throw.
    @discardableResult
    public func undo(_ receipt: TaskMutationReceipt) async throws -> Bool {
        let scope = taskUndoScope
        let mutationClock = clock
        let result: TaskMutationCommit?
        await beginQueuedMutation()
        do {
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            guard scope.matches(receipt.scopeID), receipt.consumption.isUnused else { return false }
            let needsGraph = receipt.changedFields.contains(.dependencies) || receipt.successor != nil
            result = try await repository.mutateTaskWithReceipt(
                id: receipt.after.id, includingTaskGraph: needsGraph, queue: syncQueue,
                transform: { current, snapshot in
                    guard scope.matches(receipt.scopeID), receipt.consumption.isUnused,
                          TaskMutationIdentity.sameID(current.id, receipt.after.id),
                          current.createdAt == receipt.after.createdAt,
                          current.savedAt == receipt.after.savedAt,
                          receipt.changedFields.allSatisfy({ $0.matches(current, receipt.after) }) else {
                        return nil
                    }
                    var updated = current
                    for field in receipt.changedFields { field.restore(from: receipt.before, into: &updated) }
                    if receipt.changedFields.contains(.dependencies) {
                        let graph = DependencyGraph(tasks: snapshot)
                        do {
                            for prerequisite in updated.dependencies {
                                try graph.validateAdd(dependency: prerequisite, to: current.id)
                            }
                        } catch is DependencyError {
                            return nil
                        }
                    }
                    var removedSuccessor: Task?
                    if let expected = receipt.successor {
                        guard let successor = snapshot.first(where: {
                            TaskMutationIdentity.sameID($0.id, expected.id)
                        }), try TaskMutationIdentity.sameTask(successor, expected) else {
                            return nil
                        }
                        let hasReference = snapshot.contains { task in
                            !TaskMutationIdentity.sameID(task.id, expected.id) &&
                            (task.dependencies.contains(expected.id) || task.parentTaskId == expected.id)
                        }
                        guard !hasReference else { return nil }
                        removedSuccessor = successor
                    }
                    do { try TaskValidator.validate(updated) }
                    catch is ValidationError { return nil }
                    updated.updatedAt = mutationClock()
                    return TaskMutationPlan(task: updated, removingSuccessor: removedSuccessor)
                },
                isMeaningfulChange: { before, after in
                    scope.matches(receipt.scopeID) &&
                        !TaskMutationField.changes(from: before, to: after).isEmpty
                },
                makeQueueItem: { updated, operation, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: updated.id, in: queued)
                    return Self.makeQueueItem(
                        updated.id, operation, payload: operation == .delete ? nil : updated,
                        at: mutationClock(), serverDatasetGeneration: generation)
                })
            if result != nil { receipt.consumption.markConsumed() }
        }
        guard let result else { return false }
        await finishReceiptMutation(result, fields: receipt.changedFields)
        return true
    }

    /// Call when the existing account/action admission changes. Import Replace and
    /// Erase All also invalidate automatically. UI ownership remains per window.
    public func invalidateUndoReceipts() {
        taskUndoScope.invalidate()
    }

    private func finishReceiptMutation(_ result: TaskMutationCommit, fields: Set<TaskMutationField>) async {
        // The original callbacks/reminder seam runs only after every affected row and
        // queue entry commits. It must not be skipped by postcommit cancellation.
        onMutation?()
        if fields.contains(.completion), result.after.completed {
            await reminders.cancel(taskID: result.after.id)
        } else if fields.contains(.completion) || fields.contains(.dueDate) ||
                    fields.contains(.notificationEnabled) {
            await refreshReminder(result.after)
        }
        if let successor = result.successor {
            onMutation?()
            await refreshReminder(successor)
        }
        if let removed = result.removedSuccessor {
            onMutation?()
            await reminders.cancel(taskID: removed.id)
        }
    }

    public func move(_ task: Task, to quadrant: Quadrant) async throws {
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false) { current, _ in
            var updated = current
            updated.urgent = quadrant.isUrgent
            updated.important = quadrant.isImportant
            return updated
        }
    }

    /// Soft delete: the row moves to the trash, recoverable for `TrashRetention.days`.
    ///
    /// The WIRE behaviour is deliberately unchanged — this still enqueues a `.delete` and
    /// still refuses to touch the row if that enqueue fails. Trash is device-local recovery
    /// layered over the same server delete the web client performs, so the two clients
    /// remain byte-identical on the wire while both now offer a way back.
    public func delete(_ task: Task) async throws {
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let generation = try await resolvedGeneration(for: task.id)
            // The inherited binding travels with the same atomic Trash/delete transaction
            // before it removes the task's queued creates and updates.
            let trashedAt = clock()
            let item = Self.makeQueueItem(
                task.id, .delete, payload: nil, at: trashedAt, serverDatasetGeneration: generation)
            do {
                try await trashRepository.trash(task, at: trashedAt, queueing: item)
            } catch {
                Self.log.error("Trash write failed, task kept live: \(String(describing: type(of: error)), privacy: .public) \(String(describing: error))")
                throw TaskStoreError.deleteNotRecorded
            }
        }
        onMutation?()
        await reminders.cancel(taskID: task.id)   // after the write commits, so a failed Trash leaves it armed
    }

    // MARK: Trash (soft delete, 30-day retention — see TrashRetention)

    /// Trashed tasks, newest first. Read on demand rather than observed: the trash is a
    /// settings-screen surface, not something the matrix renders.
    /// Read actual repositories so an unready UI observer cannot bypass account isolation.
    public func hasCloudAccountData() async throws -> Bool {
        if !(try await repository.fetchAll()).isEmpty { return true }
        if !(try await archiveRepository.fetchAll()).isEmpty { return true }
        if !(try await trashRepository.fetchAll()).isEmpty { return true }
        return !(try await smartViewRepository.fetchAll()).isEmpty
    }

    public func trashedTasks() async throws -> [ArchivedTask] {
        try await trashRepository.fetchAllStamped()
    }

    /// Archived tasks WITH their `archivedAt` stamp. `archivedTasks` (the observed snapshot)
    /// drops it; callers that need the age — backup, and any "archived N days ago" copy —
    /// use this instead.
    public func archivedTasksStamped() async throws -> [ArchivedTask] {
        try await archiveRepository.fetchAllStamped()
    }

    /// Move a task back out of the trash. Queues `.create`, as the web does, because the Trash's delete
    /// may already have removed the server copy. The same write removes the task's
    /// queued delete: a delete still waiting out a backoff would land after the create and take the
    /// task off every device. If the write fails, the task stays in Trash with its delete queued.
    public func restoreFromTrash(id: String) async throws {
        let restored: Task?
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let generation = try await resolvedGeneration(for: id)
            let queuedAt = clock()
            restored = try await trashRepository.restore(id: id, queueing: { task in
                Self.makeQueueItem(
                    task.id, .create, payload: task, at: queuedAt, serverDatasetGeneration: generation)
            })
        }
        guard let task = restored else { return }
        onMutation?()
        await refreshReminder(task)
    }

    /// Permanently drop one trashed row. No enqueue: the server deleted it at trash time.
    public func deleteForever(id: String) async throws {
        try await trashRepository.deleteForever(id: id)
    }

    @discardableResult
    public func emptyTrash() async throws -> Int {
        try await trashRepository.empty()
    }

    /// Purge trashed rows past the retention window. Runs alongside the auto-archive sweep
    /// (launch + background refresh) rather than on an in-app timer.
    @discardableResult
    public func runTrashRetentionSweep() async throws -> Int {
        try await trashRepository.purge(before: TrashRetention.cutoff(now: clock(), calendar: calendar))
    }

    /// Set `snoozedUntil = now + preset`, clamped to the 1-year max (product spec §6.7).
    public func snooze(_ task: Task, by preset: SnoozePreset) async throws {
        let mutationClock = clock
        let interval = min(preset.interval, FieldLimits.maxSnoozeInterval)
        let updated = try await mutateCurrentTask(
            id: task.id, includingTaskGraph: false, stampUpdatedAt: false
        ) { current, _ in
            var updated = current
            let now = mutationClock()
            updated.snoozedUntil = now.addingTimeInterval(interval)
            updated.updatedAt = now
            return updated
        }
        guard let updated else { return }
        await refreshReminder(updated)   // live impl schedules at snoozedUntil
    }

    /// Start a time-tracking entry; rejects a second concurrent timer (product spec §6.9).
    public func startTimer(_ task: Task) async throws {
        let entryID = newID(size: IDGenerator.Size.timeEntry)
        let mutationClock = clock
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false, stampUpdatedAt: false) { current, _ in
            guard !current.isSaved else { throw TaskStoreError.savedItemRequiresReturn }
            var updated = current
            let now = mutationClock()
            updated.timeEntries = try TimeTracking.start(current.timeEntries, now: now, newID: entryID)
            guard updated.timeEntries.count <= FieldLimits.maxTimeEntries else {
                throw ValidationError.tooManyTimeEntries
            }
            updated.updatedAt = now
            return updated
        }
    }

    /// Stop the running entry and recalculate `timeSpent` (product spec §6.9).
    public func stopTimer(_ task: Task, notes: String? = nil) async throws {
        let mutationClock = clock
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false, stampUpdatedAt: false) { current, _ in
            var updated = current
            let now = mutationClock()
            updated.timeEntries = try TimeTracking.stop(current.timeEntries, now: now, notes: notes)
            updated.timeSpent = TimeTracking.timeSpentMinutes(updated.timeEntries)
            updated.updatedAt = now
            return updated
        }
    }

    private func newID(size: Int) -> String {
        size == IDGenerator.Size.task ? newID() : IDGenerator.generate(size: size)
    }

    // MARK: Subtasks (product spec §6.6)

    public func addSubtask(to task: Task, title: String) async throws {
        // Allocate once per action: a contention retry must append the same child.
        let child = Subtask(id: newID(), title: title, completed: false)
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false) { current, _ in
            guard current.subtasks.count < FieldLimits.maxSubtasks else { throw ValidationError.tooManySubtasks }
            guard FieldLimits.subtaskTitleRange.contains(child.title.count) else {
                throw ValidationError.subtaskTitleLength
            }
            var updated = current
            updated.subtasks.append(child)
            return updated
        }
    }

    public func toggleSubtask(in task: Task, subtaskID: String) async throws {
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false) { current, _ in
            guard let index = current.subtasks.firstIndex(where: { $0.id == subtaskID }) else { return nil }
            var updated = current
            updated.subtasks[index].completed.toggle()
            return updated
        }
    }

    public func deleteSubtask(in task: Task, subtaskID: String) async throws {
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false) { current, _ in
            guard current.subtasks.contains(where: { $0.id == subtaskID }) else { return nil }
            var updated = current
            updated.subtasks.removeAll { $0.id == subtaskID }
            return updated
        }
    }

    public func moveSubtask(in task: Task, fromOffsets: IndexSet, toOffset: Int) async throws {
        var t = task
        // `Array.move(fromOffsets:toOffset:)` is SwiftUI-only; implement it with
        // Foundation primitives so GSDStore stays SwiftUI-free.
        // Remove in reverse-index order to preserve stable indices during removal.
        let moved = fromOffsets.sorted(by: >).map { idx -> Subtask in
            let item = t.subtasks[idx]; t.subtasks.remove(at: idx); return item
        }.reversed()
        // Adjust destination: only source offsets strictly below toOffset have been
        // removed, shifting remaining elements left by exactly that count.
        let shift = fromOffsets.filter { $0 < toOffset }.count
        t.subtasks.insert(contentsOf: moved, at: toOffset - shift)
        try await persist(t)
    }

    // MARK: Dependencies (product spec §6.8)

    /// Validate and add an edge in the same transaction as its task row and outbox write.
    /// The original graph rejects self-reference, missing prerequisites and cycles.
    /// A removed target or already applied edge is a no-op.
    public func addDependency(_ dependencyID: String, to task: Task) async throws {
        try await mutateCurrentTask(id: task.id, includingTaskGraph: true) { current, snapshot in
            try DependencyGraph(tasks: snapshot).validateAdd(dependency: dependencyID, to: current.id)
            guard !current.dependencies.contains(dependencyID) else { return nil }
            guard current.dependencies.count < FieldLimits.maxDependencies else {
                throw ValidationError.tooManyDependencies
            }
            var updated = current
            updated.dependencies.append(dependencyID)
            return updated
        }
    }

    /// Remove only this edge from the transaction-current row. A removed edge or task is a no-op.
    public func removeDependency(_ dependencyID: String, from task: Task) async throws {
        try await mutateCurrentTask(id: task.id, includingTaskGraph: false) { current, _ in
            guard current.dependencies.contains(dependencyID) else { return nil }
            var updated = current
            updated.dependencies.removeAll { $0 == dependencyID }
            return updated
        }
    }

    @discardableResult
    private func mutateCurrentTask(
        id: String, includingTaskGraph: Bool, stampUpdatedAt: Bool = true,
        transform: @Sendable (Task, [Task]) throws -> Task?
    ) async throws -> Task? {
        // Coordinate with this store's queued writes/imports; the repository transaction
        // also protects independent stores/connections using the same SQLite database.
        await beginQueuedMutation()
        defer { finishQueuedMutation() }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        let mutationClock = clock
        let result = try await repository.mutateTaskAndEnqueue(
            id: id, includingTaskGraph: includingTaskGraph, queue: syncQueue,
            transform: { current, snapshot in
                guard var updated = try transform(current, snapshot) else { return nil }
                // Timer transforms share one clock reading with their interval boundary.
                if stampUpdatedAt { updated.updatedAt = mutationClock() }
                return updated
            },
            makeQueueItem: { updated, queued in
                let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: id, in: queued)
                return Self.makeQueueItem(
                    id, .update, payload: updated, at: updated.updatedAt,
                    serverDatasetGeneration: generation)
            }
        )
        if result?.enqueued == true { onMutation?() }
        return result?.task
    }

    /// Shared write path: stamp `updatedAt` and upsert. (Subtask/dependency edits do
    /// not re-validate field limits here — the editor's Save path does, via `save`.)
    private func persist(_ task: Task) async throws {
        var t = task
        if let current = try await repository.fetch(id: task.id) { t.savedAt = current.savedAt }
        t.updatedAt = clock()
        try await upsertEnqueued(t, op: .update)
    }

    private func refreshReminder(_ task: Task) async {
        if task.isSaved { await reminders.cancel(taskID: task.id) }
        else { await reminders.schedule(task) }
    }

    /// Only queued mutations are serialized. A waiter checks cancellation after admission,
    /// then releases in defer; cancellation never opens a second writer's critical section.
    private func beginQueuedMutation() async {
        if !queuedMutationActive {
            queuedMutationActive = true
            return
        }
        await withCheckedContinuation { queuedMutationWaiters.append($0) }
    }

    private func finishQueuedMutation() {
        if queuedMutationWaiters.isEmpty {
            queuedMutationActive = false
        } else {
            queuedMutationWaiters.removeFirst().resume()
        }
    }

    private func resolvedGeneration(for taskID: String, proposed: String? = nil) async throws -> String? {
        try SyncQueueItem.resolvedServerDatasetGeneration(
            for: taskID, in: try await syncQueue.all(), proposed: proposed)
    }

    /// Unbound mutations keep the existing best-effort queue contract. A bound mutation
    /// requires durable enqueue: falling through would let a later seed choose a new generation.
    @discardableResult
    private func enqueue(
        _ taskId: String, _ op: SyncQueueItem.Operation, payload: Task?, at stamp: Date? = nil,
        clearingWrites: Bool = false, serverDatasetGeneration: String? = nil
    ) async throws -> String? {
        let item = Self.makeQueueItem(
            taskId, op, payload: payload, at: stamp ?? clock(),
            serverDatasetGeneration: serverDatasetGeneration)
        do {
            if clearingWrites { try await syncQueue.enqueueClearingWrites(item) } else { try await syncQueue.enqueue(item) }
        } catch {
            if serverDatasetGeneration != nil { throw error }
            return nil
        }
        onMutation?()
        return item.id
    }

    /// The one place a queue item is built: a fresh id and the clock reading in milliseconds.
    /// Nonisolated because Undo builds its item inside the trash repository's write.
    nonisolated private static func makeQueueItem(
        _ taskId: String, _ op: SyncQueueItem.Operation, payload: Task?, at stamp: Date,
        serverDatasetGeneration: String? = nil
    ) -> SyncQueueItem {
        SyncQueueItem(
            id: IDGenerator.generate(size: IDGenerator.Size.task), taskId: taskId, operation: op,
            timestamp: Int(stamp.timeIntervalSince1970 * 1000), payload: payload,
            serverDatasetGeneration: serverDatasetGeneration)
    }

    /// Resolve authority and persist the queue item BEFORE the task row. The FIFO also covers
    /// Import Replace, which may remove earlier queued writes in its atomic repository operation.
    /// A failed companion write removes only this operation's new queue row.
    private func upsertEnqueued(
        _ task: Task, op: SyncQueueItem.Operation, serverDatasetGeneration: String? = nil,
        beforeUpsert: (@MainActor () async throws -> Void)? = nil
    ) async throws {
        await beginQueuedMutation()
        defer { finishQueuedMutation() }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        let generation = try await resolvedGeneration(for: task.id, proposed: serverDatasetGeneration)
        try _Concurrency.Task<Never, Never>.checkCancellation()
        let queueItemID = try await enqueue(
            task.id, op, payload: task, serverDatasetGeneration: generation)
        do {
            try _Concurrency.Task<Never, Never>.checkCancellation()
            try await beforeUpsert?()
            try await repository.upsert(task)
        } catch {
            if let queueItemID { try? await syncQueue.remove(id: queueItemID) }
            throw error
        }
    }

    // MARK: Reads

    public func tasks(in quadrant: Quadrant, showCompleted: Bool) -> [Task] {
        tasks
            .filter { !$0.isSaved && $0.quadrant == quadrant && (showCompleted || !$0.completed) }
            .sorted { a, b in a.completed == b.completed ? a.updatedAt > b.updatedAt : !a.completed }
    }

    /// Tasks matching a `FilterCriteria` (product spec §5.9), resolved with the store's
    /// injected clock/calendar. Pure/derived — delegates to `TaskFilter`; never mutates.
    public func tasks(matching criteria: FilterCriteria, contentSearchText: (Task) -> String = { $0.description }) -> [Task] {
        TaskFilter.apply(criteria, to: tasks, now: clock(), calendar: calendar, contentSearchText: contentSearchText)
    }

    /// The dashboard summary over the live task snapshot, resolved with the store's
    /// injected clock/calendar. Pure/derived — delegates to `AnalyticsEngine`; never mutates.
    public func analytics(trendDays: Int) -> AnalyticsSummary {
        AnalyticsEngine.compute(tasks: tasks, now: clock(), calendar: calendar, trendDays: trendDays)
    }

    // MARK: Smart views (custom CRUD + pinning)

    /// Pinned ids first (in pin order), then the 9 built-ins, then custom views — with
    /// pinned ids de-duplicated out of their home section (product spec §6.13).
    public var allViews: [SmartView] {
        let everything = BuiltInSmartViews.all + customViews
        let byID = Dictionary(everything.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let pinned = pinnedSmartViewIds.compactMap { byID[$0] }
        let pinnedSet = Set(pinned.map(\.id))
        let rest = everything.filter { !pinnedSet.contains($0.id) }
        return pinned + rest
    }

    public var pinnedViews: [SmartView] {
        let byID = Dictionary((BuiltInSmartViews.all + customViews).map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        return pinnedSmartViewIds.compactMap { byID[$0] }
    }

    public func createView(name: String, icon: String, criteria: FilterCriteria) async throws {
        let now = clock()
        let view = SmartView(id: newID(), name: name, icon: icon, criteria: criteria, isBuiltIn: false)
        try await smartViewRepository.upsert(view, createdAt: now, updatedAt: now)
    }

    /// Update a custom view's name/icon/criteria, stamping `updatedAt` via the clock.
    /// `createdAt` is re-stamped to `now` on edit (the `SmartView` domain model doesn't
    /// carry it, and UI ordering uses `updatedAt`) — see the note below.
    public func updateView(_ view: SmartView) async throws {
        let now = clock()
        try await smartViewRepository.upsert(view, createdAt: now, updatedAt: now)
    }

    public func deleteView(id: String) async throws {
        try await smartViewRepository.delete(id: id)
        unpin(id)   // a deleted view can't stay pinned
    }

    // MARK: Pinning (App-Group UserDefaults; ordered, capped at SmartViewPinning.maxPins)

    // pinnedIDs is the reactive source of truth (@Observable tracks it); defaults is
    // the persistence backing. Both are kept in sync on every mutation.
    public var pinnedSmartViewIds: [String] { pinnedIDs }

    public func pin(_ id: String) {
        let newList = SmartViewPinning.pin(id, in: pinnedIDs)
        pinnedIDs = newList
        defaults.set(newList, forKey: AppGroupDefaults.Key.pinnedSmartViewIds)
    }
    public func unpin(_ id: String) {
        let newList = SmartViewPinning.unpin(id, in: pinnedIDs)
        pinnedIDs = newList
        defaults.set(newList, forKey: AppGroupDefaults.Key.pinnedSmartViewIds)
    }
    public func reorderPins(fromOffsets: IndexSet, toOffset: Int) {
        let newList = SmartViewPinning.reorder(pinnedIDs, fromOffsets: fromOffsets, toOffset: toOffset)
        pinnedIDs = newList
        defaults.set(newList, forKey: AppGroupDefaults.Key.pinnedSmartViewIds)
    }

    // MARK: Archive

    /// Move the transaction-current task into the archive and record its server delete
    /// in the same write (B-43/B-47). The device-local archive and full delete payload
    /// preserve that task together; a failed write leaves live/recovery/queue rows intact.
    /// Missing live rows are no-ops. Explicit backup imports use archive(_:at:) separately.
    public func archive(_ task: Task) async throws {
        try await archive(task, isEligible: { _ in true })
    }

    private func archive(
        _ task: Task, isEligible: @escaping @Sendable (Task) -> Bool
    ) async throws {
        let archived: Task?
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let mutationClock = clock
            do {
                archived = try await archiveRepository.archiveLiveTaskAndEnqueue(
                    id: task.id, queue: syncQueue,
                    makeArchive: { current, queued in
                        guard isEligible(current) else {
                            throw AutoArchiveEligibilitySkip.noLongerEligible
                        }
                        let generation = try SyncQueueItem.resolvedServerDatasetGeneration(
                            for: current.id, in: queued)
                        let stamp = mutationClock()
                        return (archivedAt: stamp, item: Self.makeQueueItem(
                            current.id, .delete, payload: current, at: stamp,
                            serverDatasetGeneration: generation))
                    })
            } catch AtomicArchiveMutationError.queueNotRecorded {
                throw TaskStoreError.archiveNotRecorded
            }
        } catch AutoArchiveEligibilitySkip.noLongerEligible {
            return
        }
        guard let archived else { return }
        onMutation?()
        await reminders.cancel(taskID: archived.id)
    }

    /// Restore the current archived row and its update in one transaction. The caller
    /// supplies only the identity; a missing archive is a no-op. Only updatedAt changes,
    /// with the original separate domain/queue clocks and unbound best-effort policy.
    /// The archive membership itself never syncs.
    public func restore(_ task: Task) async throws {
        let restored: (task: Task, enqueued: Bool)?
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let mutationClock = clock
            restored = try await archiveRepository.restoreArchivedTaskAndEnqueue(
                id: task.id, queue: syncQueue,
                transform: { current in
                    var updated = current
                    updated.updatedAt = mutationClock()
                    return updated
                },
                makeQueueItem: { current, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(
                        for: current.id, in: queued)
                    return Self.makeQueueItem(
                        current.id, .update, payload: current, at: mutationClock(),
                        serverDatasetGeneration: generation)
                })
        }
        guard let restored else { return }
        if restored.enqueued { onMutation?() }
    }

    public func deletePermanently(_ task: Task) async throws {
        try await archiveRepository.deletePermanently(id: task.id)
    }

    /// Archive every completed task older than the configured threshold — but only when
    /// auto-archive is enabled. Pure selection via `AutoArchive`; gating lives here. Each task goes
    /// through `archive`, so it also leaves the server.
    public func runAutoArchiveSweep() async throws {
        let settings = archiveSettings
        guard settings.autoEnabled else { return }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        let allTasks = try await repository.fetchAll()
        try _Concurrency.Task<Never, Never>.checkCancellation()
        let selectionTime = clock()
        let selectionCalendar = calendar
        let toArchive = AutoArchive.tasksToArchive(allTasks, afterDays: settings.afterDays,
                                                   now: selectionTime, calendar: selectionCalendar)
        for task in toArchive {
            // Finish one domain archive consistently; cancellation prevents starting the next.
            try _Concurrency.Task<Never, Never>.checkCancellation()
            try await archive(task, isEligible: { current in
                !AutoArchive.tasksToArchive(
                    [current], afterDays: settings.afterDays,
                    now: selectionTime, calendar: selectionCalendar).isEmpty
            })
        }
    }

    // MARK: Archive settings (App-Group UserDefaults; design-spec scope call)

    public var archiveSettings: ArchiveSettings {
        get {
            ArchiveSettings(
                autoEnabled: defaults.bool(forKey: AppGroupDefaults.Key.archiveAutoEnabled),
                afterDays: defaults.object(forKey: AppGroupDefaults.Key.archiveAfterDays) as? Int ?? 30
            )
        }
        set {
            defaults.set(newValue.autoEnabled, forKey: AppGroupDefaults.Key.archiveAutoEnabled)
            defaults.set(newValue.afterDays, forKey: AppGroupDefaults.Key.archiveAfterDays)
        }
    }

    // MARK: Notification settings (App-Group UserDefaults; mirrors archiveSettings, product spec §5.4)

    /// Read `NotificationSettings` from a `UserDefaults` suite without a store instance — used
    /// by the App's live scheduler (which captures the App-Group suite directly to avoid a
    /// store-construction cycle). The instance getter delegates here so the shape can't drift.
    /// `nonisolated` so it can be called from the scheduler's non-MainActor `@Sendable` closure.
    nonisolated public static func readNotificationSettings(from defaults: UserDefaults) -> NotificationSettings {
        NotificationSettings(
            enabled: defaults.object(forKey: AppGroupDefaults.Key.notificationsEnabled) as? Bool ?? true,
            defaultReminder: defaults.object(forKey: AppGroupDefaults.Key.notificationDefaultReminder) as? Int ?? 15,
            soundEnabled: defaults.object(forKey: AppGroupDefaults.Key.notificationSoundEnabled) as? Bool ?? true,
            quietHoursStart: defaults.string(forKey: AppGroupDefaults.Key.notificationQuietHoursStart),
            quietHoursEnd: defaults.string(forKey: AppGroupDefaults.Key.notificationQuietHoursEnd),
            permissionAsked: defaults.bool(forKey: AppGroupDefaults.Key.notificationPermissionAsked)
        )
    }

    public var notificationSettings: NotificationSettings {
        get { TaskStore.readNotificationSettings(from: defaults) }
        set {
            defaults.set(newValue.enabled, forKey: AppGroupDefaults.Key.notificationsEnabled)
            defaults.set(newValue.defaultReminder, forKey: AppGroupDefaults.Key.notificationDefaultReminder)
            defaults.set(newValue.soundEnabled, forKey: AppGroupDefaults.Key.notificationSoundEnabled)
            setOrRemove(newValue.quietHoursStart, forKey: AppGroupDefaults.Key.notificationQuietHoursStart)
            setOrRemove(newValue.quietHoursEnd, forKey: AppGroupDefaults.Key.notificationQuietHoursEnd)
            defaults.set(newValue.permissionAsked, forKey: AppGroupDefaults.Key.notificationPermissionAsked)
        }
    }

    private func setOrRemove(_ value: String?, forKey key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    /// Pending-notification budget for a resync, under iOS's 64-request limit.
    static let maxScheduledReminders = 60

    /// Recompute the app-icon badge over the live snapshot and forward it (product spec §9.4).
    /// Uses the pure `ReminderMath.badgeCount` (the only scheduling math the store touches —
    /// it returns an `Int`, so `GSDStore` stays free of `UserNotifications`).
    public func refreshBadge() async {
        // Launch calls this before the observer's first snapshot, when `tasks` is still empty and
        // would clear the badge (B-62). Read the rows until the snapshot arrives, as
        // `resyncReminders` does; a failed read leaves the badge as it is.
        let live: [Task]
        if hasLoadedTasks {
            live = tasks
        } else {
            guard let rows = try? await repository.fetchAll() else { return }
            live = rows
        }
        let count = ReminderMath.badgeCount(tasks: live, now: clock(), calendar: calendar)
        await reminders.setBadge(count)
    }

    /// Rebuild reminder + badge state from the store (design 2026-06-10 Fix A).
    /// Repository-direct writes — sync pull, SSE, deletion-reconcile — never pass through the
    /// §9.1 mutation hooks, so remote changes leave reminders stale on this device. The App
    /// calls this (debounced) whenever the task set changes, and after background refresh.
    /// Idempotent: `schedule()` uses the stable `task-<id>` identifier, so re-scheduling replaces
    /// rather than duplicates. The
    /// eligibility pre-filter bounds notification-center IPC to reminder-bearing tasks;
    /// `schedule()` keeps final say (quiet hours, past-due → cancel).
    public func resyncReminders() async {
        // The rows, not the observed snapshot: background refresh can run before any scene has
        // started observation, and an empty snapshot would cancel every reminder and schedule
        // none (IOS-CAP-BG). A failed read leaves the pending reminders as they are.
        guard let rows = try? await repository.fetchAll() else { return }
        await reminders.cancelAll()
        await reminders.rescheduleSweepReminder()   // cancelAll also removed the repeating sweep reminder
        for task in soonestReminderTasks(rows) { await refreshReminder(task) }
        await refreshBadge()
    }

    /// iOS keeps 64 pending notification requests and does not document which survive, so the
    /// sweep picks: the soonest `maxScheduledReminders` by `ReminderMath.nextFire` (the one fire
    /// rule: all-day hour, snooze, quiet hours). A task with no future fire takes no slot. Equal
    /// fire times break by id so every resync picks the same tasks (Android `ReminderPlanner.soonest`).
    /// 60 leaves room for single-task edits between resyncs. Tasks past the cap wait for the next
    /// resync, which runs on store changes and launch.
    private func soonestReminderTasks(_ rows: [Task]) -> [Task] {
        let settings = notificationSettings
        let inputs = ReminderMath.Inputs(masterEnabled: settings.enabled, defaultReminder: settings.defaultReminder)
        let now = clock()
        return rows
            .compactMap { task -> (task: Task, fire: Date)? in
                guard !task.isSaved,
                      let fire = ReminderMath.nextFire(for: task, inputs: inputs,
                                                       quietStart: settings.quietHoursStart,
                                                       quietEnd: settings.quietHoursEnd,
                                                       now: now, calendar: calendar)
                else { return nil }
                return (task, fire)
            }
            .sorted { ($0.fire, $0.task.id) < ($1.fire, $1.task.id) }
            .prefix(Self.maxScheduledReminders)
            .map(\.task)
    }

    /// Request OS notification authorization (contextual — product spec §9.2) and stamp
    /// `permissionAsked`. Routes through the injected scheduler so `GSDStore` stays free of
    /// `UserNotifications`. Returns whether reminders are authorized after the request. The
    /// scheduler's own `requestAuthorizationIfNeeded` no-ops when already determined, so calling
    /// this repeatedly (e.g. on every editor enable) only prompts once.
    @discardableResult
    public func requestNotificationAuthorization() async -> Bool {
        let granted = await reminders.requestAuthorizationIfNeeded()
        var settings = notificationSettings
        settings.permissionAsked = true
        notificationSettings = settings
        return granted
    }

    // MARK: Bulk operations (multi-select; each op is per-task, validated, stamps updatedAt)

    private func selectedTasks(_ ids: Set<String>) -> [Task] {
        tasks.filter { ids.contains($0.id) }
    }

    @discardableResult
    public func bulkComplete(ids: Set<String>) async throws -> BulkActionResult {
        await bulkApply(ids: ids) { task in
            try await setCompleted(id: task.id, completed: true)
        }
    }
    @discardableResult
    public func bulkMove(ids: Set<String>, to quadrant: Quadrant) async throws -> BulkActionResult {
        await bulkApply(ids: ids) { task in try await move(task, to: quadrant) }
    }
    @discardableResult
    public func bulkAddTags(ids: Set<String>, tags newTags: [String]) async throws -> BulkActionResult {
        let canonicalNewTags = Self.canonicalTags(newTags)
        return await bulkApply(ids: ids) { task in
            try await saveCurrentBulkTask(id: task.id) { current in
                let additions = canonicalNewTags.filter { !current.tags.contains($0) }
                current.tags.append(contentsOf: additions)
            }
        }
    }
    @discardableResult
    public func bulkRemoveTags(ids: Set<String>, tags removeTags: [String]) async throws -> BulkActionResult {
        let toRemove = Set(Self.canonicalTags(removeTags))
        return await bulkApply(ids: ids) { task in
            try await saveCurrentBulkTask(id: task.id) { current in
                current.tags.removeAll { toRemove.contains($0) }
            }
        }
    }
    @discardableResult
    public func bulkSetDue(ids: Set<String>, to dueDate: Date?) async throws -> BulkActionResult {
        await bulkApply(ids: ids) { task in
            try await saveCurrentBulkTask(id: task.id) { current in
                current.dueDate = dueDate
            }
        }
    }

    /// Apply a bulk field intent to the current row with the original save validation
    /// and normalization. Each task retains the batch's independent failure contract;
    /// its row/outbox transaction commits before callbacks or reminder effects.
    private func saveCurrentBulkTask(
        id: String, edit: @Sendable (inout Task) -> Void
    ) async throws {
        let result: (task: Task, enqueued: Bool)?
        do {
            await beginQueuedMutation()
            defer { finishQueuedMutation() }
            try _Concurrency.Task<Never, Never>.checkCancellation()
            let mutationClock = clock
            let defaultReminder = notificationSettings.defaultReminder
            result = try await repository.mutateTaskAndEnqueue(
                id: id, includingTaskGraph: false, queue: syncQueue,
                transform: { current, _ in
                    var updated = current
                    edit(&updated)
                    guard !(updated.isSaved && updated.completed) else {
                        throw TaskStoreError.savedItemRequiresReturn
                    }
                    updated.tags = Self.canonicalTags(updated.tags)
                    updated.notifyBefore = updated.notifyBefore ?? defaultReminder
                    updated.updatedAt = mutationClock()
                    try TaskValidator.validate(updated)
                    return updated
                },
                makeQueueItem: { updated, queued in
                    let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: id, in: queued)
                    return Self.makeQueueItem(
                        id, .update, payload: updated, at: mutationClock(),
                        serverDatasetGeneration: generation)
                }
            )
        }
        guard let result else { return }
        if result.enqueued { onMutation?() }
        await refreshReminder(result.task)
    }
    @discardableResult
    public func bulkDelete(ids: Set<String>) async throws -> BulkActionResult {
        await bulkApply(ids: ids) { task in try await delete(task) }
    }

    private func bulkApply(
        ids: Set<String>,
        operation: (Task) async throws -> Void
    ) async -> BulkActionResult {
        let selected = selectedTasks(ids)
        let selectedIDs = Set(selected.map(\.id))
        var completedIDs = ids.subtracting(selectedIDs)
        var failures: [BulkActionFailure] = []

        for task in selected {
            do {
                try await operation(task)
                completedIDs.insert(task.id)
            } catch {
                failures.append(BulkActionFailure(taskID: task.id, message: error.localizedDescription))
            }
        }

        return BulkActionResult(completedIDs: completedIDs, failures: failures)
    }

    // MARK: Data (export / import / reset)

    public enum ImportMode: Sendable { case replace, merge }

    /// Serialize every user-owned store to a `TaskExport` JSON payload (design-spec §3),
    /// in the web client's envelope shape so either client can restore the other's backup.
    ///
    /// Through 2.2.0 this wrote `tasks` alone, which silently dropped the archive, custom
    /// smart views and settings from every backup a user had ever taken — the same failure
    /// the web app fixed in its ADR 0014. Async because the archive and view stores are
    /// behind repositories.
    /// Export committed rows through one original SQLite snapshot. Observation is
    /// for presentation and may lag a completed mutation or another process's write.
    public func exportJSON() async throws -> Data {
        let scope = taskUndoScope
        let scopeID = scope.current
        await beginQueuedMutation()
        defer { finishQueuedMutation() }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        guard scope.matches(scopeID) else { throw TaskDatasetMutationError.contextChanged }
        // Freeze the original nonthrowing preferences while this Store owns the FIFO.
        // Export never invalidates receipts or changes persisted rows/settings.
        let exportedAt = clock()
        let notifications = NotificationSettingsWire(notificationSettings, updatedAt: clock())
        let archivePreferences = ArchiveSettingsWire(autoEnabled: archiveSettings.autoEnabled,
                                                     afterDays: archiveSettings.afterDays)
        let appPreferences = AppPreferencesWire(pinnedSmartViewIds: pinnedSmartViewIds,
                                                maxPinnedViews: SmartViewPinning.maxPins)
        let snapshot = try await repository.readDataset(
            stores: datasetStores, isCurrent: { scope.matches(scopeID) })
        try _Concurrency.Task<Never, Never>.checkCancellation()
        guard scope.matches(scopeID) else { throw TaskDatasetMutationError.contextChanged }
        let export = TaskExport(
            tasks: snapshot.tasks, exportedAt: exportedAt,
            archivedTasks: snapshot.archivedTasks, deletedTasks: snapshot.deletedTasks,
            smartViews: snapshot.smartViews, notificationSettings: notifications,
            archiveSettings: archivePreferences, appPreferences: appPreferences)
        return try TaskExport.encode(export)
    }

    /// Parse once, then commit every carried original store and the outbox together.
    /// The original importer remaps merge collisions against IDs read inside that write.
    /// Omitted companion tables stay untouched; explicit empty arrays clear on Replace.
    @discardableResult
    public func importTasks(_ data: Data, mode: ImportMode) async throws -> ImportResult {
        // Only Replace refuses a file whose rows are all unreadable: a merge deletes nothing. The
        // merge remap runs inside the write below, against the ids read there.
        let parsed = mode == .replace
            ? try TaskImporter.replace(from: data)
            : try TaskImporter.merge(from: data, existingIDs: [], newID: newID)
        await beginQueuedMutation()
        defer { finishQueuedMutation() }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        let replacing = mode == .replace
        let mutationClock = clock, makeID = newID
        let replacementStamp = replacing ? mutationClock() : nil
        let defaultReminder = parsed.notificationSettings?.defaultReminder ?? notificationSettings.defaultReminder
        let result = try await repository.importDataset(
            replacing: replacing, stores: datasetStores,
            prepare: { existingIDs in
                let result = replacing ? parsed : TaskImporter.merge(parsed, existingIDs: existingIDs, newID: makeID)
                let stamped = try result.tasks.map { task -> Task in
                    var task = task
                    task.updatedAt = replacementStamp ?? mutationClock()
                    task.notifyBefore = task.notifyBefore ?? defaultReminder
                    try TaskValidator.validate(task)
                    return task
                }
                return TaskDatasetImportPlan(result: result, tasks: stamped)
            },
            makeQueueItem: { id, operation, payload, queued in
                let generation = try SyncQueueItem.resolvedServerDatasetGeneration(for: id, in: queued)
                return Self.makeQueueItem(id, operation, payload: payload,
                                          at: replacementStamp ?? mutationClock(),
                                          serverDatasetGeneration: generation)
            })
        // No suspension separates the committed dataset, preferences and scope change.
        // A failed write retains every original row and its still-valid Undo offers.
        if replacing { invalidateUndoReceipts() }
        restoreImportedPreferences(result)
        onMutation?()
        return result
    }

    private var datasetStores: TaskDatasetStores {
        TaskDatasetStores(archive: archiveRepository, trash: trashRepository,
                          smartViews: smartViewRepository, queue: syncQueue)
    }

    /// UserDefaults settings have no throwing write API; apply them only after the
    /// original database transaction commits, before publishing the mutation.
    private func restoreImportedPreferences(_ result: ImportResult) {
        if let settings = result.notificationSettings { notificationSettings = settings }
        if let archive = result.archiveSettings {
            archiveSettings = ArchiveSettings(autoEnabled: archive.autoEnabled, afterDays: archive.afterDays)
        }
        if let pins = result.pinnedSmartViewIds {
            pinnedIDs = Array(pins.prefix(SmartViewPinning.maxPins))
            defaults.set(pinnedIDs, forKey: AppGroupDefaults.Key.pinnedSmartViewIds)
        }
    }

    /// Erase all app data EXCEPT the theme (design-spec §3 reset scope call): clears tasks,
    /// archived tasks, custom smart views, pinning, archive settings — and the sync queue +
    /// scheduled reminders. The queue clear matters even signed-out: stale queued mutations
    /// would otherwise re-create every "erased" task on the server at the next sign-in.
    /// `appTheme` + `hasOnboarded` live in the App layer's `@AppStorage` and are intentionally
    /// untouched.
    public func eraseAllData() async throws {
        await beginQueuedMutation()
        defer { finishQueuedMutation() }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        try await repository.eraseDataset(stores: datasetStores)
        invalidateUndoReceipts()
        pinnedIDs = []
        defaults.removeObject(forKey: AppGroupDefaults.Key.pinnedSmartViewIds)
        defaults.removeObject(forKey: AppGroupDefaults.Key.archiveAutoEnabled)
        defaults.removeObject(forKey: AppGroupDefaults.Key.archiveAfterDays)
        defaults.removeObject(forKey: AppGroupDefaults.Key.resurrectOnSight)
        FeedbackLocalState.reset(in: feedbackDefaults)
        WeeklySweepSettings.reset(in: defaults)
        // Keep the Store FIFO until postcommit effects finish, so a newly queued
        // creation cannot have its reminder removed by the previous erase.
        await reminders.cancelAll()
        await reminders.setBadge(0)
    }
}
