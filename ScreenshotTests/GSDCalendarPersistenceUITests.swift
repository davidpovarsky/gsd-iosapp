import Foundation
import UIKit
import XCTest

/// New Calendar entry points, ordinary on-disk tasks and real native interaction.
/// The separate controller only reads the owned simulator's original SQLite store.
@MainActor
final class GSDCalendarPersistenceUITests: XCTestCase {
    private enum Failure: Error { case condition(String) }
    private struct TaskIdentity {
        let id: String
        let title: String
        var json: [String: String] { ["id": id, "title": title] }
    }

    private var hebrew = false
    private var family = ""
    private var artifacts = URL(fileURLWithPath: "/")
    private var receipt: [String: Any] = [:]
    private var checks: [String] = []
    private var tasks: [TaskIdentity] = []

    func testCalendarLiveTaskActionsAndPreferencesSurviveColdRelaunch() throws {
        continueAfterFailure = false
        try configure()
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = [
            "-AppleLanguages", hebrew ? "(he)" : "(en)",
            "-AppleLocale", hebrew ? "he_IL" : "en_US"
        ]
        defer { app.terminate() }
        do {
            try exercise(app)
            receipt["passed"] = true
            try persist()
        } catch {
            try? capture(app, "failure-calendar-native-state")
            receipt["failure"] = String(describing: error)
            try persist()
            XCTFail("Calendar acceptance failed: \(error)")
        }
    }


    /// Input delivery diagnostic only; a passing diagnostic is not Calendar acceptance.
    func testDateSwitchInputDiagnosticCancelsWithoutWriting() throws {
        continueAfterFailure = false
        try configure()
        try require(family == "phone" && !hebrew, "This bounded diagnostic uses a fresh English phone.")
        receipt["scope"] = "date_switch_input_diagnostic_cancel_without_write"
        receipt["calendarAcceptanceEstablished"] = false
        receipt["diagnosticComplete"] = false
        receipt["diagnosticActions"] = []
        try persist()
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }
        do {
            app.launch()
            try openWorkspace(app)
            try tapMode("table", in: app)
            let title = "Date control diagnostic \(String(UUID().uuidString.prefix(8)))"
            tasks = [try createTask(title, in: app)]
            receipt["tasks"] = tasks.map(\.json)
            try persist()
            let baseline = try diagnosticCheckpoint("control-baseline")
            try checked("ordinaryTaskBaselineCapturedBeforeDateInteraction")

            let action = app.buttons["task-workspace.date.\(tasks[0].id)"]
            try reveal(action, in: app)
            action.tap()
            let row = app.switches["task-workspace.date.toggle"].firstMatch
            try require(row.waitForExistence(timeout: 10), "The original shared date sheet must appear.")
            let native = row.switches.firstMatch
            try require(native.waitForExistence(timeout: 5), "The original native switch must exist.")
            let rowFrame = row.frame
            let nativeFrame = native.frame
            let settled = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true AND value == '0'"),
                object: native)
            try require(XCTWaiter.wait(for: [settled], timeout: 10) == .completed &&
                        row.frame == rowFrame && native.frame == nativeFrame &&
                        row.isEnabled && row.isHittable && !nativeFrame.isEmpty &&
                        rowFrame.contains(nativeFrame) && app.frame.contains(nativeFrame),
                        "The enabled switch must remain in the same visible frame across the settling check.")
            let initial = try captureDateControl("control-before-native-tap", in: app)
            try require(initial["rowValue"] as? String == "0" &&
                        initial["nativeValue"] as? String == "0" &&
                        initial["pickerExists"] as? Bool == false,
                        "The UI-created task must start without a date or picker.")

