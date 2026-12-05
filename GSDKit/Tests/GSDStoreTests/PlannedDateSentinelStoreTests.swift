import Foundation
import Testing
import GSDModel
@testable import GSDStore

@MainActor
struct PlannedDateSentinelStoreTests {
    @Test(arguments: [false, true], [false, true])
    func refusingCreateOrSaveLeavesTaskAndOutboxUntouched(_ saving: Bool, _ numericLibrary: Bool) async throws {
        typealias F = PlannedDatePreservationFixture
        let app = try AppDatabase.inMemory()
        let repository = GRDBTaskRepository(app)
        let queue = GRDBSyncQueueRepository(app)
        let original = F.task(.value)
        if saving { try await repository.upsert(original) }
        try await queue.enqueue(F.item(F.task(.clear, id: "unrelated"), id: "retained-queue"))
        let defaults = try #require(UserDefaults(suiteName: "sentinel-\(UUID().uuidString)"))
        let store = TaskStore(
            repository: repository,
            smartViewRepository: GRDBSmartViewRepository(app),
            archiveRepository: GRDBArchiveRepository(app),
            trashRepository: GRDBTrashRepository(app),
            defaults: defaults,
            clock: { F.moveStamp },
            syncQueue: queue
        )
        var callbacks = 0
        store.onMutation = { callbacks += 1 }
        let before = try await F.snapshot(app)
        let codec = ISO8601DateFormatter()
        codec.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var proposed = original
        let sentinel = try #require(codec.date(from: "0001-01-01T00:00:00.000Z"))
        proposed.plannedDate = numericLibrary ? Date(timeIntervalSince1970: -62_135_596_800) : sentinel
        await #expect(throws: ValidationError.plannedDateInvalid) {
            if saving { try await store.save(proposed) }
            else { try await store.create(proposed) }
        }
        #expect(try await F.snapshot(app) == before)
        #expect(callbacks == 0)
    }
}
