import Foundation
import Testing
@testable import GSDModel

struct PlannedDateSentinelTests {
    private func formatter() -> ISO8601DateFormatter {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return value
    }

    @Test(arguments: [-0.0001, 0.0, 0.0001])
    func refusesOnlyDatesWhoseOriginalCodecEmitsPocketBaseEmptySentinel(_ fraction: Double) throws {
        let codec = formatter()
        let zero = try #require(codec.date(from: "0001-01-01T00:00:00.000Z"))
        let date = zero.addingTimeInterval(fraction)
        #expect(codec.string(from: date) == "0001-01-01T00:00:00.000Z")
        #expect(!TaskExport.isRepresentablePlannedDate(date))
        var task = Task(id: "sentinel", title: "Preserve planning", urgent: false, important: false,
                        createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                        updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
        task.plannedDate = date
        #expect(throws: ValidationError.plannedDateInvalid) { try TaskValidator.validate(task) }
    }

    @Test(arguments: [
        "0001-01-01T00:00:00.001Z",
        "0001-01-02T00:00:00.000Z",
        "0001-12-31T23:59:59.999Z",
        "2026-12-05T21:00:00.125Z"
    ])
    func keepsOriginalRepresentableDatesIncludingAdjacentMillisecond(_ encoded: String) throws {
        let codec = formatter()
        let date = try #require(codec.date(from: encoded))
        #expect(codec.string(from: date) == encoded)
        #expect(TaskExport.isRepresentablePlannedDate(date))
        var task = Task(id: "neighbor", title: "Retain timestamp", urgent: false, important: false,
                        createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                        updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
        task.plannedDate = date
        try TaskValidator.validate(task)
    }
}

extension PlannedDateSentinelTests {
    @Test(arguments: [-0.0001, 0.0, 0.0001])
    func refusesNumericLibrarySentinelBeforeOrAfterOriginalStorageNormalization(_ fraction: Double) throws {
        let date = Date(timeIntervalSince1970: -62_135_596_800).addingTimeInterval(fraction)
        let codec = formatter()
        let encoded = codec.string(from: date)
        // Foundation's historical calendar differs from the server's proleptic calendar.
        // Both existing outbound representations must remain safe without rewriting either.
        #expect(encoded == "0001-01-03T00:00:00.000Z")
        let normalized = try #require(codec.date(from: encoded))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let rawNumber = try JSONDecoder().decode(Double.self, from: encoder.encode(date))
        let storedNumber = try JSONDecoder().decode(Double.self, from: encoder.encode(normalized))
        if fraction <= 0 { #expect(rawNumber.rounded(.towardZero) == -62_135_596_800_000) }
        #expect(storedNumber == -62_135_596_800_000)
        #expect(!TaskExport.isRepresentablePlannedDate(date))
    }

    @Test(arguments: [-0.001, 0.001])
    func preservesNumericLibraryMillisecondsOnEitherSideOfTheSentinel(_ delta: Double) throws {
        let date = Date(timeIntervalSince1970: -62_135_596_800).addingTimeInterval(delta)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let number = try JSONDecoder().decode(Double.self, from: encoder.encode(date))
        #expect(number == -62_135_596_800_000 + (delta < 0 ? -1 : 1))
        #expect(TaskExport.isRepresentablePlannedDate(date))
    }
}
