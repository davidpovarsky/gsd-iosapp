import Foundation
import GRDB
import Testing
import GSDModel
@testable import GSDStore

struct LibraryPlannedDatePreservationTests {
    typealias F = PlannedDatePreservationFixture

    @Test(arguments: F.Move.allCases, F.Place.allCases)
    func unreadLibraryMoveRetainsCurrentPlannedValue(destination: F.Move, source: F.Place) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: source, in: app)
        let other = F.task(.clear, id: "other-task", title: "Unrelated")
        try await F.seed(other, at: .live, in: app)
        var incoming = try F.unread(current)
        incoming.title = "Legacy remote library"
        let item = try F.libraryItem(incoming, kind: destination)
        let library = GRDBCloudLibraryRepository(app)
        try await library.apply(item, owner: "account-a", stampedAt: F.moveStamp)
        let place: F.Place = destination == .archive ? .archive : .trash
        try F.expect(try await F.fetch(place, in: app), incoming: incoming, planning: current)
        #expect(try await F.fetch(.live, in: app) == nil)
        #expect(try await F.fetch(destination == .archive ? .trash : .archive, in: app) == nil)
        try F.expect(try await F.fetch(.live, in: app, id: other.id), incoming: other, planning: other)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let change = try #require(changes.first { $0.item.entityId == current.id })
        #expect(!change.pending)
        #expect(change.item.clientUpdatedAt == item.clientUpdatedAt)
        try F.expect(try F.decodePayload(change.item.payload), incoming: incoming, planning: current)
    }

    @Test(arguments: F.Move.allCases)
    func unreadLibraryApplyRetainsKnownClear(destination: F.Move) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.clear)
        let place: F.Place = destination == .archive ? .archive : .trash
        try await F.seed(current, at: place, in: app)
        let incoming = try F.unread(current)
        let library = GRDBCloudLibraryRepository(app)
        try await library.apply(try F.libraryItem(incoming, kind: destination),
                                owner: "account-a", stampedAt: F.moveStamp)
        try F.expect(try await F.fetch(place, in: app), incoming: incoming, planning: current)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let change = try #require(changes.first)
        try F.expect(try F.decodePayload(change.item.payload), incoming: incoming, planning: current)
    }

    @Test(arguments: F.Move.allCases, F.known)
    func representedLibraryValueOrClearRemainsAuthoritative(destination: F.Move, presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory()
        var current = F.task(.value)
        current.plannedDate = F.planned.addingTimeInterval(900)
        try await F.seed(current, at: .live, in: app)
        let incoming = F.task(presence, title: "Represented library")
        try await GRDBCloudLibraryRepository(app).apply(
            try F.libraryItem(incoming, kind: destination), owner: "account-a", stampedAt: F.moveStamp)
        try F.expect(try await F.fetch(destination == .archive ? .archive : .trash, in: app),
                     incoming: incoming, planning: incoming)
    }

    @Test func newerLiveRefusalStillWinsBeforeLibraryMove() async throws {
        let app = try AppDatabase.inMemory()
        var current = F.task(.value)
        current.updatedAt = F.moveStamp.addingTimeInterval(100)
        try await F.seed(current, at: .live, in: app)
        let incoming = F.task(.clear, title: "Older library")
        let library = GRDBCloudLibraryRepository(app)
        try await library.apply(try F.libraryItem(incoming, kind: .archive),
                                owner: "account-a", stampedAt: F.moveStamp)
        try F.expect(try await F.fetch(.live, in: app), incoming: current, planning: current)
        #expect(try await F.fetch(.archive, in: app) == nil)
        let changes = try await library.capture(owner: "account-a", now: current.updatedAt)
        let healing = try #require(changes.first)
        #expect(healing.item.deleted && healing.pending && healing.item.payload.isEmpty)
    }
}

