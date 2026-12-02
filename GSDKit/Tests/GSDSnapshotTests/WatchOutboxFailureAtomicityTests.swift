import Testing
import Foundation
import GSDModel
import GSDSnapshot

struct WatchOutboxFailureAtomicityTests {
    private struct Fixture {
        let directory: URL
        var file: URL { directory.appendingPathComponent(WatchOutbox.fileName) }

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("WatchOutboxAtomicity-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }

        func setWritable(_ writable: Bool) throws {
            try FileManager.default.setAttributes([.posixPermissions: writable ? 0o700 : 0o500],
                                                  ofItemAtPath: directory.path)
        }

        func cleanup() {
            do {
                try setWritable(true)
                try FileManager.default.removeItem(at: directory)
            } catch {
                Issue.record("Owned fixture cleanup failed: \(error)")
            }
        }
    }

    private func command(_ id: String) -> WatchCommand {
        WatchCommand(id: id, issuedAt: Date(timeIntervalSince1970: 100),
                     kind: .complete(taskID: "task-\(id)"))
    }

    private func seeded(_ fixture: Fixture) throws -> WatchOutbox {
        var outbox = WatchOutbox(directoryURL: fixture.directory)
        try outbox.add(command("a"))
        try outbox.add(command("b"))
        return outbox
    }

    private func assertFailedWrite(_ mutation: (inout WatchOutbox) throws -> Void) throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var outbox = try seeded(fixture)
        let before = outbox.commands
        let bytes = try Data(contentsOf: fixture.file)
        try fixture.setWritable(false)

        #expect(throws: (any Error).self) { try mutation(&outbox) }

        #expect(outbox.commands == before)
        #expect(outbox.unsent(excluding: ["a"]) == [command("b")])
        #expect(try Data(contentsOf: fixture.file) == bytes)
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == before)
    }

    @Test func missingContainerDoesNotEnqueue() {
        var outbox = WatchOutbox(directoryURL: nil)
        #expect(throws: WatchStoreError.self) { try outbox.add(command("a")) }
        #expect(outbox.commands.isEmpty)
        #expect(outbox.unsent(excluding: []).isEmpty)
    }

    @Test func encodingFailureKeepsMemoryAndDisk() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var outbox = try seeded(fixture)
        let before = outbox.commands
        let bytes = try Data(contentsOf: fixture.file)
        let invalid = WatchCommand(id: "invalid-date", issuedAt: Date(timeIntervalSince1970: .nan),
                                   kind: .complete(taskID: "task-invalid"))

        #expect(throws: EncodingError.self) { try outbox.add(invalid) }

        #expect(outbox.commands == before)
        #expect(try Data(contentsOf: fixture.file) == bytes)
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == before)
    }

    @Test func failedAddKeepsMemoryAndDisk() throws {
        try assertFailedWrite { try $0.add(command("c")) }
    }

    @Test func failedRemoveKeepsMemoryAndDisk() throws {
        try assertFailedWrite { try $0.remove(id: "b") }
    }

    @Test func failedAcknowledgementKeepsMemoryAndDisk() throws {
        try assertFailedWrite { try $0.drop(acknowledged: ["a", "b"]) }
    }

    @Test func retryAfterFailedAddDoesNotDuplicate() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var outbox = try seeded(fixture)
        try fixture.setWritable(false)
        #expect(throws: (any Error).self) { try outbox.add(command("c")) }
        try fixture.setWritable(true)

        try outbox.add(command("c"))

        #expect(outbox.commands.map(\.id) == ["a", "b", "c"])
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == outbox.commands)
    }

    @Test func noMatchingAcknowledgementDoesNotWrite() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var outbox = try seeded(fixture)
        let bytes = try Data(contentsOf: fixture.file)
        try fixture.setWritable(false)

        try outbox.drop(acknowledged: ["unknown"])

        #expect(outbox.commands.map(\.id) == ["a", "b"])
        #expect(try Data(contentsOf: fixture.file) == bytes)
    }

    @Test func missingRemovalStillReportsWriteFailure() throws {
        try assertFailedWrite { try $0.remove(id: "unknown") }
    }

    @Test func successfulMutationsPreserveOrderAndRoundTrip() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var outbox = try seeded(fixture)
        try outbox.add(command("a"))
        try outbox.add(command("c"))
        #expect(outbox.commands.map(\.id) == ["a", "b", "a", "c"])
        try outbox.remove(id: "a")
        #expect(outbox.commands.map(\.id) == ["b", "c"])
        try outbox.drop(acknowledged: ["b", "unknown"])
        #expect(outbox.commands == [command("c")])
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == outbox.commands)
    }

    @Test func copyThenPublishConsumerGuardStillWorks() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var published = try seeded(fixture)
        let before = published.commands
        var pending = published
        try fixture.setWritable(false)
        do {
            try pending.add(command("c"))
            published = pending
            Issue.record("Expected a real disk write failure")
        } catch {
            #expect(published.commands == before)
        }
        try fixture.setWritable(true)
        pending = published
        try pending.add(command("c"))
        published = pending
        #expect(published.commands.map(\.id) == ["a", "b", "c"])
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == published.commands)
    }

    @Test func legacyAndScopedCommandsKeepTheirIdentity() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let legacy = #"[{"id":"legacy","issuedAt":0,"kind":"complete","taskID":"task-legacy"}]"#
        try Data(legacy.utf8).write(to: fixture.file)
        var outbox = WatchOutbox(directoryURL: fixture.directory)
        let old = try #require(outbox.commands.first)
        #expect(old.accountScope == nil)
        let scope = WatchAccountScope.account(userID: "synthetic-owner",
                                              datasetID: "95B0557B-6F6B-4693-86FA-F4D57B1472A1")
        let scoped = WatchCommand(id: "scoped", issuedAt: Date(timeIntervalSince1970: 200),
                                  kind: .capture(text: "synthetic", quadrant: .urgentImportant),
                                  accountScope: scope)
        try outbox.add(scoped)
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == [old, scoped])
        try outbox.drop(acknowledged: ["scoped"])
        #expect(WatchOutbox(directoryURL: fixture.directory).commands == [old])
    }
}
