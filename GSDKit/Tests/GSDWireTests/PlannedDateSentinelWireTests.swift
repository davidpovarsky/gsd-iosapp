import Foundation
import Testing
import GSDModel
@testable import GSDWire

struct PlannedDateSentinelWireTests {
    private func bytes(_ value: String) throws -> Data {
        let task = Task(id: "wire-sentinel", title: "Original task", urgent: false, important: false,
                        createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                        updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let record = TaskWireMapper.toWire(task, owner: "owner", deviceId: "device", defaultReminder: 0)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        object["planned_date"] = value
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test(arguments: [
        "0001-01-01T00:00:00.000Z",
        "0001-01-01T00:00:00Z",
        "0001-01-01 00:00:00.000Z",
        "0001-01-01T01:00:00.000+01:00"
    ])
    func refusesSentinelAndEquivalentOffsetInsteadOfTreatingItAsClear(_ value: String) throws {
        let data = try bytes(value)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(PocketBaseTaskRecord.self, from: data)
        }
    }

    @Test(arguments: ["0001-01-01T00:00:00.001Z", "0001-01-01 00:00:00.001Z"])
    func retainsNeighborThroughOriginalWireMapper(_ value: String) throws {
        let wire = try JSONDecoder().decode(PocketBaseTaskRecord.self, from: bytes(value))
        let task = TaskWireMapper.toDomain(wire, mergingInto: nil)
        #expect(task.hasReadPlannedDate)
        #expect(WireDate.format(task.plannedDate) == "0001-01-01T00:00:00.001Z")
    }
}
