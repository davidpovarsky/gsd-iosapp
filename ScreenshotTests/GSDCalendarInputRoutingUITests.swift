import Foundation
import XCTest

/// A separately labelled input-routing measurement over the unchanged application.
/// Completion hittability is observed here; the original strict test remains unchanged.
@MainActor
final class GSDCalendarInputRoutingUITests: XCTestCase {
    private enum Failure: Error { case condition(String) }
    private let hebrew = false
    private let family = "phone"
    private var artifacts = URL(fileURLWithPath: "/")
    private var receipt: [String: Any] = [:]
    private var taskID = ""
    private var taskTitle = ""

    func testOriginalCalendarInputRoutingDiagnostic() throws {
        continueAfterFailure = false
        try configureRouting()
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }
        do {
            app.launch()
            try openWorkspace(app)
            try tapMode("timeline", in: app)
            let calendar = element("task-workspace.timeline.display-mode", in: app)
                .buttons["Calendar"].firstMatch
            try reveal(calendar, in: app)
            if !calendar.isSelected { calendar.tap() }
            try require(calendar.isSelected &&
                        element("task-workspace.calendar.grid", in: app).waitForExistence(timeout: 10),
                        "The original Calendar presentation must appear.")
            // The cloned task's date is preserved even if the diagnostic crosses midnight.
            // This original navigation action selects that first (and only) scheduled task.
            try tapButton("task-workspace.calendar.first-task", in: app)
            try require(element("task-workspace.timeline.detail.\(taskID)", in: app)
                .waitForExistence(timeout: 10), "The original same-ID inspector must appear.")

            let initial = try captureRouting("routing-before-debugger", in: app)
            try validateUniqueTaskControl(initial)
            let routing = try routingCheckpoint("routing-ready", controls: initial)
            try require(routing["debuggerAttempted"] as? Bool == true &&
                        routing["debuggerDetached"] as? Bool == true &&
                        routing["ownedAppResumed"] as? Bool == true,
                        "The bounded debugger operation must finish and detach before any input.")
            let afterDebugger = try captureRouting("routing-after-debugger", in: app)
            try validateUniqueTaskControl(afterDebugger)
            let beforeProbe = try routingCheckpoint("routing-before-probe", controls: afterDebugger)
            try require(beforeProbe["canonicalStateUnchanged"] as? Bool == true,
                        "The original task/outbox must be unchanged after read-only routing inspection.")

            let permitsProbe = routing["physicalProbeAuthorized"] as? Bool == true
            if permitsProbe {
                try require(routing["routingOutcome"] as? String == "opaque" &&
                            ProcessInfo.processInfo.environment["GSD_INPUT_ROUTING_ALLOW_ONE_PROBE"] == "1",
                            "A physical probe requires the explicit opaque-routing allocation.")
                let current = try captureRouting("routing-before-physical-probe", in: app)
                try validateUniqueTaskControl(current)
                let completion = app.buttons["task-workspace.complete.\(taskID)"]
                let frame = completion.frame
                let viewport = visibleViewport(in: app).insetBy(dx: 2, dy: 4)
                let detail = element("task-workspace.timeline.detail.\(taskID)", in: app)
                try require(app.state == .runningForeground &&
                            completion.exists && completion.isEnabled && !frame.isEmpty &&
                            viewport.contains(frame) && detail.frame.contains(frame) &&
                            completion.label == "Complete task",
                            "The current unique completion target must be enabled and visibly contained.")
                // This explicitly labelled physical-input measurement is not the strict
                // Button.isHittable gate and can never establish Calendar acceptance.
                let screenPoint = CGPoint(x: frame.midX, y: frame.midY)
                let offset = CGVector(dx: screenPoint.x - app.frame.minX,
                                      dy: screenPoint.y - app.frame.minY)
                receipt["physicalProbe"] = [
                    "kind": "single_physical_completion_center_probe",
                    "at": Date().timeIntervalSince1970,
                    "taskID": taskID,
                    "identifier": completion.identifier,
                    "frame": rect(frame),
                    "screenPoint": ["x": screenPoint.x, "y": screenPoint.y],
                    "appOriginOffset": ["dx": offset.dx, "dy": offset.dy],
                    "nativeHittableBefore": completion.isHittable,
                    "tapReturned": false
                ] as [String: Any]
                try persist()
                app.coordinate(withNormalizedOffset: .zero).withOffset(offset).tap()
                var action = receipt["physicalProbe"] as? [String: Any] ?? [:]
                action["tapReturned"] = true
                action["returnedAt"] = Date().timeIntervalSince1970
                receipt["physicalProbe"] = action
                let updated = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "label == 'Reopen task'"), object: completion)
                receipt["nativeCompletionLabelChanged"] =
                    XCTWaiter.wait(for: [updated], timeout: 10) == .completed
                _ = try captureRouting("routing-after-physical-probe", in: app)
            } else {
                receipt["physicalProbeSkipped"] = true
                _ = try captureRouting("routing-without-physical-probe", in: app)
            }

            let final = try routingCheckpoint("routing-final")
            guard let outcome = final["canonicalOutcome"] as? String else {
                throw Failure.condition("The final original SQLite classification is missing.")
            }
            try require(["unchanged", "canonical_completion"].contains(outcome),
                        "Unexpected task or outbox changes must fail the diagnostic.")
            if !permitsProbe {
                try require(outcome == "unchanged", "A read-only routing inspection must not mutate tasks.")
            }
            receipt["canonicalOutcome"] = outcome
            receipt["collectionComplete"] = true
            receipt["calendarAcceptanceEstablished"] = false
            receipt["strictDiagnosticAcceptance"] = false
            receipt["passed"] = true
            receipt["finishedAt"] = Date().timeIntervalSince1970
            try persist()
        } catch {
            try? capture(app, "failure-calendar-input-routing")
            receipt["failure"] = String(describing: error)
            try persist()
            XCTFail("Calendar input-routing collection failed: \(error)")
        }
    }


    func testOriginalDateSwitchInputRoutingDiagnostic() throws {
        continueAfterFailure = false
        try configureRouting()
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }
        do {
            app.launch()
            try openWorkspace(app)
            try tapMode("table", in: app)
            let action = app.buttons["task-workspace.date.\(taskID)"]
            try reveal(action, in: app)
            action.tap()
            let row = app.switches["task-workspace.date.toggle"]
            try require(row.waitForExistence(timeout: 10), "The original date editor must appear.")
            let native = row.switches.firstMatch
            try require(native.waitForExistence(timeout: 10) && native.value as? String == "0",
                        "The actual original switch must begin off.")
            func state(_ name: String) throws -> [String: Any] {
                let frame = native.frame
                let result: [String: Any] = [
                    "appForeground": app.state == .runningForeground,
                    "appFrame": rect(app.frame),
                    "rowFrame": rect(row.frame),
                    "rowValue": row.value as? String ?? "<missing>",
                    "nativeValue": native.value as? String ?? "<missing>",
                    "nativeCount": row.switches.count,
                    "rowCount": app.switches.matching(identifier: "task-workspace.date.toggle").count,
                    "controls": [[
                        "role": "date-switch", "globalCount": 1, "scopedCount": 1,
                        "global": [controlState(native, viewport: app.frame, inspector: row.frame)]
                    ]]
                ]
                try require(row.switches.count == 1 &&
                            app.switches.matching(identifier: "task-workspace.date.toggle").count == 1 &&
                            native.exists && native.isEnabled && !frame.isEmpty &&
                            row.frame.contains(frame) && app.frame.contains(frame) &&
                            app.state == .runningForeground,
                            "The original unique switch must be enabled and visibly contained.")
                receipt[name] = result
                try persist()
                try capture(app, name)
                return result
            }
            let before = try state("date-routing-before-debugger")
            let routing = try routingCheckpoint("routing-ready", controls: before)
            try require(routing["debuggerAttempted"] as? Bool == true &&
                        routing["debuggerDetached"] as? Bool == true &&
                        routing["ownedAppResumed"] as? Bool == true,
                        "The bounded read-only debugger must detach and resume.")
            let current = try state("date-routing-after-debugger")
            let unchanged = try routingCheckpoint("routing-before-probe", controls: current)
            try require(unchanged["canonicalStateUnchanged"] as? Bool == true,
                        "Read-only inspection cannot change the original task database.")
            if routing["physicalProbeAuthorized"] as? Bool == true {
                try require(routing["routingOutcome"] as? String == "opaque" &&
                            ProcessInfo.processInfo.environment["GSD_INPUT_ROUTING_ALLOW_ONE_PROBE"] == "1" &&
                            native.value as? String == "0",
                            "One measured physical probe requires explicit allocation and an unchanged off state.")
                let frame = native.frame
                receipt["physicalProbe"] = [
                    "kind": "single_original_date_switch_center_probe",
                    "taskID": taskID, "frame": rect(frame),
                    "nativeHittableBefore": native.isHittable, "at": Date().timeIntervalSince1970
                ]
                try persist()
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: frame.midX - app.frame.minX,
                                         dy: frame.midY - app.frame.minY)).tap()
                let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: native)
                receipt["nativeDateSwitchChanged"] = XCTWaiter.wait(for: [changed], timeout: 5) == .completed
                _ = try state("date-routing-after-physical-probe")
            }
            let final = try routingCheckpoint("routing-final")
            try require(final["canonicalOutcome"] as? String == "unchanged",
                        "The unsaved date editor probe cannot write canonical task or outbox data.")
            receipt["collectionComplete"] = true
            receipt["calendarAcceptanceEstablished"] = false
            receipt["strictDiagnosticAcceptance"] = false
            receipt["passed"] = true
            try persist()
        } catch {
            try? capture(app, "failure-date-input-routing")
            receipt["failure"] = String(describing: error)
            try persist()
            XCTFail("Date input-routing collection failed: \(error)")
        }
    }

    private func configureRouting() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["GSD_INPUT_ROUTING_OWNED_CLONE"] == "1",
              let appSource = env["GSD_INPUT_ROUTING_APP_SOURCE"],
              appSource == "a03c91e6600d9b04a9185f1a843984e9583a742a",
              let runnerSource = env["GSD_INPUT_ROUTING_RUNNER_SOURCE"],
              runnerSource.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
              let simulator = env["GSD_INPUT_ROUTING_SIMULATOR_UDID"],
              UUID(uuidString: simulator) != nil,
              let origin = env["GSD_INPUT_ROUTING_CLONE_ORIGIN"],
              UUID(uuidString: origin) != nil, simulator != origin,
              let id = env["GSD_INPUT_ROUTING_TASK_ID"],
              id.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil,
              let title = env["GSD_INPUT_ROUTING_TASK_TITLE"], !title.isEmpty,
              let root = env["GSD_INPUT_ROUTING_ARTIFACTS"], root.hasPrefix("/") else {
            throw Failure.condition("Missing exact App/runner, owned clone, canonical task or artifacts.")
        }
        taskID = id
        taskTitle = title
        artifacts = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent("calendar-routing-phone-en", isDirectory: true)
        try require(!FileManager.default.fileExists(atPath: artifacts.path),
                    "Routing evidence must have a new private directory.")
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: false)
        receipt = [
            "schemaVersion": 1, "scope": "original_app_input_routing_diagnostic",
            "appSourceSHA": appSource, "runnerSourceSHA": runnerSource,
            "simulator": simulator, "cloneOrigin": origin,
            "tasks": [["id": id, "title": title]],
            "language": "en", "deviceFamily": "phone",
            "calendarAcceptanceEstablished": false, "strictDiagnosticAcceptance": false,
            "collectionComplete": false, "passed": false,
            "demoSeed": false, "inMemoryStore": false, "personalAccount": false,
            "taskCreationDuringDiagnostic": false, "taskMutationRoute": "original_ui_only",
            "startedAt": Date().timeIntervalSince1970
        ]
        try persist()
    }

    private func captureRouting(_ name: String, in app: XCUIApplication) throws -> [String: Any] {
        let detailID = "task-workspace.timeline.detail.\(taskID)"
        let inspectors = app.descendants(matching: .any)
            .matching(identifier: detailID).allElementsBoundByIndex
        let detail = inspectors.first
        let detailFrame = detail?.exists == true ? detail!.frame : .zero
        let viewport = visibleViewport(in: app).insetBy(dx: 2, dy: 4)
        let roles = [
            ("completion", "task-workspace.complete.\(taskID)"),
            ("title", "task-workspace.open.\(taskID)"),
            ("due", "task-workspace.timeline.due.\(taskID)"),
            ("close", "task-workspace.timeline.close-actions")
        ]
        let controls: [[String: Any]] = roles.map { entry in
            let (role, identifier) = entry
            let global = app.buttons.matching(identifier: identifier).allElementsBoundByIndex
            let scoped = detail?.exists == true
                ? detail!.buttons.matching(identifier: identifier).allElementsBoundByIndex : []
            return [
                "role": role, "identifier": identifier,
                "globalCount": global.count, "scopedCount": scoped.count,
                "global": global.map { controlState($0, viewport: viewport, inspector: detailFrame) },
                "scoped": scoped.map { controlState($0, viewport: viewport, inspector: detailFrame) }
            ]
        }
        let state: [String: Any] = [
            "at": Date().timeIntervalSince1970, "taskID": taskID,
            "appForeground": app.state == .runningForeground,
            "inspectorIdentifier": detailID, "inspectorCount": inspectors.count,
            "inspectorFrame": rect(detailFrame), "appFrame": rect(app.frame),
            "effectiveViewport": rect(viewport),
            "windows": app.windows.allElementsBoundByIndex.map {
                ["exists": $0.exists, "frame": rect($0.frame)] as [String: Any]
            },
            "tabBars": app.tabBars.allElementsBoundByIndex.map {
                ["exists": $0.exists, "frame": rect($0.frame)] as [String: Any]
            },
            "controls": controls
        ]
        receipt[name] = state
        try persist()
        try capture(app, name)
        return state
    }

    private func controlState(_ control: XCUIElement, viewport: CGRect,
                              inspector: CGRect) -> [String: Any] {
        let exists = control.exists
        let frame = exists ? control.frame : .zero
        return [
            "exists": exists, "enabled": exists && control.isEnabled,
            "hittable": exists && control.isHittable,
            "frame": rect(frame), "label": exists ? control.label : "<missing>",
            "nonemptyFrame": !frame.isEmpty,
            "insideEffectiveViewport": viewport.contains(frame),
            "insideInspector": inspector.contains(frame),
            "at": Date().timeIntervalSince1970
        ]
    }

    private func validateUniqueTaskControl(_ state: [String: Any]) throws {
        try require(state["appForeground"] as? Bool == true,
                    "The original App must remain foreground before any diagnostic input.")
        try require(state["inspectorCount"] as? Int == 1,
                    "There must be one inspector for the canonical task.")
        let controls = state["controls"] as? [[String: Any]] ?? []
        try require(controls.count == 4, "The four separately scoped native controls are required.")
        for control in controls {
            try require(control["globalCount"] as? Int == 1 &&
                        control["scopedCount"] as? Int == 1,
                        "Each native identifier must be unique globally and inside the same inspector.")
            let global = (control["global"] as? [[String: Any]])?.first ?? [:]
            let scoped = (control["scoped"] as? [[String: Any]])?.first ?? [:]
            try require(global["exists"] as? Bool == true && scoped["exists"] as? Bool == true &&
                        NSDictionary(dictionary: global["frame"] as? [String: Any] ?? [:])
                            .isEqual(to: scoped["frame"] as? [String: Any] ?? [:]),
                        "Global and same-ID native queries must identify the same rendered control.")
            if control["role"] as? String == "completion" {
                try require(global["enabled"] as? Bool == true &&
                            global["nonemptyFrame"] as? Bool == true &&
                            global["insideEffectiveViewport"] as? Bool == true &&
                            global["insideInspector"] as? Bool == true &&
                            global["label"] as? String == "Complete task",
                            "The current canonical completion target must be enabled and visible.")
            }
            if control["role"] as? String == "title" {
                try require(global["label"] as? String == taskTitle,
                            "The selected control must retain the original canonical title.")
            }
        }
    }

    private func routingCheckpoint(_ phase: String, controls: [String: Any]? = nil) throws -> [String: Any] {
        let nonce = UUID().uuidString
        var request: [String: Any] = [
            "schemaVersion": 1, "phase": phase, "nonce": nonce,
            "appSourceSHA": receipt["appSourceSHA"]!,
            "runnerSourceSHA": receipt["runnerSourceSHA"]!,
            "simulator": receipt["simulator"]!,
            "cloneOrigin": receipt["cloneOrigin"]!,
            "taskIDs": [taskID], "at": Date().timeIntervalSince1970
        ]
        if let controls { request["controls"] = controls }
        let path = artifacts.appendingPathComponent("routing-\(phase).request.json")
        let acknowledgment = artifacts.appendingPathComponent("routing-\(phase).ack.json")
        try require(!FileManager.default.fileExists(atPath: path.path) &&
                    !FileManager.default.fileExists(atPath: acknowledgment.path),
                    "Every routing handshake must have a fresh nonce and path.")
        try JSONSerialization.data(withJSONObject: request, options: [.prettyPrinted, .sortedKeys])
            .write(to: path, options: .atomic)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: acknowledgment.path)
        }, object: nil)
        try require(XCTWaiter.wait(for: [ready], timeout: 90) == .completed,
                    "The original read-only observer/debugger handshake must finish within its bound.")
        let value = try JSONSerialization.jsonObject(with: Data(contentsOf: acknowledgment))
        guard let ack = value as? [String: Any] else {
            throw Failure.condition("Invalid routing acknowledgment.")
        }
        try require(ack["phase"] as? String == phase && ack["nonce"] as? String == nonce &&
                    ack["simulator"] as? String == receipt["simulator"] as? String &&
                    ack["appSourceSHA"] as? String == receipt["appSourceSHA"] as? String &&
                    ack["runnerSourceSHA"] as? String == receipt["runnerSourceSHA"] as? String &&
                    ack["taskIDs"] as? [String] == [taskID] &&
                    ack["verified"] as? Bool == true && ack["sqlWrites"] as? Int == 0,
                    "The acknowledgment must bind the actual clone, App, runner, task and nonce.")
        receipt["checkpoint-\(phase)"] = ack
        try persist()
        return ack
    }

    private func rect(_ frame: CGRect) -> [String: Double] {
        ["x": Double(frame.minX), "y": Double(frame.minY), "width": Double(frame.width), "height": Double(frame.height)]
    }

    private func persist() throws {
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            .write(to: artifacts.appendingPathComponent("calendar-input-routing.json"), options: .atomic)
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