            try recordDiagnosticAction("native_switch_tap")
            native.tap()
            let tapExpectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == '1'"),
                object: app.switches["task-workspace.date.toggle"].firstMatch.switches.firstMatch)
            receipt["nativeTapWaitCompleted"] = XCTWaiter.wait(for: [tapExpectation], timeout: 5) == .completed
            let afterTap = try captureDateControl("control-after-native-tap", in: app)
            let tapChanged = dateControlIsOn(afterTap)
            receipt["nativeTapChanged"] = tapChanged
            if tapChanged {
                receipt["diagnosticClassification"] = "native_tap_changed"
            } else if dateControlIsOff(afterTap) {
                // One real user gesture classifies input delivery; it never substitutes for acceptance.
                let current = app.switches["task-workspace.date.toggle"].firstMatch.switches.firstMatch
                try require(current.exists && current.isEnabled && current.isHittable &&
                            !current.frame.isEmpty && app.frame.contains(current.frame),
                            "The same actual native switch must be available for the single thumb drag.")
                try capture(app, "control-before-thumb-drag")
                try recordDiagnosticAction("single_native_thumb_drag")
                current.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
                    .press(forDuration: 0.1,
                           thenDragTo: current.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
                let dragExpectation = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "value == '1'"),
                    object: app.switches["task-workspace.date.toggle"].firstMatch.switches.firstMatch)
                receipt["thumbDragWaitCompleted"] = XCTWaiter.wait(for: [dragExpectation], timeout: 5) == .completed
                let afterDrag = try captureDateControl("control-after-thumb-drag", in: app)
                receipt["thumbDragChanged"] = dateControlIsOn(afterDrag)
                receipt["diagnosticClassification"] = dateControlIsOn(afterDrag)
                    ? "native_tap_unchanged_drag_changed"
                    : (dateControlIsOff(afterDrag) ? "native_tap_and_drag_unchanged" : "inconsistent_control_state")
            } else {
                receipt["diagnosticClassification"] = "inconsistent_control_state"
                receipt["thumbDragSkippedReason"] = "The fresh outer/native values and picker disagree."
            }
            try persist()
            try checked("singleNativeTapAndConditionalThumbDragClassified")

            try tapButton("task-workspace.date.cancel", in: app)
            try require(row.waitForNonExistence(timeout: 10), "Cancel must close the real date sheet.")
            try require(app.buttons["task-workspace.open.\(tasks[0].id)"].exists,
                        "Cancel must return to the same canonical task.")
            let cancelled = try diagnosticCheckpoint("control-cancelled")
            try sameDatabase(baseline, cancelled)
            try checked("cancelPreservesCompleteCanonicalDatabaseAndOutbox")
            try capture(app, "control-after-cancel")
            receipt["diagnosticComplete"] = true
            receipt["finishedAt"] = Date().timeIntervalSince1970
            receipt["passed"] = true
            try persist()
        } catch {
            try? capture(app, "failure-date-control-diagnostic")
            receipt["failure"] = String(describing: error)
            try persist()
            XCTFail("Date control diagnostic failed: \(error)")
        }
    }

    private func dateControlIsOn(_ state: [String: Any]) -> Bool {
        state["rowValue"] as? String == "1" && state["nativeValue"] as? String == "1" &&
        state["pickerExists"] as? Bool == true
    }

    private func dateControlIsOff(_ state: [String: Any]) -> Bool {
        state["rowValue"] as? String == "0" && state["nativeValue"] as? String == "0" &&
        state["pickerExists"] as? Bool == false
    }

    private func recordDiagnosticAction(_ action: String) throws {
        var actions = receipt["diagnosticActions"] as? [[String: Any]] ?? []
        actions.append(["kind": action, "at": Date().timeIntervalSince1970])
        receipt["diagnosticActions"] = actions
        try persist()
    }

    private func captureDateControl(_ name: String, in app: XCUIApplication) throws -> [String: Any] {
        // Re-query the full live hierarchy after each action instead of retaining a value snapshot.
        let row = app.switches["task-workspace.date.toggle"].firstMatch
        let native = row.switches.firstMatch
        let state: [String: Any] = [
            "at": Date().timeIntervalSince1970,
            "rowExists": row.exists, "rowValue": row.exists ? (row.value as? String ?? "<non-string>") : "<missing>",
            "nativeExists": native.exists,
            "nativeValue": native.exists ? (native.value as? String ?? "<non-string>") : "<missing>",
            "rowEnabled": row.exists && row.isEnabled, "rowHittable": row.exists && row.isHittable,
            "nativeEnabled": native.exists && native.isEnabled, "nativeHittable": native.exists && native.isHittable,
            "rowFrame": NSCoder.string(for: row.exists ? row.frame : .zero),
            "nativeFrame": NSCoder.string(for: native.exists ? native.frame : .zero),
            "pickerExists": element("task-workspace.date.picker", in: app).exists,
            "tableSelected": app.buttons["task-workspace.tab.table"].isSelected
        ]
        receipt[name] = state
        try persist()
        try capture(app, name)
        return state
    }

    private func diagnosticCheckpoint(_ phase: String) throws -> [String: Any] {
        try require(tasks.count == 1, "The diagnostic requires exactly one UI-created canonical task.")
        let nonce = UUID().uuidString
        let request = artifacts.appendingPathComponent("database-\(phase).request.json")
        let acknowledgment = artifacts.appendingPathComponent("database-\(phase).ack.json")
        try require(!FileManager.default.fileExists(atPath: request.path) &&
                    !FileManager.default.fileExists(atPath: acknowledgment.path), "Diagnostic checkpoints must be fresh.")
        let payload: [String: Any] = [
            "schemaVersion": 1, "phase": phase, "nonce": nonce, "diagnosticOnly": true,
            "sourceSHA": receipt["sourceSHA"]!, "simulator": receipt["simulator"]!,
            "taskIDs": tasks.map(\.id), "tasks": tasks.map(\.json),
            "tables": ["tasks", "syncQueue", "deletedTasks", "archivedTasks"], "readOnlyRequired": true
        ]
        try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            .write(to: request, options: .atomic)
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline && !FileManager.default.fileExists(atPath: acknowledgment.path) {
            Thread.sleep(forTimeInterval: 0.2)
        }
        try require(FileManager.default.fileExists(atPath: acknowledgment.path),
                    "The original read-only SQLite observer must acknowledge the diagnostic checkpoint.")
        guard let ack = try JSONSerialization.jsonObject(with: Data(contentsOf: acknowledgment)) as? [String: Any] else {
            throw Failure.condition("Invalid diagnostic checkpoint acknowledgment.")
        }
        try validateAcknowledgment(ack, phase: phase, nonce: nonce)
        receipt["checkpoint-\(phase)"] = ack
        try persist()
        return ack
    }


    // MARK: - Completion control diagnostic

    /// Measures native readiness before one original completion action; not Calendar acceptance.
    func testCalendarCompletionControlDiagnosticUsesOriginalTask() throws {
        continueAfterFailure = false
        try configure()
        try require(family == "phone" && !hebrew, "This bounded diagnostic uses a fresh English phone.")
        receipt["scope"] = "calendar_completion_control_diagnostic_original_store"
        receipt["calendarAcceptanceEstablished"] = false
        receipt["diagnosticComplete"] = false
        receipt["diagnosticActions"] = []
        try persist()
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }
        do {
            app.launch()
            try openWorkspace(app)
            try tapMode("table", in: app)
            tasks = [try createTask("Calendar completion B \(String(UUID().uuidString.prefix(8)))", in: app)]
            receipt["tasks"] = tasks.map(\.json)
            try persist()
            let task = tasks[0]
            try changeDatePresence(true, action: app.buttons["task-workspace.date.\(task.id)"],
                                   save: true, in: app)
            let baseline = try diagnosticCheckpoint("completion-baseline")
            try require(taskState(task.id, in: baseline)["dueDatePresent"] as? Bool == true &&
                        taskState(task.id, in: baseline)["completed"] as? Bool == false,
                        "The original SQLite baseline must contain the same incomplete dated task.")
            try checked("ordinaryTaskAndDueBaselineCaptured")
            try enterCalendar(app)
            try selectTask(task, in: app)

            let initial = try captureCompletionControl("completion-before-readiness", task: task, in: app)
            try require(initial["globalQueryCount"] as? Int == 1 &&
                        initial["inspectorQueryCount"] as? Int == 1 &&
                        initial["scopedQueryCount"] as? Int == 1,
                        "The actual global and same-ID inspector queries must each resolve one completion control.")
            // Use the same global query as the full workflow after recording both scopes.
            let completion = app.buttons["task-workspace.complete.\(task.id)"]
            let ready = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true"),
                object: completion)
            receipt["completionReadinessWaitCompleted"] = XCTWaiter.wait(for: [ready], timeout: 5) == .completed
            let settled = try captureCompletionControl("completion-after-readiness", task: task, in: app)
            try checked("nativeCompletionReadinessMeasured")
            let controls = settled["globalControls"] as? [[String: Any]] ?? []
            let scoped = settled["scopedControls"] as? [[String: Any]] ?? []
            let measured = controls.first ?? [:]
            let scopedControl = scoped.first ?? [:]
            try require(receipt["completionReadinessWaitCompleted"] as? Bool == true &&
                        settled["globalQueryCount"] as? Int == 1 &&
                        settled["inspectorQueryCount"] as? Int == 1 &&
                        settled["scopedQueryCount"] as? Int == 1 &&
                        measured["exists"] as? Bool == true && measured["enabled"] as? Bool == true &&
                        measured["hittable"] as? Bool == true && measured["nonemptyFrame"] as? Bool == true &&
                        measured["insideEffectiveViewport"] as? Bool == true &&
                        measured["insideInspector"] as? Bool == true &&
                        scopedControl["frame"] as? String == measured["frame"] as? String &&
                        scopedControl["label"] as? String == measured["label"] as? String,
                        "The measured original native completion readiness must pass before any tap.")
            try require(completion.label == "Complete task",
                        "The same original native action must initially offer completion.")
            try recordDiagnosticAction("native_completion_button_tap")
            completion.tap()
            let changed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == 'Reopen task'"), object: completion)
            let changedInTime = XCTWaiter.wait(for: [changed], timeout: 10) == .completed
            receipt["completionChangedWaitCompleted"] = changedInTime
            _ = try captureCompletionControl("completion-after-native-tap", task: task, in: app)
            try require(changedInTime, "The original completion action must publish the same task's completed state.")
            let completed = try diagnosticCheckpoint("completion-completed")
            try require(taskState(task.id, in: completed)["completed"] as? Bool == true,
                        "The actual original task row and update outbox must confirm completion.")
            try checked("nativeCompletionTapPublishesCanonicalState")
            receipt["diagnosticComplete"] = true
            receipt["finishedAt"] = Date().timeIntervalSince1970
            receipt["passed"] = true
            try persist()
        } catch {
            try? capture(app, "failure-calendar-completion-diagnostic")
            receipt["failure"] = String(describing: error)
            try persist()
            XCTFail("Calendar completion diagnostic failed: \(error)")
        }
    }

    private func captureCompletionControl(_ name: String, task: TaskIdentity,
                                          in app: XCUIApplication) throws -> [String: Any] {
        let identifier = "task-workspace.complete.\(task.id)"
        let inspectorID = "task-workspace.timeline.detail.\(task.id)"
        let global = app.buttons.matching(identifier: identifier).allElementsBoundByIndex
        let inspectors = app.descendants(matching: .any).matching(identifier: inspectorID).allElementsBoundByIndex
        let inspector = inspectors.first
        let inspectorFrame = inspector?.exists == true ? inspector!.frame : .zero
        let scoped = inspector?.exists == true
            ? inspector!.buttons.matching(identifier: identifier).allElementsBoundByIndex : []
        let viewport = visibleViewport(in: app)
        let effective = viewport.insetBy(dx: 2, dy: 4)
        let state: [String: Any] = [
            "at": Date().timeIntervalSince1970,
            "taskID": task.id, "targetIdentifier": identifier, "inspectorIdentifier": inspectorID,
            "chosenActionQuery": "global_app_buttons_identifier",
            "globalQueryCount": global.count, "inspectorQueryCount": inspectors.count,
            "scopedQueryCount": scoped.count,
            "appFrame": NSCoder.string(for: app.frame),
            "visibleViewport": NSCoder.string(for: viewport),
            "effectiveViewport": NSCoder.string(for: effective),
            "inspectorFrame": NSCoder.string(for: inspectorFrame),
            "tabBars": app.tabBars.allElementsBoundByIndex.map {
                ["exists": $0.exists, "frame": NSCoder.string(for: $0.frame),
                 "intersectsApp": $0.frame.intersects(app.frame)] as [String: Any]
            },
            "globalControls": global.map {
                completionControlState($0, viewport: effective, inspector: inspectorFrame)
            },
            "scopedControls": scoped.map {
                completionControlState($0, viewport: effective, inspector: inspectorFrame)
            }
        ]
        receipt[name] = state
        try persist()
        try capture(app, name)
        return state
    }

    private func completionControlState(_ control: XCUIElement, viewport: CGRect,
                                        inspector: CGRect) -> [String: Any] {
        let exists = control.exists
        let frame = exists ? control.frame : .zero
        return [
            "at": Date().timeIntervalSince1970,
            "identifier": control.identifier, "exists": exists,
            "enabled": exists && control.isEnabled, "hittable": exists && control.isHittable,
            "label": exists ? control.label : "<missing>",
            "frame": NSCoder.string(for: frame), "nonemptyFrame": !frame.isEmpty,
            "insideEffectiveViewport": viewport.contains(frame),
            "insideInspector": inspector.contains(frame)
        ]
    }

    private func configure() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["GSD_SYSTEM_SURFACE_FRESH_SIMULATOR"] == "1",
              let source = environment["GSD_SYSTEM_SURFACE_APP_SOURCE"],
              source.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
              let simulator = environment["GSD_SYSTEM_SURFACE_SIMULATOR_UDID"],
              UUID(uuidString: simulator) != nil,
              let root = environment["GSD_SYSTEM_SURFACE_ARTIFACTS"], root.hasPrefix("/"),
              let language = environment["GSD_TEST_LANGUAGE"], ["en", "he"].contains(language),
              let requestedFamily = environment["GSD_CALENDAR_DEVICE_FAMILY"],
              ["phone", "tablet"].contains(requestedFamily) else {
            throw Failure.condition("Missing owned simulator, exact source, language, family or artifacts.")
        }
        family = requestedFamily
        hebrew = language == "he"
        let actualFamily = UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "phone"
        try require(actualFamily == family, "The actual device must match the requested family.")
        if let actual = environment["SIMULATOR_UDID"] {
            try require(actual.caseInsensitiveCompare(simulator) == .orderedSame,
                        "The test runner must use the declared owned simulator.")
        }
        try prepareEvidence(root: root, source: source, simulator: simulator, language: language)
        XCUIDevice.shared.orientation = family == "tablet" ? .landscapeLeft : .portrait
    }

    private func prepareEvidence(root: String, source: String, simulator: String, language: String) throws {
        artifacts = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent("calendar-\(family)-\(language)", isDirectory: true)
        try require(!FileManager.default.fileExists(atPath: artifacts.path),
                    "Each configuration requires a new append-only evidence directory.")
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        receipt = [
            "schemaVersion": 1, "sourceSHA": source, "simulator": simulator,
            "language": language, "deviceFamily": family,
            "scope": "new_calendar_ordinary_tasks_native_actions_and_cold_relaunch",
            "demoSeed": false, "inMemoryStore": false, "personalAccount": false,
            "taskMutationRoute": "original_ui_actions", "plannedDateClaim": false,
            "timeZone": TimeZone.current.identifier, "systemVersion": UIDevice.current.systemVersion,
            "startedAt": Date().timeIntervalSince1970, "passed": false
        ]
        try persist()
    }

    private func exercise(_ app: XCUIApplication) throws {
        app.launch()
        try openWorkspace(app)
        try createOrdinaryTasks(app)
        let seeded = try checkpoint("seeded")
        try checked("ordinaryTasksAndDueDatesPersisted")
        try enterCalendar(app)
        try verifyMonthAndAgenda(app)
        try capture(app, "01-month-real-agenda")
        try cancelThenClearDueDate(app, seeded: seeded)
        try completeCalendarTask(app)
        let committed = try checkpoint("completed")
        try checked("calendarActionsWriteCanonicalTasksAndOutbox")
        let selectedDay = try exercisePresentation(app)
        let presentation = try checkpoint("presentation")
        try sameDatabase(committed, presentation)
        try checked("calendarNavigationDoesNotWriteTasks")
        try capture(app, "04-week-empty-day-before-relaunch")
        try coldRelaunch(app)
        try openWorkspace(app)
        try tapMode("timeline", in: app)
        try verifyRetainedCalendar(selectedDay: selectedDay, in: app)
        let reopened = try checkpoint("reopened")
        try sameDatabase(committed, reopened)
        try checked("calendarPreferencesAndCanonicalWritesSurviveColdRelaunch")
        try capture(app, "05-calendar-after-cold-relaunch")
        try verifyReopenedCanonicalTasks(app)
        receipt["finishedAt"] = Date().timeIntervalSince1970
    }

    private func createOrdinaryTasks(_ app: XCUIApplication) throws {
        try tapMode("table", in: app)
        let token = String(UUID().uuidString.prefix(8))
        for letter in ["A", "B", "C"] {
            let title = hebrew ? "בדיקת לוח שנה \(letter) \(token)" : "Calendar acceptance \(letter) \(token)"
            let task = try createTask(title, in: app)
            tasks.append(task)
            receipt["tasks"] = tasks.map(\.json)
            try persist()
            try changeDatePresence(true, action: app.buttons["task-workspace.date.\(task.id)"],
                                   save: true, in: app)
        }
        try require(Set(tasks.map(\.id)).count == 3, "Three distinct canonical task IDs are required.")
        receipt["tasks"] = tasks.map(\.json)
        try persist()
    }

    private func createTask(_ title: String, in app: XCUIApplication) throws -> TaskIdentity {
        try tapButton("task-workspace.create", in: app)
        let field = app.textFields["editor-title"]
        try require(field.waitForExistence(timeout: 10) && field.isHittable,
                    "The canonical create editor must be available.")
        field.tap()
        field.typeText(title)
        try tapButton("editor-save", in: app)
        try require(field.waitForNonExistence(timeout: 10), "The original editor save must finish.")
        let matches = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-workspace.open.' AND label == %@", title))
        try require(matches.firstMatch.waitForExistence(timeout: 15),
                    "The actual saved task must appear in the canonical table.")
        let identifiers = Set(matches.allElementsBoundByIndex.map(\.identifier))
        try require(identifiers.count == 1, "The title must resolve to one real task ID.")
        guard let identifier = identifiers.first else { throw Failure.condition("Missing task ID.") }
        let id = String(identifier.dropFirst("task-workspace.open.".count))
        try require(!id.isEmpty, "The original task ID must not be empty.")
        return TaskIdentity(id: id, title: title)
    }

    private func openWorkspace(_ app: XCUIApplication) throws {
        let skip = app.buttons[hebrew ? "דילוג" : "Skip"]
        if skip.waitForExistence(timeout: 3) {
            try require(skip.isHittable, "The normal onboarding action must be touchable.")
            skip.tap()
            try require(skip.waitForNonExistence(timeout: 10), "Normal onboarding must finish.")
        }
        let tab = app.tabBars.buttons[hebrew ? "מרחב משימות" : "Workspace"]
        let sidebar = element("gsd.sidebar.workspace", in: app)
        let entry = tab.exists ? tab : sidebar
        try require(entry.waitForExistence(timeout: 25) && entry.isHittable,
                    "The ordinary Workspace entry must be available.")
        entry.tap()
        try require(element("task-workspace", in: app).waitForExistence(timeout: 15),
                    "The original shared workspace must open.")
        let frame = app.frame
        try require(family == "tablet" ? frame.width > frame.height : frame.height > frame.width,
                    "Actual app geometry must match tablet landscape or phone portrait.")
        receipt["appFrame"] = NSCoder.string(for: frame)
    }

    private func enterCalendar(_ app: XCUIApplication) throws {
        try tapMode("timeline", in: app)
        let choice = planningChoice(calendar: true, in: app)
        try reveal(choice, in: app)
        if !choice.isSelected { choice.tap() }
        try require(choice.isSelected, "The actual Calendar segment must be selected.")
        try require(element("task-workspace.calendar.grid", in: app).waitForExistence(timeout: 10),
                    "The real Calendar grid must appear.")
        try tapButton("task-workspace.calendar.today", in: app)
    }

    private func verifyMonthAndAgenda(_ app: XCUIApplication) throws {
        try selectRange(week: false, in: app)
        let selected = try selectedDay(in: app)
        let day = element(selected, in: app)
        try require(!day.label.isEmpty && !String(describing: day.value ?? "").isEmpty,
                    "A real calendar day must expose its date and task count.")
        try require(day.frame.height >= 44, "Calendar days must have a usable native touch height.")
        receipt["initialSelectedDay"] = selected
        for task in tasks {
            let row = app.buttons["task-workspace.calendar.task.\(task.id)"]
            try reveal(row, in: app)
            try require(row.label.contains(task.title), "Each agenda row must retain its canonical task title.")
        }
        try checked("monthShowsSameCanonicalTaskIDs")
    }

    private func cancelThenClearDueDate(_ app: XCUIApplication, seeded: [String: Any]) throws {
        let task = tasks[0]
        try selectTask(task, in: app)
        let action = app.buttons["task-workspace.timeline.due.\(task.id)"]
        try changeDatePresence(false, action: action, save: false, in: app)
        let cancelled = try checkpoint("date-cancelled")
        try sameDatabase(seeded, cancelled)
        try checked("calendarDateCancelDoesNotWrite")
        try changeDatePresence(false, action: action, save: true, in: app)
        let cleared = try checkpoint("date-cleared")
        try require(taskState(task.id, in: cleared)["dueDatePresent"] as? Bool == false,
                    "The actual SQLite row must have no due date after Calendar Save.")
        try require(app.buttons["task-workspace.calendar.task.\(task.id)"].waitForNonExistence(timeout: 10),
                    "The cleared task must leave today's scheduled agenda.")
        try closeTaskActions(task, in: app)
        for remaining in tasks.dropFirst() {
            try reveal(app.buttons["task-workspace.calendar.task.\(remaining.id)"], in: app)
        }
        try checked("calendarDateSaveUpdatesLiveAgenda")
        try capture(app, "02-agenda-after-date-save")
        try tapMode("table", in: app)
        try verifyCanonicalNoDate(task, in: app)
        try enterCalendar(app)
    }

    private func completeCalendarTask(_ app: XCUIApplication) throws {
        let task = tasks[1]
        try selectTask(task, in: app)
        let completion = app.buttons["task-workspace.complete.\(task.id)"]
        try reveal(completion, in: app)
        try require(completion.label == (hebrew ? "השלמת משימה" : "Complete task"),
                    "The Calendar inspector must initially expose the original Complete action.")
        completion.tap()
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "label == %@", hebrew ? "פתיחת המשימה מחדש" : "Reopen task"), object: completion)
        try require(XCTWaiter.wait(for: [settled], timeout: 10) == .completed,
                    "The original completion action must publish the canonical completed state.")
        try closeTaskActions(task, in: app)
        let agenda = app.buttons["task-workspace.calendar.task.\(task.id)"]
        try reveal(agenda, in: app)
        try require(agenda.label.contains(hebrew ? "הושלמה" : "Completed"),
                    "The Calendar agenda must expose the updated completion status accessibly.")
        try capture(app, "03-live-calendar-completion")
    }

    private func selectTask(_ task: TaskIdentity, in app: XCUIApplication) throws {
        let row = app.buttons["task-workspace.calendar.task.\(task.id)"]
        try reveal(row, in: app)
        row.tap()
        try require(element("task-workspace.timeline.detail.\(task.id)", in: app)
            .waitForExistence(timeout: 10), "Calendar selection must open the same-ID task inspector.")
        try require(app.buttons["task-workspace.open.\(task.id)"].exists,
                    "The Calendar inspector must retain the canonical task-editor action.")
    }

    private func closeTaskActions(_ task: TaskIdentity, in app: XCUIApplication) throws {
        let detail = element("task-workspace.timeline.detail.\(task.id)", in: app)
        try require(detail.waitForExistence(timeout: 10),
                    "The same-ID Calendar task inspector must exist before closing it.")
        try tapButton("task-workspace.timeline.close-actions", in: app)
        try require(detail.waitForNonExistence(timeout: 10),
                    "The Calendar task inspector must close before checking the agenda.")
    }

    private func changeDatePresence(_ wanted: Bool, action: XCUIElement,
                                    save: Bool, in app: XCUIApplication) throws {
        try reveal(action, in: app)
        action.tap()
        let row = app.switches["task-workspace.date.toggle"].firstMatch
        try require(row.waitForExistence(timeout: 10), "The original shared date editor must open.")
        let native = row.switches.firstMatch
        try require(native.waitForExistence(timeout: 5),
                    "The original native switch must exist.")
        let before = wanted ? "0" : "1"
        let after = wanted ? "1" : "0"
        try require(native.value as? String == before, "The date must begin in the opposite state.")
        let rowFrame = row.frame
        let nativeFrame = native.frame
        let settled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true AND value == %@", before),
            object: native)
        try require(XCTWaiter.wait(for: [settled], timeout: 10) == .completed &&
                    row.frame == rowFrame && native.frame == nativeFrame &&
                    row.isEnabled && row.isHittable && !nativeFrame.isEmpty &&
                    rowFrame.contains(nativeFrame) && app.frame.contains(nativeFrame),
                    "The enabled switch must remain in the same visible frame across the settling check.")
        var interactions = receipt["dateInteractions"] as? [[String: Any]] ?? []
        let interaction = interactions.count + 1
        interactions.append([
            "index": interaction, "actionID": action.identifier, "wantedDate": wanted, "save": save,
            "touchTarget": "native_switch_tap", "rowFrame": NSCoder.string(for: rowFrame),
            "nativeFrame": NSCoder.string(for: nativeFrame), "nativeBefore": before
        ])
        receipt["dateInteractions"] = interactions
        try persist()
        try capture(app, "date-\(interaction)-before-toggle")
        native.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", after), object: native)
        try require(XCTWaiter.wait(for: [changed], timeout: 5) == .completed,
                    "The actual native date switch must change before Save or Cancel.")
        interactions[interaction - 1]["nativeAfter"] = native.value as? String
        receipt["dateInteractions"] = interactions
        try persist()
        try capture(app, "date-\(interaction)-after-toggle")
        if wanted {
            try require(element("task-workspace.date.picker", in: app).exists,
                        "Enabling a date must expose the original date picker.")
        }
        try tapButton(save ? "task-workspace.date.save" : "task-workspace.date.cancel", in: app)
        try require(row.waitForNonExistence(timeout: 10), "The original date sheet must finish.")
    }

    private func exercisePresentation(_ app: XCUIApplication) throws -> String {
        try selectRange(week: true, in: app)
        let today = try selectedDay(in: app)
        try tapButton("task-workspace.calendar.next", in: app)
        let next = try selectedDay(in: app)
        try require(next != today, "Next week must move the actual selected calendar day.")
        try tapButton("task-workspace.calendar.previous", in: app)
        try require(try selectedDay(in: app) == today, "Previous week must return to the same day.")
        try selectRange(week: false, in: app)
        let days = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-workspace.calendar.day.'")).allElementsBoundByIndex
        guard let empty = days.first(where: { $0.identifier != today && $0.isHittable }) else {
            throw Failure.condition("The month grid must offer a visible day outside the tasks' day.")
        }
        let identifier = empty.identifier
        empty.tap()
        try require(try selectedDay(in: app) == identifier, "A native day tap must change selection.")
        try requireEmptyAgenda(app)
        try selectRange(week: true, in: app)
        try require(try selectedDay(in: app) == identifier, "Week mode must retain the selected day.")
        try tapMode("table", in: app)
        try tapMode("timeline", in: app)
        try verifyRetainedCalendar(selectedDay: identifier, in: app)
        receipt["retainedSelectedDay"] = identifier
        try checked("monthWeekDayAndNavigationRetainSelection")
        return identifier
    }

    private func verifyRetainedCalendar(selectedDay: String, in app: XCUIApplication) throws {
        let calendar = planningChoice(calendar: true, in: app)
        try reveal(calendar, in: app)
        try require(calendar.isSelected, "Calendar mode must restore without selecting it again.")
        let week = rangeChoice(week: true, in: app)
        try reveal(week, in: app)
        try require(week.isSelected, "Week mode must restore without selecting it again.")
        try require(try self.selectedDay(in: app) == selectedDay, "The exact selected day must restore.")
        try requireEmptyAgenda(app)
    }

    private func selectedDay(in app: XCUIApplication) throws -> String {
        let grid = element("task-workspace.calendar.grid", in: app)
        try reveal(grid, in: app, requireWholeFrame: false)
        let selected = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-workspace.calendar.day.'")).allElementsBoundByIndex
            .filter(\.isSelected)
        try require(selected.count == 1, "The real Calendar must expose exactly one selected day.")
        guard let day = selected.first else { throw Failure.condition("Missing selected calendar day.") }
        let prefix = "task-workspace.calendar.day."
        try require(Double(day.identifier.dropFirst(prefix.count))?.isFinite == true,
                    "The selected day must expose its actual stable date identity.")
        return day.identifier
    }

    private func requireEmptyAgenda(_ app: XCUIApplication) throws {
        let empty = app.staticTexts[hebrew ? "אין משימות ביום זה" : "No tasks on this day"]
        try reveal(empty, in: app)
        try require(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-workspace.calendar.task.'")).count == 0,
                    "The selected empty day must not expose a stale task agenda.")
    }

    private func selectRange(week: Bool, in app: XCUIApplication) throws {
        let choice = rangeChoice(week: week, in: app)
        try reveal(choice, in: app)
        if !choice.isSelected { choice.tap() }
        try require(choice.isSelected, "The requested Calendar range must actually be selected.")
    }

    private func planningChoice(calendar: Bool, in app: XCUIApplication) -> XCUIElement {
        element("task-workspace.timeline.display-mode", in: app).buttons[
            calendar ? (hebrew ? "לוח שנה" : "Calendar") : (hebrew ? "ציר זמן" : "Timeline")].firstMatch
    }

    private func rangeChoice(week: Bool, in app: XCUIApplication) -> XCUIElement {
        element("task-workspace.calendar.range", in: app).buttons[
            week ? (hebrew ? "שבוע" : "Week") : (hebrew ? "חודש" : "Month")].firstMatch
    }

    private func verifyReopenedCanonicalTasks(_ app: XCUIApplication) throws {
        try tapMode("table", in: app)
        try verifyCanonicalNoDate(tasks[0], in: app)
        let completed = app.buttons["task-workspace.complete.\(tasks[1].id)"]
        try reveal(completed, in: app)
        try require(completed.label == (hebrew ? "פתיחת המשימה מחדש" : "Reopen task"),
                    "The same completed task must survive process-cold reopen in the canonical table.")
        let control = app.buttons["task-workspace.complete.\(tasks[2].id)"]
        try reveal(control, in: app)
        try require(control.label == (hebrew ? "השלמת משימה" : "Complete task"),
                    "The untouched control task must remain incomplete.")
        try checked("reopenedCanonicalEditorAndTableMatchCalendarWrites")
        try capture(app, "06-reopened-canonical-table")
    }

    private func verifyCanonicalNoDate(_ task: TaskIdentity, in app: XCUIApplication) throws {
        let date = app.buttons["task-workspace.date.\(task.id)"]
        try reveal(date, in: app)
        try require(date.label == (hebrew ? "קביעת תאריך" : "Set date"),
                    "The same canonical row must show that its due date was cleared.")
        try tapButton("task-workspace.open.\(task.id)", in: app)
        let title = app.textFields["editor-title"]
        try require(title.waitForExistence(timeout: 10) && title.value as? String == task.title,
                    "The canonical editor must reload the exact Calendar task identity.")
        let details = app.buttons[hebrew ? "הצגת כל הפרטים" : "Show all details"]
        if details.exists && details.isHittable { details.tap() }
        let toggle = app.switches[hebrew ? "יש תאריך יעד" : "Has due date"].firstMatch
        let form = element("task-editor", in: app)
        for _ in 0..<8 {
            if toggle.exists && toggle.isHittable { break }
            form.swipeUp()
        }
        try require(toggle.exists && toggle.value as? String == "0",
                    "The actual canonical editor must reload a nil due date.")
        try tapButton("editor-cancel", in: app)
        try require(title.waitForNonExistence(timeout: 10), "Read-only editor inspection must close via Cancel.")
    }

    private func checkpoint(_ phase: String) throws -> [String: Any] {
        let nonce = UUID().uuidString
        let request = artifacts.appendingPathComponent("database-\(phase).request.json")
        let acknowledgment = artifacts.appendingPathComponent("database-\(phase).ack.json")
        try require(!FileManager.default.fileExists(atPath: request.path) &&
                    !FileManager.default.fileExists(atPath: acknowledgment.path), "Checkpoint files must be fresh.")
        let payload: [String: Any] = [
            "schemaVersion": 1, "phase": phase, "nonce": nonce,
            "sourceSHA": receipt["sourceSHA"]!, "simulator": receipt["simulator"]!,
            "taskIDs": tasks.map(\.id).sorted(), "tasks": tasks.map(\.json),
            "dateTaskID": tasks[0].id, "completionTaskID": tasks[1].id, "controlTaskID": tasks[2].id,
            "tables": ["tasks", "syncQueue", "deletedTasks", "archivedTasks"], "readOnlyRequired": true
        ]
        try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            .write(to: request, options: .atomic)
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline && !FileManager.default.fileExists(atPath: acknowledgment.path) {
            Thread.sleep(forTimeInterval: 0.2)
        }
        try require(FileManager.default.fileExists(atPath: acknowledgment.path),
                    "The owned original SQLite reader must acknowledge each checkpoint within 60 seconds.")
        guard let ack = try JSONSerialization.jsonObject(with: Data(contentsOf: acknowledgment)) as? [String: Any] else {
            throw Failure.condition("Invalid checkpoint acknowledgment.")
        }
        try validateAcknowledgment(ack, phase: phase, nonce: nonce)
        receipt["checkpoint-\(phase)"] = ack
        try persist()
        return ack
    }

    private func validateAcknowledgment(_ ack: [String: Any], phase: String, nonce: String) throws {
        try require(ack["schemaVersion"] as? Int == 1 && ack["phase"] as? String == phase &&
                    ack["nonce"] as? String == nonce &&
                    ack["sourceSHA"] as? String == receipt["sourceSHA"] as? String &&
                    ack["simulator"] as? String == receipt["simulator"] as? String &&
                    ack["captureComplete"] as? Bool == true && ack["readOnly"] as? Bool == true &&
                    ack["transitionVerified"] as? Bool == true,
                    "The actual snapshot must bind the exact source, simulator, phase, nonce and transition.")
        try require(ack["taskIDs"] as? [String] == tasks.map(\.id).sorted(),
                    "The entire original tasks table must match the three UI-created IDs.")
        for key in ["schemaSHA256", "taskRowsSHA256", "outboxRowsSHA256", "otherTaskRowsSHA256"] {
            guard let digest = ack[key] as? String else { throw Failure.condition("Missing digest: \(key).") }
            try require(digest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
                        "Invalid actual SQLite snapshot digest.")
        }
    }

    private func taskState(_ id: String, in snapshot: [String: Any]) -> [String: Any] {
        (snapshot["taskStates"] as? [String: [String: Any]])?[id] ?? [:]
    }

    private func sameDatabase(_ lhs: [String: Any], _ rhs: [String: Any]) throws {
        for key in ["schemaSHA256", "taskRowsSHA256", "outboxRowsSHA256", "otherTaskRowsSHA256"] {
            try require(lhs[key] as? String == rhs[key] as? String,
                        "Presentation or Cancel must not alter complete canonical \(key).")
        }
    }

    private func coldRelaunch(_ app: XCUIApplication) throws {
        app.terminate()
        try require(app.wait(for: .notRunning, timeout: 10), "Cold reopen requires actual process termination.")
        app.launch()
    }

    private func tapMode(_ mode: String, in app: XCUIApplication) throws {
        let identifier = "task-workspace.tab.\(mode)"
        let button = app.buttons[identifier].firstMatch
        try require(button.waitForExistence(timeout: 10), "The original presentation choice must exist.")
        let strips = app.scrollViews.containing(.button, identifier: identifier)
            .allElementsBoundByIndex.filter { !$0.frame.isEmpty }
        guard let strip = strips.min(by: { $0.frame.height < $1.frame.height }) else {
            throw Failure.condition("The actual horizontal presentation strip is missing.")
        }
        for _ in 0..<4 {
            let viewport = strip.frame.intersection(app.frame)
            if !button.frame.isEmpty && viewport.contains(button.frame) { break }
            if button.frame.midX > viewport.midX { strip.swipeLeft() } else { strip.swipeRight() }
        }
        try require(!button.frame.isEmpty && strip.frame.intersection(app.frame).contains(button.frame) &&
                    button.isHittable, "The actual presentation choice must be visible before tapping.")
        button.tap()
    }

    private func reveal(_ target: XCUIElement, in app: XCUIApplication,
                        requireWholeFrame: Bool = true) throws {
        for _ in 0..<10 {
            let viewport = visibleViewport(in: app).insetBy(dx: 2, dy: 4)
            if target.exists && !target.frame.isEmpty {
                let visible = requireWholeFrame ? viewport.contains(target.frame) : viewport.intersects(target.frame)
                if visible && target.isHittable { return }
            }
            let timeline = element("task-workspace.timeline", in: app)
            let table = element("task-workspace.table", in: app)
            let container = timeline.exists ? timeline : table
            try require(container.exists, "A real task container is required for bounded native scrolling.")
            if target.exists && !target.frame.isEmpty && target.frame.midY < viewport.midY {
                container.swipeDown()
            } else {
                container.swipeUp()
            }
        }
        throw Failure.condition("The actual native control is not visible after bounded scrolling: \(target.identifier).")
    }

    private func visibleViewport(in app: XCUIApplication) -> CGRect {
        var viewport = app.frame
        for bar in app.tabBars.allElementsBoundByIndex where bar.frame.intersects(viewport) {
            viewport.size.height = max(0, min(viewport.maxY, bar.frame.minY) - viewport.minY)
        }
        return viewport
    }

    private func tapButton(_ id: String, in app: XCUIApplication) throws {
        let button = app.buttons[id].firstMatch
        try require(button.waitForExistence(timeout: 10) && button.isEnabled && button.isHittable,
                    "The original native action must be enabled and touchable: \(id).")
        button.tap()
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.condition(message) }
    }

    private func checked(_ name: String) throws {
        checks.append(name)
        receipt["checks"] = checks
        try persist()
    }

    private func persist() throws {
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            .write(to: artifacts.appendingPathComponent("calendar-persistence.json"), options: .atomic)
    }

    private func capture(_ app: XCUIApplication, _ name: String) throws {
        let png = artifacts.appendingPathComponent(name + ".png")
        let ax = artifacts.appendingPathComponent(name + ".accessibility.txt")
        try require(!FileManager.default.fileExists(atPath: png.path) &&
                    !FileManager.default.fileExists(atPath: ax.path), "Original captures must not be overwritten.")
        let shot = XCUIScreen.main.screenshot()
        try shot.pngRepresentation.write(to: png, options: .atomic)
        try app.debugDescription.write(to: ax, atomically: true, encoding: .utf8)
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
