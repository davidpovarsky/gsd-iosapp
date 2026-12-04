import Testing
import Foundation
import GRDB
import GSDModel
@testable import GSDStore

@MainActor
struct TaskStoreTimeEntryLimitTests {
    enum NoteCase: String, CaseIterable, Sendable {
        case unchanged, cleared, visible
        var input: String? {
            switch self {
            case .unchanged: nil
            case .cleared: ""
            case .visible: "סיום 👩‍💻\nשורה"
            }
        }
    }

    private struct Fixture {
        let database: AppDatabase
        let store: TaskStore
        let repository: GRDBTaskRepository
        let queue: GRDBSyncQueueRepository
        func close() { try? database.writer.close() }
    }
    private let opened = Date(timeIntervalSince1970: 1_700_000_000)
    private let written = Date(timeIntervalSince1970: 1_700_010_000)

    private func fixture() throws -> Fixture {
        let database = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(database)
        let queue = GRDBSyncQueueRepository(database)
        let store = TaskStore(
            repository: repository,
            smartViewRepository: GRDBSmartViewRepository(database),
            archiveRepository: GRDBArchiveRepository(database),
            trashRepository: GRDBTrashRepository(database),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            clock: { Date(timeIntervalSince1970: 1_700_010_000) }, syncQueue: queue)
        return Fixture(database: database, store: store, repository: repository, queue: queue)
    }

    private func task(count: Int, running: Bool = false, saved: Bool = false) -> GSDModel.Task {
        var task = GSDModel.Task(
            id: "timer-limit", title: "כותרת עדכנית", description: "Existing notes",
            urgent: false, important: true, createdAt: opened, updatedAt: opened,
            richContent: "{\"state\":{\"text\":\"שָׁלוֹם 👩‍💻\"}}")
        task.timeEntries = (0..<count).map { index in
            let start = opened.addingTimeInterval(Double(index * 2))
            return TimeEntry(id: String(format: "%08d", index), startedAt: start,
                             endedAt: start.addingTimeInterval(1), notes: "Retained \(index)")
        }
        if running {
            task.timeEntries[count - 1].startedAt = written.addingTimeInterval(-61)
            task.timeEntries[count - 1].endedAt = nil
            task.timeEntries[count - 1].notes = "Keep current notes"
        }
        task.timeSpent = count / 60
        task.savedAt = saved ? opened : nil
        return task
    }

    @Test func fullCurrentHistoryRejectsStartWithoutAnyPersistedOrQueueEffects() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = task(count: 1000)
        let stale = task(count: 0)
        try await fixture.repository.upsert(current)
        let binding = SyncQueueItem(
            id: "existing-binding", taskId: current.id, operation: .update, timestamp: 1,
            payload: current, status: .failed, serverDatasetGeneration: "history-generation")
        try await fixture.queue.enqueue(binding)
        let beforeQueue = try await fixture.queue.all()
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }

        await #expect(throws: ValidationError.tooManyTimeEntries) {
            try await fixture.store.startTimer(stale)
        }

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(stored == current)
        #expect(stored.richContent.map { Array($0.utf8) } == current.richContent.map { Array($0.utf8) })
        #expect(try await fixture.queue.all() == beforeQueue)
        #expect(callbacks == 0)
    }

    @Test func theLastAvailableEntrySlotRemainsUsableFromAStaleCaller() async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = task(count: 999)
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }

        try await fixture.store.startTimer(task(count: 0))

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(stored.timeEntries.count == 1000)
        #expect(Array(stored.timeEntries.prefix(999)) == current.timeEntries)
        let running = try #require(TimeTracking.runningEntry(stored.timeEntries))
        #expect(running.startedAt == written && running.id.count == IDGenerator.Size.timeEntry)
        #expect(stored.updatedAt == written)
        #expect(stored.timeSpent == current.timeSpent)
        let pending = try await fixture.queue.pending()
        #expect(pending.count == 1 && pending.first?.payload == stored)
        #expect(callbacks == 1)
    }

    @Test(arguments: [false, true])
    func originalSavedAndRunningErrorsKeepPrecedenceAtTheLimit(saved: Bool) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = task(count: 1000, running: true, saved: saved)
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }

        if saved {
            await #expect(throws: TaskStoreError.savedItemRequiresReturn) {
                try await fixture.store.startTimer(task(count: 0))
            }
        } else {
            await #expect(throws: TimeTrackingError.alreadyRunning) {
                try await fixture.store.startTimer(task(count: 0))
            }
        }

        #expect(try await fixture.repository.fetch(id: current.id) == current)
        #expect(try await fixture.queue.all().isEmpty)
        #expect(callbacks == 0)
    }

    @Test(arguments: NoteCase.allCases)
    func stoppingAtTheLimitRetainsHistoryAndTheOriginalNoteContract(noteCase: NoteCase) async throws {
        let fixture = try fixture()
        defer { fixture.close() }
        let current = task(count: 1000, running: true)
        try await fixture.repository.upsert(current)
        var callbacks = 0
        fixture.store.onMutation = { callbacks += 1 }

        try await fixture.store.stopTimer(task(count: 0), notes: noteCase.input)

        let stored = try #require(try await fixture.repository.fetch(id: current.id))
        #expect(stored.timeEntries.count == 1000)
        #expect(Array(stored.timeEntries.prefix(999)) == Array(current.timeEntries.prefix(999)))
        #expect(stored.timeEntries.last?.endedAt == written)
        #expect(stored.timeEntries.last?.notes == (noteCase.input ?? "Keep current notes"))
        #expect(stored.timeSpent == 17) // 999 completed seconds + 61 seconds, then floor.
        #expect(TimeTracking.runningEntry(stored.timeEntries) == nil)
        let pending = try await fixture.queue.pending()
        #expect(pending.count == 1 && pending.first?.payload == stored)
        #expect(callbacks == 1)
    }
}
