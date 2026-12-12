import Foundation
import UIKit
import XCTest

#if targetEnvironment(macCatalyst)
/// Actual Catalyst window transitions through the existing isolated DemoWindow hook.
@MainActor
final class GSDWindowResizeNativeAcceptanceUITests: XCTestCase {
    private enum Failure: Error { case condition(String) }
    private struct Geometry {
        let window: CGRect
        let canvas: CGRect
        let controls: CGRect
        let minimap: CGRect
        let launcher: CGRect
        let tasks: Set<String>
    }
    private var hebrew = false
    private var artifacts = URL(fileURLWithPath: "/")
    private var receipt: [String: Any] = [:]
    private var observations: [[String: Any]] = []

    func testActualWindowResizePreservesFlowControlsAndEditorDraft() async throws {
        continueAfterFailure = false
        try prepare()
        do {
            for (style, launcher) in [
                ("floatingCapsule", "hanlin-launcher-floating"),
                ("toolbarCapsule", "hanlin-launcher-toolbar"),
                ("quickComposer", "hanlin-launcher-quick")
            ] {
                try await exercise(style: style, launcherID: launcher)
            }
            try require(observations.count == 3, "Every original launcher must complete the real window transitions.")
            receipt["passed"] = true
            receipt["finishedUTC"] = ISO8601DateFormatter().string(from: Date())
            try persist()
        } catch {
            receipt["failure"] = String(describing: error)
            try persist()
            throw error
        }
    }

    func testNewWindowCommandOpensFourDistinctWorkspaceWindows() async throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let source = try XCTUnwrap(environment["GSD_SYSTEM_SURFACE_APP_SOURCE"])
        try require(source.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
                    "An exact source commit is required for window acceptance.")
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = ["--demo-seed", "--demo-window", "1100x860",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }
        app.launch()