extension LibraryPlannedDatePreservationTests {
    @Test(arguments: F.Move.allCases, F.known)
    func exactUnreadLibraryBackfillChangesOnlyPlanningAndItsPayload(kind: F.Move, presence: F.Presence) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        let task = F.task(.unread), place: F.Place = kind == .archive ? .archive : .trash
        try await F.seed(task, at: place, in: app)
        let capturedList = try await library.capture(owner: "account-a", now: F.moveStamp)
        let captured = try #require(capturedList.first)
        let before = try await F.recoveryBytes(place, in: app, ignoringPlanning: true)
        let value = presence == .clear ? nil : F.planned
        let result = try await library.backfillPlannedDate(value, expected: captured, owner: "account-a")
        let repaired = try #require(result)
        var expectedTask = task
        expectedTask.plannedDate = value
        try F.expect(try await F.fetch(place, in: app), incoming: expectedTask, planning: expectedTask)
        try F.expect(try F.decodePayload(repaired.item.payload), incoming: expectedTask, planning: expectedTask)
        #expect(repaired.pending == captured.pending)
        #expect(repaired.item.clientUpdatedAt == captured.item.clientUpdatedAt)
        #expect(repaired.item.kind == captured.item.kind && repaired.item.entityId == captured.item.entityId)
        #expect(try await F.recoveryBytes(place, in: app, ignoringPlanning: true) == before)
        #expect(try await GRDBSyncQueueRepository(app).all().isEmpty)
        let recaptured = try await library.capture(owner: "account-a", now: F.moveStamp.addingTimeInterval(50))
        #expect(recaptured.first?.item == repaired.item)
        #expect(recaptured.first?.pending == repaired.pending)
    }

    @Test(arguments: ["owner", "version", "pending", "raw_bytes", "current_bytes",
                      "current_known", "current_missing", "current_changed"])
    func backfillRefusesChangedCaptureOrCurrentRowWithoutWriting(change: String) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        var task = F.task(.unread)
        task.description = "e\u{301}"
        try await F.seed(task, at: .archive, in: app)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let captured = try #require(changes.first)
        var expected = captured, owner = "account-a"
        let taskID = task.id
        switch change {
        case "owner": owner = "another-account"
        case "version": expected.item.clientUpdatedAt += "different"
        case "pending": try await library.acknowledge(captured.item, owner: owner)
        case "raw_bytes":
            expected.item.payload = expected.item.payload.replacingOccurrences(of: "e\u{301}", with: "\u{e9}")
            #expect(expected.item == captured.item)
            #expect(!expected.item.payload.utf8.elementsEqual(captured.item.payload.utf8))
        case "current_bytes":
            try await app.writer.write { db in
                try db.execute(sql: "UPDATE archivedTasks SET description = ? WHERE id = ?",
                               arguments: ["\u{e9}", taskID])
            }
            #expect(try await F.fetch(.archive, in: app) == task)
        case "current_known":
            try await app.writer.write { db in
                try db.execute(sql: "UPDATE archivedTasks SET plannedDateKnown = 1 WHERE id = ?", arguments: [taskID])
            }
        case "current_missing":
            try await GRDBArchiveRepository(app).deletePermanently(id: taskID)
        default:
            try await app.writer.write { db in
                try db.execute(sql: "UPDATE archivedTasks SET title = 'Acknowledged edit' WHERE id = ?", arguments: [taskID])
            }
        }
        let before = try await F.snapshot(app)
        let result = try await library.backfillPlannedDate(F.planned, expected: expected, owner: owner)
        #expect(result == nil)
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: F.Move.allCases, [false, true])
    func backfillRowOrMetadataFailureRollsBackBoth(kind: F.Move, failMetadata: Bool) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        let place: F.Place = kind == .archive ? .archive : .trash
        try await F.seed(F.task(.unread), at: place, in: app)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let captured = try #require(changes.first)
        try await app.writer.write { db in
            let table = failMetadata ? "cloudLibrarySync" : place.rawValue
            try db.execute(sql: """
                CREATE TRIGGER reject_repair BEFORE UPDATE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'repair rollback'); END
                """)
        }
        let before = try await F.snapshot(app)
        await #expect(throws: DatabaseError.self) {
            _ = try await library.backfillPlannedDate(F.planned, expected: captured, owner: "account-a")
        }
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: F.Move.allCases)
    func libraryMoveFailureRollsBackSourcesAndRetainedOutbox(kind: F.Move) async throws {
        let app = try AppDatabase.inMemory(), current = F.task(.value)
        try await F.seed(current, at: .live, in: app)
        try await GRDBSyncQueueRepository(app).enqueue(F.item(current))
        try await app.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER reject_library_move BEFORE DELETE ON tasks
                BEGIN SELECT RAISE(ABORT, 'library rollback'); END
                """)
        }
        let before = try await F.snapshot(app), item = try F.libraryItem(F.task(.unread), kind: kind)
        await #expect(throws: DatabaseError.self) {
            try await GRDBCloudLibraryRepository(app).apply(item, owner: "account-a", stampedAt: F.moveStamp)
        }
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: F.Move.allCases, [false, true])
    func librarySourcePriorityDoesNotSkipLiveOrDestinationClear(kind: F.Move, clearLive: Bool) async throws {
        let app = try AppDatabase.inMemory(), clear = F.task(.clear), value = F.task(.value)
        try await F.seed(clearLive ? clear : F.task(.unread), at: .live, in: app)
        try await F.seed(clearLive ? value : clear, at: kind == .archive ? .archive : .trash, in: app)
        try await F.seed(value, at: kind == .archive ? .trash : .archive, in: app)
        let incoming = F.task(.unread, title: "Library move")
        let library = GRDBCloudLibraryRepository(app)
        try await library.apply(try F.libraryItem(incoming, kind: kind), owner: "account-a", stampedAt: F.moveStamp)
        try F.expect(try await F.fetch(kind == .archive ? .archive : .trash, in: app),
                     incoming: incoming, planning: clear)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let current = try #require(changes.first { $0.item.kind == kind.rawValue && !$0.item.deleted })
        try F.expect(try F.decodePayload(current.item.payload), incoming: incoming, planning: clear)
    }

    @Test(arguments: F.Move.allCases)
    func richThenPlannedRepairRequiresTheReturnedExactSnapshot(kind: F.Move) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        var task = F.task(.unread)
        task.richContent = nil
        let place: F.Place = kind == .archive ? .archive : .trash
        try await F.seed(task, at: place, in: app)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let captured = try #require(changes.first)
        let richResult = try await library.backfillRichContent(F.rich, expected: captured, owner: "account-a")
        let rich = try #require(richResult)
        let stale = try await library.backfillPlannedDate(F.planned, expected: captured, owner: "account-a")
        #expect(stale == nil)
        let result = try await library.backfillPlannedDate(F.planned, expected: rich, owner: "account-a")
        let repaired = try #require(result)
        task.richContent = F.rich
        task.plannedDate = F.planned
        try F.expect(try await F.fetch(place, in: app), incoming: task, planning: task)
        try F.expect(try F.decodePayload(repaired.item.payload), incoming: task, planning: task)
        #expect(repaired.item.clientUpdatedAt == captured.item.clientUpdatedAt && repaired.pending == captured.pending)
    }

    @Test(arguments: [Double.nan, Double.infinity])
    func unrepresentableBackfillDateCannotMutateTheRowOrPendingPayload(seconds: Double) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        try await F.seed(F.task(.unread), at: .archive, in: app)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let captured = try #require(changes.first), before = try await F.snapshot(app)
        await #expect(throws: (any Error).self) {
            _ = try await library.backfillPlannedDate(Date(timeIntervalSince1970: seconds),
                                                      expected: captured, owner: "account-a")
        }
        #expect(try await F.snapshot(app) == before)
    }

    @Test(arguments: F.Move.allCases)
    func fractionalBackfillReturnsTheSameNormalizedDateAsTheStoredPayload(kind: F.Move) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        let task = F.task(.unread), place: F.Place = kind == .archive ? .archive : .trash
        try await F.seed(task, at: place, in: app)
        let changes = try await library.capture(owner: "account-a", now: F.moveStamp)
        let captured = try #require(changes.first)
        let value = Date(timeIntervalSince1970: 1_700_000_050.123456)
        let result = try await library.backfillPlannedDate(value, expected: captured, owner: "account-a")
        let repaired = try #require(result)
        let storedValue = try await F.fetch(place, in: app)
        let stored = try #require(storedValue)
        let decoded = try F.decodePayload(repaired.item.payload)
        // The original milliseconds JSON codec can change the Date's reference
        // Double by one ULP. Bind the complete payload to the persisted row.
        let expectedPayload = try F.payload(stored)
        #expect(Data(repaired.item.payload.utf8) == Data(expectedPayload.utf8))
        let expectedDecoded = try F.decodePayload(expectedPayload)
        #expect(decoded == expectedDecoded && decoded.hasReadPlannedDate && stored.hasReadPlannedDate)
        var decodedWithStoredPlanning = decoded
        decodedWithStoredPlanning.plannedDate = stored.plannedDate
        #expect(decodedWithStoredPlanning == stored)
        let date = try #require(stored.plannedDate)
        #expect(abs(date.timeIntervalSince(value)) < 0.001)
    }

    @Test(arguments: ["archive", "trash", "view"])
    func deletedOrNonTaskLibraryItemsDoNotAttemptPlanningRepair(kind: String) async throws {
        let app = try AppDatabase.inMemory(), library = GRDBCloudLibraryRepository(app)
        let item = CloudLibraryItem(kind: kind, entityId: "planning-row", payload: "not decoded",
                                    clientUpdatedAt: "original-version", deleted: kind != "view")
        let before = try await F.snapshot(app)
        let result = try await library.backfillPlannedDate(F.planned,
            expected: CloudLibraryChange(item: item, pending: true), owner: "account-a")
        #expect(result == nil)
        #expect(try await F.snapshot(app) == before)
    }
}
