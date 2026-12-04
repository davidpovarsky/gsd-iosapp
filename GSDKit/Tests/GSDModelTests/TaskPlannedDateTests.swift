import Foundation
import Testing
@testable import GSDModel

struct TaskPlannedDateTests {
    enum Codec: String, CaseIterable, Sendable { case iso8601, milliseconds }
    enum Presence: String, CaseIterable, Sendable { case missing, clear, value }

    private let stamp = Date(timeIntervalSince1970: 1_700_000_000.125)
    private let planned = Date(timeIntervalSince1970: 1_797_004_800.125)
    private let rich = #"{"version":1,"parts":[{"text":"שלום é 👩🏽‍💻"}]}"#

    private func task(id: String = "planned-task") -> GSDModel.Task {
        GSDModel.Task(
            id: id, title: "תכנון é 👩🏽‍💻", description: "original notes\nשורה",
            urgent: false, important: true, createdAt: stamp, updatedAt: stamp,
            dueDate: planned.addingTimeInterval(90), recurrence: .weekly,
            tags: ["עברית", "é"], subtasks: [Subtask(id: "child", title: "keep", completed: true)],
            dependencies: ["dependency"], parentTaskId: "root", notifyBefore: 60,
            notificationEnabled: true, notificationSent: true, lastNotificationAt: stamp,
            snoozedUntil: stamp.addingTimeInterval(60), estimatedMinutes: 20, timeSpent: 5,
            timeEntries: [TimeEntry(id: "entry", startedAt: stamp, endedAt: stamp.addingTimeInterval(300))],
            focusDate: "2026-12-04", focusRank: 2, richContent: rich
        )
    }

    private func formatter() -> ISO8601DateFormatter {
        let result = ISO8601DateFormatter()
        result.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return result
    }

