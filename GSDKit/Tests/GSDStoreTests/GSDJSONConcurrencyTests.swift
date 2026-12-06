import Foundation
import Testing
import GSDModel
@testable import GSDStore

struct GSDJSONConcurrencyTests {
    @Test func concurrentEncodingIsDeterministicAndSorted() async throws {
        let entry = TimeEntry(
            id: "entry-1",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_000_600),
            notes: "Deterministic JSON test"
        )
        let baseline = try GSDJSON.encoder.encode([entry])
        let baselineString = try #require(String(data: baseline, encoding: .utf8))
        let keys = ["\"endedAt\"", "\"id\"", "\"notes\"", "\"startedAt\""]
        var lastIdx = baselineString.startIndex
        for key in keys {
            let range = try #require(baselineString.range(of: key))
            #expect(range.lowerBound >= lastIdx)
            lastIdx = range.lowerBound
        }

        try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<64 {
                group.addTask {
                    var last = Data()
                    for _ in 0..<50 {
                        let encoded = try GSDJSON.encoder.encode([entry])
                        let decoded = try GSDJSON.decoder.decode([TimeEntry].self, from: encoded)
                        #expect(decoded == [entry])
                        last = encoded
                    }
                    return last
                }
            }
            for try await encoded in group {
                #expect(encoded == baseline)
            }
        }
    }
}
