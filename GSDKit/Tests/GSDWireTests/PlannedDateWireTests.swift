import Foundation
import Testing
import GSDModel
@testable import GSDWire

struct PlannedDateWireTests {
    private let stamp = Date(timeIntervalSince1970: 1_800_000_000)
    private let planned = Date(timeIntervalSince1970: 1_800_086_400.125)

    private func task() -> Task {
        Task(id: "planned-wire", title: "Plan", description: "Readable notes",
             urgent: false, important: true, createdAt: stamp, updatedAt: stamp,
             dueDate: stamp.addingTimeInterval(3600), tags: ["kept"],
             subtasks: [Subtask(id: "child", title: "Keep", completed: false)],
             dependencies: ["dependency"], notifyBefore: 30,
             notificationSent: true, lastNotificationAt: stamp,
             snoozedUntil: stamp.addingTimeInterval(600),
             timeEntries: [TimeEntry(id: "timer", startedAt: stamp,
                                     endedAt: stamp.addingTimeInterval(90), notes: "Authored")],
             richContent: "{\"schemaVersion\":99,\"text\":\"שלום\"}")
    }

    private func withIntent(_ state: String) -> Task {
        var value = task()
        if state == "clear" { value.plannedDate = nil }
        if state == "value" { value.plannedDate = planned }
        return value
    }

