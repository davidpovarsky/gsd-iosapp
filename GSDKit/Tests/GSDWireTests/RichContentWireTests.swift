import Foundation
import Testing
import GSDModel
@testable import GSDWire

struct RichContentWireTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func task(_ content: String? = "original document") -> Task {
        Task(id: "rich-wire", title: "Plan", description: "Readable", urgent: false, important: true,
             createdAt: now, updatedAt: now, dueDate: now, notifyBefore: 30, richContent: content)
    }

    @Test func fullRecordPushPullRetainsExactDocumentAndReminder() throws {
        let original = task("{\"schemaVersion\":99,\"source\":\"שלום\"}")
        let wire = TaskWireMapper.toWire(original, owner: "owner", deviceId: "device", defaultReminder: 0)
        let encoded = try JSONEncoder().encode(wire)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["rich_content"] as? String == original.richContent)
        let decoded = try JSONDecoder().decode(PocketBaseTaskRecord.self, from: encoded)
        let pulled = TaskWireMapper.toDomain(decoded, mergingInto: nil)
        #expect(pulled.richContent == original.richContent)
        #expect(pulled.description == original.description)
        #expect(pulled.dueDate == original.dueDate && pulled.notifyBefore == original.notifyBefore)
    }

    @Test func absentRemoteFieldPreservesKnownContentButExplicitEmptyClears() {
        let local = task()
        var remote = TaskWireMapper.toWire(local, owner: "owner", deviceId: "device", defaultReminder: 0)
        remote.richContent = nil
        #expect(TaskWireMapper.toDomain(remote, mergingInto: local).richContent == local.richContent)
        remote.richContent = ""
        #expect(TaskWireMapper.toDomain(remote, mergingInto: local).richContent == nil)
    }

    @Test func staleQueuedPayloadUsesLiveContentPair() {
        let queued = task(nil)
        var current = task("new document state"); current.description = "New fallback"
        let wire = TaskWireMapper.toWire(queued, current: current, owner: "owner",
            deviceId: "device", defaultReminder: 0)
        #expect(wire.richContent == current.richContent)
        #expect(wire.description == current.description)
    }

    @Test func missingLiveRowOmitsRichFieldInsteadOfErasingRemoteContent() throws {
        let wire = TaskWireMapper.toWire(task(nil), current: nil, owner: "owner",
            deviceId: "device", defaultReminder: 0)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(wire)) as? [String: Any])
        #expect(object["rich_content"] == nil)
    }

    @Test func explicitNativeClearIsAnEmptyWireValue() {
        let wire = TaskWireMapper.toWire(task(nil), owner: "owner", deviceId: "device", defaultReminder: 0)
        #expect(wire.richContent == "")
    }
}