        var evidence: [[String: Any]] = []
        for count in 1...4 {
            if count > 1 {
                app.typeKey("n", modifierFlags: [.command, .shift])
            }
            var frames = [CGRect]()
            let deadline = ProcessInfo.processInfo.systemUptime + 20
            repeat {
                frames = app.windows.allElementsBoundByIndex.filter { window in
                    window.exists && window.frame.width >= 350 && window.frame.height > 500
                        && window.descendants(matching: .any)
                            .matching(identifier: "gsd.sidebar.workspace").firstMatch.exists
                }.map(\.frame)
                if Set(frames.map { NSCoder.string(for: $0) }).count == count { break }
                try await _Concurrency.Task.sleep(for: .milliseconds(200))
            } while ProcessInfo.processInfo.systemUptime < deadline
            evidence.append(["expectedWindows": count, "workspaceWindowFrames": frames.map(frame)])
            let observation = try JSONSerialization.data(withJSONObject: ["sourceSHA": source,
                "observations": evidence], options: [.prettyPrinted, .sortedKeys])
            let attachment = XCTAttachment(data: observation, uniformTypeIdentifier: "public.json")
            attachment.name = "native-window-geometry-\(count)"
            attachment.lifetime = .keepAlways
            add(attachment)
            try require(Set(frames.map { NSCoder.string(for: $0) }).count == count,
                        "Expected \(count) distinct OS window rectangles containing real Workspace navigation.")
        }
    }


    private func prepare() throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["GSD_SYSTEM_SURFACE_APP_SOURCE"],
              source.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
              let language = env["GSD_TEST_LANGUAGE"], ["en", "he"].contains(language),
              let runID = env["GSD_WINDOW_ACCEPTANCE_RUN_ID"], UUID(uuidString: runID) != nil else {
            throw Failure.condition("An exact source, explicit language and unique execution ID are required.")
        }
        hebrew = language == "he"
        artifacts = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsd-window-acceptance-" + runID + "-" + language, isDirectory: true)
        try require(!FileManager.default.fileExists(atPath: artifacts.path), "The runner evidence directory must be new.")
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        receipt = [
            "schemaVersion": 1, "sourceSHA": source, "language": language, "runID": runID,
            "platform": "macCatalyst", "scope": "actual_window_flow_geometry_and_editor_draft",
            "originalDemoIsolation": true, "diskPersistenceAcceptance": false,
            "personalAccountAcceptance": false, "iPadWindowAcceptance": false, "passed": false,
            "artifacts": artifacts.path
        ]
        try persist()
    }

    private func exercise(style: String, launcherID: String) async throws {
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = [
            "--demo-seed", "--demo-window", "1100x860",
            "-AppleLanguages", hebrew ? "(he)" : "(en)",
            "-AppleLocale", hebrew ? "he_IL" : "en_US",
            "-gsd.hanlin.launcherStyle", style
        ]
        defer { app.terminate() }
        do {
            app.launch()
            let initialWindow = try await stableWindow(app, width: 950...1250)
            let workspace = element(app, "gsd.sidebar.workspace")
            try require(workspace.waitForExistence(timeout: 20) && workspace.isHittable,
                        "The original regular Workspace navigation must be usable.")
            workspace.click()
            try require(element(app, "task-workspace.graph.canvas").waitForExistence(timeout: 10),
                        "The original Workspace must show its Flow presentation.")
            let initial = try await fittedGeometry(app, launcherID: launcherID)
            try capture(app, style + "-regular-initial", geometry: initial)

            let titleValue = (hebrew ? "טיוטת חלון " : "Window draft ") + style
            let descriptionValue = "Original editor\nResize proof: " + style
            app.typeKey("n", modifierFlags: .command)
            let title = app.textFields["editor-title"]
            try require(title.waitForExistence(timeout: 10) && title.isHittable,
                        "The original New Task command must open the canonical editor.")
            title.click()
            title.typeText(titleValue)
            let description = app.textFields["editor-description"]
            try require(description.exists && description.isHittable,
                        "The original description field must be usable.")
            description.click()
            description.typeText(descriptionValue)
            try verifyDraft(app, title: titleValue, description: descriptionValue, window: initialWindow)
            try capture(app, style + "-regular-draft")

            post("com.itorah.gsd.demo.window.compact")
            let compactWithDraft = try await stableWindow(app, width: 350...600)
            try verifyTransition(from: initialWindow, to: compactWithDraft, shrinking: true)
            try verifyDraft(app, title: titleValue, description: descriptionValue, window: compactWithDraft)
            try capture(app, style + "-compact-draft")

            post("com.itorah.gsd.demo.window.regular")
            let regularWithDraft = try await stableWindow(app, width: 950...1250)
            try verifyTransition(from: compactWithDraft, to: regularWithDraft, shrinking: false)
            try verifyDraft(app, title: titleValue, description: descriptionValue, window: regularWithDraft)
            try capture(app, style + "-regular-retained-draft")
            try cancelDraft(app)

            // The user remains on Flow after root replacement. No navigation is repeated.
            let afterDraft = try await fittedGeometry(app, launcherID: launcherID)
            try require(initial.tasks.intersection(afterDraft.tasks).count >= 3,
                        "Original task identities must remain after closing the retained draft.")
            try capture(app, style + "-regular-after-cancel", geometry: afterDraft)

            post("com.itorah.gsd.demo.window.compact")
            let compactWindow = try await stableWindow(app, width: 350...600)
            try verifyTransition(from: regularWithDraft, to: compactWindow, shrinking: true)
            let compact = try await fittedGeometry(app, launcherID: launcherID)
            try require(initial.tasks.intersection(compact.tasks).count >= 3,
                        "The compact root must retain the original Flow task identities.")
            try capture(app, style + "-compact-flow", geometry: compact)

            post("com.itorah.gsd.demo.window.regular")
            let finalWindow = try await stableWindow(app, width: 950...1250)
            try verifyTransition(from: compactWindow, to: finalWindow, shrinking: false)
            let final = try await fittedGeometry(app, launcherID: launcherID)
            try require(initial.tasks.intersection(final.tasks).count >= 3,
                        "The regular root must retain the original Flow task identities.")
            try require(abs(final.canvas.width - initial.canvas.width) <= 3
                        && abs(final.canvas.height - initial.canvas.height) <= 3,
                        "The original Flow must recover its measured canvas size after the round trip.")
            try capture(app, style + "-regular-final", geometry: final)
            observations.append([
                "style": style, "initialWindow": frame(initialWindow),
                "compactWithDraft": frame(compactWithDraft), "regularWithDraft": frame(regularWithDraft),
                "compactWindow": frame(compactWindow), "finalWindow": frame(finalWindow),
                "observedTitle": titleValue, "observedDescription": descriptionValue,
                "retainedTaskIDs": initial.tasks.intersection(final.tasks).sorted()
            ])
            try persist()
        } catch {
            try? capture(app, style + "-failure")
            throw error
        }
    }

    private func stableWindow(_ app: XCUIApplication, width: ClosedRange<CGFloat>) async throws -> CGRect {
        let window = app.windows.firstMatch
        try require(window.waitForExistence(timeout: 10), "An actual native app window is required.")
        var previous: CGRect?
        var stable = 0
        for _ in 0..<60 {
            let current = window.frame
            if width.contains(current.width), current.height > 500,
               let previous, difference(previous, current) <= 0.5 {
                stable += 1
                if stable == 2 { return current }
            } else { stable = 0 }
            previous = current
            try await _Concurrency.Task.sleep(for: .milliseconds(200))
        }
        throw Failure.condition("The actual native window did not reach the required width range and settle.")
    }

    private func verifyTransition(from old: CGRect, to new: CGRect, shrinking: Bool) throws {
        let change = new.width - old.width
        try require(shrinking ? change < -400 : change > 400,
                    "A requested resize is insufficient: the actual window must cross the width boundary.")
        try require(abs(old.height - new.height) <= 3, "This width-only transition must preserve actual window height.")
    }

    private func verifyDraft(_ app: XCUIApplication, title: String, description: String, window: CGRect) throws {
        let field = app.textFields["editor-title"]
        try require(field.waitForExistence(timeout: 10) && field.value as? String == title,
                    "The original editor must preserve the exact typed title through the root swap.")
        let body = app.textFields["editor-description"]
        try require(body.exists && body.value as? String == description,
                    "The original editor must preserve the exact multiline description through the root swap.")
        for id in ["editor-cancel", "editor-save"] {
            let button = app.buttons[id]
            try require(button.exists && button.isHittable && button.isEnabled && window.contains(button.frame),
                        "The original editor action must remain within the actual window and usable: " + id)
        }
    }

    private func cancelDraft(_ app: XCUIApplication) throws {
        app.buttons["editor-cancel"].click()
        let discard = app.buttons[hebrew ? "ויתור על השינויים" : "Discard Changes"].firstMatch
        try require(discard.waitForExistence(timeout: 10) && discard.isHittable,
                    "The original dirty-draft confirmation is required.")
        discard.click()
        try require(app.textFields["editor-title"].waitForNonExistence(timeout: 10),
                    "The original editor must close after explicit discard.")
    }

    private func fittedGeometry(_ app: XCUIApplication, launcherID: String) async throws -> Geometry {
        let canvas = element(app, "task-workspace.graph.canvas")
        try require(canvas.waitForExistence(timeout: 10), "Flow must remain selected without renavigation.")
        let fit = app.buttons["task-workspace.graph.fit"].firstMatch
        try require(fit.exists && fit.isHittable, "The original Fit action must remain usable after resize.")
        fit.click()
        var previous: Geometry?
        var stable = 0
        for _ in 0..<20 {
            let current = try geometry(app, launcherID: launcherID)
            if let previous, difference(previous.canvas, current.canvas) <= 0.5,
               difference(previous.controls, current.controls) <= 0.5,
               difference(previous.minimap, current.minimap) <= 0.5,
               difference(previous.launcher, current.launcher) <= 0.5,
               previous.tasks == current.tasks {
                stable += 1
                if stable == 2 {
                    try verifyGeometry(current)
                    return current
                }
            } else { stable = 0 }
            previous = current
            try await _Concurrency.Task.sleep(for: .milliseconds(150))
        }
        throw Failure.condition("The actual Flow controls did not settle after window resize.")
    }

    private func geometry(_ app: XCUIApplication, launcherID: String) throws -> Geometry {
        let canvas = element(app, "task-workspace.graph.canvas")
        let snapshot: any XCUIElementSnapshot = try canvas.snapshot()
        var pending = snapshot.children
        var tasks = Set<String>()
        var controls: CGRect?
        var minimap: CGRect?
        while let item = pending.popLast() {
            if item.identifier.hasPrefix("task-workspace.open.") {
                try require(tasks.insert(item.identifier).inserted, "Original task identities must be unique.")
            } else {
                if item.identifier == "task-workspace.graph.controls" { controls = item.frame }
                if item.identifier == "task-workspace.graph.minimap" { minimap = item.frame }
                pending.append(contentsOf: item.children)
            }
        }
        guard let controls, let minimap else { throw Failure.condition("The original Flow controls are missing.") }
        let launcher = element(app, launcherID)
        try require(launcher.exists && launcher.isHittable, "The original Hanlin launcher must remain usable.")
        return Geometry(window: app.windows.firstMatch.frame, canvas: canvas.frame, controls: controls,
                        minimap: minimap, launcher: launcher.frame, tasks: tasks)
    }

    private func verifyGeometry(_ geometry: Geometry) throws {
        let visibleCanvas = geometry.canvas.intersection(geometry.window)
        try require(!visibleCanvas.isEmpty && geometry.tasks.count >= 3,
                    "The real Flow canvas and original tasks must remain present.")
        for control in [geometry.controls, geometry.minimap] {
            try require(!control.isEmpty && visibleCanvas.contains(control),
                        "Original controls must remain inside the actual visible canvas.")
            try require(!control.intersects(geometry.launcher),
                        "The original Hanlin launcher must remain clear of the original Flow controls.")
        }
        try require(geometry.window.contains(geometry.launcher), "The original launcher must remain inside the actual window.")
    }

    private func capture(_ app: XCUIApplication, _ name: String, geometry: Geometry? = nil) throws {
        let screen = app.windows.firstMatch.screenshot()
        let attachment = XCTAttachment(screenshot: screen)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        try screen.pngRepresentation.write(to: artifacts.appendingPathComponent(name + ".png"), options: .atomic)
        try app.debugDescription.write(to: artifacts.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
        var data: [String: Any] = ["actualWindow": frame(app.windows.firstMatch.frame)]
        if let geometry {
            data["canvas"] = frame(geometry.canvas)
            data["controls"] = frame(geometry.controls)
            data["minimap"] = frame(geometry.minimap)
            data["launcher"] = frame(geometry.launcher)
            data["taskIDs"] = geometry.tasks.sorted()
        }
        try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys])
            .write(to: artifacts.appendingPathComponent(name + ".json"), options: .atomic)
    }

    private func persist() throws {
        receipt["observations"] = observations
        let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: artifacts.appendingPathComponent("window-native-acceptance.json"), options: .atomic)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "window-native-acceptance"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func post(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func difference(_ a: CGRect, _ b: CGRect) -> CGFloat {
        [abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)].max() ?? 0
    }
    private func frame(_ value: CGRect) -> [Double] {
        [Double(value.minX), Double(value.minY), Double(value.width), Double(value.height)]
    }
    private func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.condition(message) }
    }
}
#endif