    private func encoded(_ task: GSDModel.Task, codec: Codec) throws -> [String: Any] {
        if codec == .iso8601 {
            let data = try TaskExport.encode(TaskExport(tasks: [task], exportedAt: stamp))
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try #require((object["tasks"] as? [[String: Any]])?.first)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try #require(JSONSerialization.jsonObject(with: encoder.encode(task)) as? [String: Any])
    }

    private func decoded(_ object: [String: Any], codec: Codec) throws -> GSDModel.Task {
        if codec == .iso8601 {
            let envelope: [String: Any] = [
                "version": TaskExport.currentVersion, "exportedAt": formatter().string(from: stamp),
                "tasks": [object]
            ]
            return try #require(TaskExport.decode(JSONSerialization.data(withJSONObject: envelope)).tasks.first)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(GSDModel.Task.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func input(_ presence: Presence, codec: Codec) throws -> [String: Any] {
        var object = try encoded(task(), codec: codec)
        switch presence {
        case .missing: object.removeValue(forKey: "plannedDate")
        case .clear: object["plannedDate"] = NSNull()
        case .value:
            object["plannedDate"] = codec == .iso8601
                ? formatter().string(from: planned) as Any
                : planned.timeIntervalSince1970 * 1_000 as Any
        }
        return object
    }

    private func expectField(_ object: [String: Any], presence: Presence, codec: Codec) {
        switch presence {
        case .missing:
            #expect(!object.keys.contains("plannedDate"))
        case .clear:
            #expect(object["plannedDate"] is NSNull)
        case .value:
            if codec == .iso8601 {
                #expect(object["plannedDate"] as? String == formatter().string(from: planned))
            } else {
                #expect(object["plannedDate"] as? Double == planned.timeIntervalSince1970 * 1_000)
            }
        }
    }

    // These cases use only the preexisting API and remain unchanged after implementation.
    @Test(arguments: Codec.allCases, Presence.allCases)
    func originalTaskRoundTripRetainsPlannedField(codec: Codec, presence: Presence) throws {
        let original = try input(presence, codec: codec)
        let decodedTask = try decoded(original, codec: codec)
        let output = try encoded(decodedTask, codec: codec)
        expectField(output, presence: presence, codec: codec)
        var oldInput = original
        var oldOutput = output
        oldInput.removeValue(forKey: "plannedDate")
        oldOutput.removeValue(forKey: "plannedDate")
        #expect(NSDictionary(dictionary: oldOutput) == NSDictionary(dictionary: oldInput))
        #expect(Array(try #require(output["richContent"] as? String).utf8) == Array(rich.utf8))
    }

    @Test(arguments: Presence.allCases)
    func originalImportExportRetainsAllLifecycleFields(presence: Presence) throws {
        let original = try input(presence, codec: .iso8601)
        var archived = original
        archived["id"] = "archived-planned"
        archived["archivedAt"] = formatter().string(from: stamp)
        var deleted = original
        deleted["id"] = "deleted-planned"
        deleted["deletedAt"] = formatter().string(from: stamp)
        let data = try JSONSerialization.data(withJSONObject: [
            "version": TaskExport.currentVersion, "exportedAt": formatter().string(from: stamp),
            "tasks": [original], "archivedTasks": [archived], "deletedTasks": [deleted]
        ])
        let imported = try TaskImporter.replace(from: data)
        #expect(imported.skipped == 0)
        #expect(imported.tasks.count == 1)
        #expect(imported.archivedTasks?.count == 1)
        #expect(imported.deletedTasks?.count == 1)
        let output = try TaskExport.encode(TaskExport(
            tasks: imported.tasks, exportedAt: stamp,
            archivedTasks: imported.archivedTasks, deletedTasks: imported.deletedTasks
        ))
        let object = try #require(JSONSerialization.jsonObject(with: output) as? [String: Any])
        for key in ["tasks", "archivedTasks", "deletedTasks"] {
            let row = try #require((object[key] as? [[String: Any]])?.first)
            expectField(row, presence: presence, codec: .iso8601)
            #expect(Array(try #require(row["richContent"] as? String).utf8) == Array(rich.utf8))
            #expect(row["dueDate"] as? String == original["dueDate"] as? String)
        }
    }
}


// Candidate-only API and lifecycle semantics. The original-interface cases above stay frozen.
extension TaskPlannedDateTests {
    @Test(arguments: Codec.allCases, Presence.allCases)
    func publicPresenceDistinguishesUnreadClearAndValue(codec: Codec, presence: Presence) throws {
        let decodedTask = try decoded(input(presence, codec: codec), codec: codec)
        #expect(decodedTask.hasReadPlannedDate == (presence != .missing))
        #expect(decodedTask.plannedDate == (presence == .value ? planned : nil))
        #expect(EditorMerge.untouched(decodedTask, defaultReminder: 60).hasReadPlannedDate == decodedTask.hasReadPlannedDate)
        var cleared = task()
        #expect(!cleared.hasReadPlannedDate)
        let unread = cleared
        cleared.plannedDate = nil
        #expect(cleared.hasReadPlannedDate)
        #expect(cleared.plannedDate == nil)
        #expect(cleared != unread)
        let roundTrip = try decoded(encoded(cleared, codec: codec), codec: codec)
        #expect(roundTrip.hasReadPlannedDate)
        #expect(roundTrip == cleared)
        let initialized = GSDModel.Task(
            id: "init", title: "known", urgent: false, important: true,
            createdAt: stamp, updatedAt: stamp, plannedDate: planned
        )
        #expect(initialized.hasReadPlannedDate)
        #expect(initialized.plannedDate == planned)
    }

    @Test(arguments: Codec.allCases)
    func wrongTypedPlannedDatesFailAtTheOuterBoundary(codec: Codec) throws {
        let invalidValues: [Any] = codec == .iso8601
            ? [123, true, [], ["value": "2026-12-11"], "not-a-date"]
            : ["2026-12-11T16:00:00.125Z", true, [], ["value": 123]]
        for invalid in invalidValues {
            var object = try input(.missing, codec: codec)
            object["plannedDate"] = invalid
            #expect(throws: DecodingError.self) { try decoded(object, codec: codec) }
        }
    }

    @Test
    func validPlanningInstantsDoNotImposeDueDateOrHorizonRules() throws {
        let dates = [
            Date(timeIntervalSince1970: -315_619_200.25),
            Date(timeIntervalSince1970: 0.125),
            planned, planned.addingTimeInterval(0.00049),
            Date(timeIntervalSince1970: 253_402_300_799)
        ]
        for date in dates {
            var current = task()
            current.dueDate = stamp
            current.plannedDate = date
            try TaskValidator.validate(current)
            let restored = try decoded(encoded(current, codec: .iso8601), codec: .iso8601)
            #expect(restored.hasReadPlannedDate)
            #expect(abs(try #require(restored.plannedDate).timeIntervalSince(date)) < 0.001)
            #expect(restored.dueDate == stamp)
            #expect(restored.snoozedUntil == current.snoozedUntil)
            #expect(restored.timeEntries == current.timeEntries)
        }
    }

    @Test
    func invalidPlanningInstantsHaveTypedErrorAfterExistingValidation() throws {
        for interval in [
            Double.nan, Double.infinity, -Double.infinity,
            Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude,
            253_402_300_800
        ] {
            var current = task()
            current.plannedDate = Date(timeIntervalSince1970: interval)
            #expect(throws: ValidationError.plannedDateInvalid) { try TaskValidator.validate(current) }
            current.title = ""
            #expect(throws: ValidationError.titleLength) { try TaskValidator.validate(current) }
            current.title = "valid"
            current.estimatedMinutes = FieldLimits.estimatedMinutesRange.upperBound + 1
            #expect(throws: ValidationError.estimateOutOfRange) { try TaskValidator.validate(current) }
        }
        let error: any Error = ValidationError.plannedDateInvalid
        #expect(!ValidationError.plannedDateInvalid.message.isEmpty)
        #expect(error.localizedDescription == ValidationError.plannedDateInvalid.message)
    }

    @Test
    func importerSkipsWrongTypedPlanningWithoutLosingValidRows() throws {
        let valid = try input(.value, codec: .iso8601)
        var invalid = valid
        invalid["id"] = "invalid-planned"
        invalid["plannedDate"] = ["unexpected": 1]
        var legacy = try input(.missing, codec: .iso8601)
        legacy["id"] = "legacy"
        let data = try JSONSerialization.data(withJSONObject: [
            "version": TaskExport.currentVersion, "exportedAt": formatter().string(from: stamp),
            "tasks": [valid, invalid, legacy]
        ])
        let imported = try TaskImporter.replace(from: data)
        #expect(imported.skipped == 1)
        #expect(imported.tasks.map(\.id) == ["planned-task", "legacy"])
        #expect(imported.tasks[0].hasReadPlannedDate)
        #expect(imported.tasks[0].plannedDate == planned)
        #expect(!imported.tasks[1].hasReadPlannedDate)
        #expect(imported.tasks.allSatisfy { Array(($0.richContent ?? "").utf8) == Array(rich.utf8) })
    }

    enum EditScenario: CaseIterable, Sendable {
        case unreadEdited, unchangedKnown, clear, value, unreadToClear, legacyEdited
    }

    @Test(arguments: EditScenario.allCases)
    func editorUsesPresenceAndPreservesUnrelatedCurrentFields(scenario: EditScenario) throws {
        var original = task()
        if scenario != .unreadEdited && scenario != .unreadToClear {
            original.plannedDate = planned
        }
        var edited = original
        var current = original
        current.plannedDate = planned.addingTimeInterval(300)
        current.completed = true
        current.completedAt = stamp.addingTimeInterval(20)
        current.timeSpent = 99
        current.description = "new current text"
        current.richContent = #"{"parts":[{"text":"current é"}],"version":1}"#
        current.dueDate = planned.addingTimeInterval(400)
        current.notifyBefore = 30
        var expected = current
        switch scenario {
        case .unreadEdited, .unchangedKnown: break
        case .clear, .unreadToClear:
            edited.plannedDate = nil
            expected.plannedDate = nil
        case .value:
            edited.plannedDate = planned.addingTimeInterval(600)
            expected.plannedDate = edited.plannedDate
        case .legacyEdited:
            edited = try decoded(input(.missing, codec: .iso8601), codec: .iso8601)
        }
        edited.title = "authored title"
        expected.title = edited.title
        let merged = EditorMerge.merge(current: current, original: original, edited: edited)
        #expect(merged == expected)
        #expect(Array(try #require(merged.richContent).utf8) == Array(try #require(current.richContent).utf8))
    }

    @Test(arguments: Presence.allCases)
    func editorTidyUpDoesNotInventOrClearPlanning(presence: Presence) throws {
        let original = try decoded(input(presence, codec: .iso8601), codec: .iso8601)
        let tidy = EditorMerge.untouched(original, defaultReminder: 60)
        #expect(tidy.plannedDate == original.plannedDate)
        #expect(tidy.hasReadPlannedDate == original.hasReadPlannedDate)
        var current = original
        current.plannedDate = planned.addingTimeInterval(500)
        let merged = EditorMerge.merge(current: current, original: tidy, edited: tidy)
        #expect(merged == current)
    }

    @Test(arguments: Presence.allCases, [RecurrenceType.daily, .weekly, .monthly])
    func recurringInstancesCarryPlanningPresenceAndOriginalLineage(presence: Presence, recurrence: RecurrenceType) throws {
        var parent = try decoded(input(presence, codec: .iso8601), codec: .iso8601)
        parent.recurrence = recurrence
        parent.completed = true
        parent.completedAt = stamp
        let original = parent
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Hebron"))
        let next = try #require(RecurrenceEngine.spawnNext(
            from: parent, now: stamp.addingTimeInterval(5), newID: "next",
            calendar: calendar, subtaskID: { "new-child" }
        ))
        #expect(parent == original)
        #expect(next.hasReadPlannedDate == (presence != .missing))
        #expect(next.plannedDate == RecurrenceEngine.advance(parent.plannedDate, by: recurrence, calendar: calendar))
        #expect(next.dueDate == RecurrenceEngine.advance(parent.dueDate, by: recurrence, calendar: calendar))
        #expect(next.id == "next")
        #expect(next.parentTaskId == "root")
        #expect(next.createdAt == stamp.addingTimeInterval(5))
        #expect(next.updatedAt == next.createdAt)
        #expect(next.title == parent.title)
        #expect(next.description == parent.description)
        #expect(Array(try #require(next.richContent).utf8) == Array(rich.utf8))
        #expect(next.tags == parent.tags)
        #expect(next.dependencies == parent.dependencies)
        #expect(next.subtasks == [Subtask(id: "new-child", title: "keep", completed: false)])
        #expect(!next.completed && next.completedAt == nil)
        #expect(next.timeEntries.isEmpty && next.timeSpent == nil)
        #expect(next.savedAt == nil && next.focusDate == nil && next.focusRank == nil)
    }

