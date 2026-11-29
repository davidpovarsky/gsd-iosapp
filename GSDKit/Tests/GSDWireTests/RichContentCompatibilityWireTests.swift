import Foundation
import Testing
import GSDModel
@testable import GSDWire

struct RichContentCompatibilityWireTests {
    @Test func richDocumentSurvivesRemoteRecordAndNativeBackup() throws {
        let document = ##"{"schemaVersion":1,"source":"# Plan","future":{"keep":true}}"##
        let wire: [String: Any] = ["task_id": "rich-wire", "title": "Plan",
                                    "description": "Readable fallback", "rich_content": document]
        let record = try JSONDecoder().decode(PocketBaseTaskRecord.self,
            from: JSONSerialization.data(withJSONObject: wire))
        let task = TaskWireMapper.toDomain(record, mergingInto: nil)
        let backup = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(task)) as? [String: Any])
        #expect(backup["richContent"] as? String == document)
        #expect(task.description == "Readable fallback")
    }
}
