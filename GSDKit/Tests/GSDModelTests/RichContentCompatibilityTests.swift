import Foundation
import Testing
@testable import GSDModel

struct RichContentCompatibilityTests {
    @Test func richDocumentSurvivesThePublicBackupShape() throws {
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let task = Task(id: "rich-compatibility", title: "Context", description: "Legacy notes",
                        urgent: false, important: true, createdAt: time, updatedAt: time)
        let encoder = JSONEncoder()
        var object = try #require(JSONSerialization.jsonObject(with: encoder.encode(task)) as? [String: Any])
        let original = ##"{"schemaVersion":1,"source":"# Context\nשלום","future":{"keep":true}}"##
        object["richContent"] = original
        let decoded = try JSONDecoder().decode(Task.self, from: JSONSerialization.data(withJSONObject: object))
        let exported = try #require(JSONSerialization.jsonObject(with: encoder.encode(decoded)) as? [String: Any])
        #expect(exported["richContent"] as? String == original)
        #expect(decoded.description == "Legacy notes")
    }
}