    enum CalendarBoundary: CaseIterable, Sendable { case leapMonthEnd, daylightSaving }

    @Test(arguments: CalendarBoundary.allCases)
    func planningUsesTheOriginalCalendarAcrossMonthEndAndDST(boundary: CalendarBoundary) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let components = boundary == .leapMonthEnd
            ? DateComponents(year: 2028, month: 1, day: 31, hour: 12)
            : DateComponents(year: 2026, month: 3, day: 7, hour: 12)
        let date = try #require(calendar.date(from: components))
        var parent = task()
        parent.plannedDate = date
        parent.recurrence = boundary == .leapMonthEnd ? .monthly : .daily
        let next = try #require(RecurrenceEngine.spawnNext(
            from: parent, now: stamp, newID: "next-calendar", calendar: calendar, subtaskID: { "child-next" }
        ))
        let nextDate = try #require(next.plannedDate)
        #expect(nextDate == RecurrenceEngine.advance(date, by: parent.recurrence, calendar: calendar))
        #expect(calendar.component(.hour, from: nextDate) == 12)
        if boundary == .leapMonthEnd {
            #expect(calendar.component(.month, from: nextDate) == 2)
            #expect(calendar.component(.day, from: nextDate) == 29)
        } else {
            #expect(calendar.component(.day, from: nextDate) == 8)
            #expect(nextDate.timeIntervalSince(date) == 23 * 60 * 60)
        }
    }

    @Test
    func nonrecurringPlanningDoesNotAllocateSuccessorChildren() {
        var parent = task()
        parent.plannedDate = planned
        parent.recurrence = .none
        let original = parent
        var allocations = 0
        let result = RecurrenceEngine.spawnNext(
            from: parent, now: stamp, newID: "unused", calendar: Calendar(identifier: .gregorian),
            subtaskID: { allocations += 1; return "unused-child" }
        )
        #expect(result == nil)
        #expect(allocations == 0)
        #expect(parent == original)
    }
}