    private func object(_ wire: PocketBaseTaskRecord) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(wire)) as? [String: Any])
    }

    private func remote(_ input: String) throws -> PocketBaseTaskRecord {
        var raw = try object(TaskWireMapper.toWire(task(), owner: "owner", deviceId: "remote", defaultReminder: 0))
        raw.removeValue(forKey: "planned_date")
        switch input {
        case "null": raw["planned_date"] = NSNull()
        case "empty": raw["planned_date"] = ""
        case "value": raw["planned_date"] = WireDate.format(planned)
        case "space": raw["planned_date"] = WireDate.formatPocketBase(planned)
        default: break
        }
        return try JSONDecoder().decode(PocketBaseTaskRecord.self, from: JSONSerialization.data(withJSONObject: raw))
    }

    @Test(arguments: ["unread", "clear", "value"])
    func outgoingPresenceUsesExistingWireDateWithoutChangingOtherFields(_ state: String) throws {
        let original = withIntent(state)
        var actual = try object(TaskWireMapper.toWire(original, owner: "owner", deviceId: "device", defaultReminder: 0))
        let field = actual.removeValue(forKey: "planned_date")
        var expectedOther = try object(TaskWireMapper.toWire(task(), owner: "owner", deviceId: "device", defaultReminder: 0))
        expectedOther.removeValue(forKey: "planned_date")
        if state == "unread" { #expect(field == nil) }
        else { #expect(field as? String == (state == "clear" ? "" : WireDate.format(planned))) }
        #expect(NSDictionary(dictionary: actual).isEqual(to: expectedOther))
        #expect(original == withIntent(state))
    }

    @Test(arguments: ["absent", "null", "empty", "value", "space"])
    func incomingPresenceSurvivesReconstructionAndWireEncoding(_ input: String) throws {
        let wire = try remote(input)
        let value = TaskWireMapper.toDomain(wire, mergingInto: nil)
        let isValue = input == "value" || input == "space"
        #expect(value.hasReadPlannedDate == (input != "absent"))
        #expect(value.plannedDate == (isValue ? planned : nil))
        let encoded = try object(wire)
        if input == "absent" { #expect(encoded["planned_date"] == nil) }
        else if !isValue { #expect(encoded["planned_date"] as? String == "") }
        else { #expect(WireDate.parse(encoded["planned_date"] as? String ?? "") == planned) }
        #expect(value.richContent == task().richContent)
        #expect(value.dueDate == task().dueDate && value.notifyBefore == 30)
        #expect(value.timeEntries == task().timeEntries)
    }

    @Test(arguments: ["unread", "clear", "value"])
    func missingRemotePlanningPreservesCurrentIntentAndReminder(_ state: String) throws {
        let current = withIntent(state)
        let incoming = try remote("absent")
        let merged = TaskWireMapper.toDomain(incoming, mergingInto: current)
        #expect(merged.hasReadPlannedDate == current.hasReadPlannedDate)
        #expect(merged.plannedDate == current.plannedDate)
        #expect(merged.notificationSent == current.notificationSent)
        #expect(merged.lastNotificationAt == current.lastNotificationAt)
        #expect(merged.snoozedUntil == current.snoozedUntil)
        #expect(merged.richContent == current.richContent && merged.timeEntries == current.timeEntries)
    }

    @Test(arguments: ["null", "empty", "value"])
    func representedRemoteIntentWinsOverCurrentDateOrClear(_ input: String) throws {
        let current = withIntent(input == "value" ? "clear" : "value")
        let merged = TaskWireMapper.toDomain(try remote(input), mergingInto: current)
        #expect(merged.hasReadPlannedDate)
        #expect(merged.plannedDate == (input == "value" ? planned : nil))
        #expect(merged.updatedAt == current.updatedAt && merged.createdAt == current.createdAt)
        #expect(merged.dueDate == current.dueDate && merged.richContent == current.richContent)
    }

    @Test(arguments: ["missing", "unread", "clear", "value"])
    func queuedPayloadUsesCurrentRepresentedIntentAndOtherwiseOmits(_ state: String) throws {
        var payload = task()
        payload.plannedDate = planned.addingTimeInterval(-86_400)
        let current: Task? = state == "missing" ? nil : withIntent(state)
        let wire = TaskWireMapper.toWire(payload, current: current, owner: "owner", deviceId: "device", defaultReminder: 0)
        let actual = try object(wire)
        if state == "clear" { #expect(actual["planned_date"] as? String == "") }
        else if state == "value" { #expect(actual["planned_date"] as? String == WireDate.format(planned)) }
        else { #expect(actual["planned_date"] == nil) }
        #expect(payload.plannedDate == planned.addingTimeInterval(-86_400))
        #expect(wire.title == payload.title && wire.dueDate == WireDate.format(payload.dueDate))
        #expect(wire.richContent == current?.richContent)
    }

    @Test(arguments: ["not-a-date", " ", "2026-13-40", "10000-01-01T00:00:00.000Z"])
    func invalidNonemptyDateFailsDecodeInsteadOfBecomingClear(_ rawDate: String) throws {
        var raw = try object(TaskWireMapper.toWire(task(), owner: "owner", deviceId: "remote", defaultReminder: 0))
        raw["planned_date"] = rawDate
        let bytes = try JSONSerialization.data(withJSONObject: raw)
        var refused = false
        do { _ = try JSONDecoder().decode(PocketBaseTaskRecord.self, from: bytes) }
        catch is DecodingError { refused = true }
        #expect(refused)
    }

    @Test(arguments: ["number", "boolean", "array", "object"])
    func nonStringPlanningUsesTypedDecoderRefusal(_ kind: String) throws {
        var raw = try object(TaskWireMapper.toWire(task(), owner: "owner", deviceId: "remote", defaultReminder: 0))
        switch kind {
        case "number": raw["planned_date"] = 42
        case "boolean": raw["planned_date"] = true
        case "array": raw["planned_date"] = ["2026-11-01T10:00:00.000Z"]
        default: raw["planned_date"] = ["date": "2026-11-01T10:00:00.000Z"]
        }
        let bytes = try JSONSerialization.data(withJSONObject: raw)
        var refused = false
        do { _ = try JSONDecoder().decode(PocketBaseTaskRecord.self, from: bytes) }
        catch is DecodingError { refused = true }
        #expect(refused)
    }

    @Test func originalFailableListSkipsOnlyTheInvalidPlanningRecord() throws {
        var invalid = try object(TaskWireMapper.toWire(task(), owner: "owner", deviceId: "remote", defaultReminder: 0))
        invalid["task_id"] = "invalid"
        invalid["planned_date"] = "not-a-date"
        var valid = invalid
        valid["task_id"] = "valid"
        valid["planned_date"] = WireDate.format(planned)
        let records = try PocketBaseTaskRecord.decodeList(JSONSerialization.data(withJSONObject: [invalid, valid]))
        #expect(records.map(\.taskId) == ["valid"])
        if let record = records.first {
            let value = TaskWireMapper.toDomain(record, mergingInto: nil)
            #expect(value.hasReadPlannedDate && value.plannedDate == planned)
        }
    }
}
