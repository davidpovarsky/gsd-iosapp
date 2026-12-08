import Foundation
import UIKit
import XCTest

/// Native touch acceptance for the existing SwiftFlow MiniMap.
@MainActor
final class GSDMiniMapNativeAcceptanceUITests: XCTestCase {
    private enum Failure: Error { case condition(String) }
    private enum Metrics {
        static let outerPadding: CGFloat = 12
        static let innerPadding: CGFloat = 20
        static let dragStep: CGFloat = 4
        static let tolerance: CGFloat = 3
        static let minimumMovement: CGFloat = 24
    }
    private struct Node {
        let id: String
        let title: String
        let status: String
        let frame: CGRect
    }
    private struct Geometry {
        let canvas: CGRect
        let minimap: CGRect
        let controls: CGRect
        let launcher: CGRect
        let nodes: [String: Node]
    }
    private var hebrew = false
    private var artifacts = URL(fileURLWithPath: "/")
    // The receipt contains heterogeneous native measurements and JSON arrays.
    private var receipt: [String: Any] = [:]
    private var observations: [[String: Any]] = []

    func testOriginalMiniMapTouchPansCanonicalTasksAcrossLauncherStyles() throws {
        continueAfterFailure = false
        try prepare()
        do {
            for (style, launcher) in [
                ("floatingCapsule", "hanlin-launcher-floating"),
                ("toolbarCapsule", "hanlin-launcher-toolbar"),
                ("quickComposer", "hanlin-launcher-quick")
            ] {
                try exercise(style: style, launcherID: launcher)
            }
            try require(observations.count == 3, "Each original launcher must complete once.")
            receipt["passed"] = true
            receipt["finishedUTC"] = ISO8601DateFormatter().string(from: Date())
            try persist()
        } catch {
            receipt["failure"] = String(describing: error)
            try persist()
            throw error
        }
    }

    private func prepare() throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["GSD_SYSTEM_SURFACE_APP_SOURCE"],
              source.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
              let udid = env["GSD_SYSTEM_SURFACE_SIMULATOR_UDID"], UUID(uuidString: udid) != nil,
              let root = env["GSD_SYSTEM_SURFACE_ARTIFACTS"], root.hasPrefix("/"),
              let language = env["GSD_TEST_LANGUAGE"], ["en", "he"].contains(language),
              let family = env["GSD_FLOW_BOARD_DEVICE_FAMILY"], ["phone", "tablet"].contains(family) else {
            throw Failure.condition("An exact source, owned simulator, evidence path and profile are required.")
        }
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        try require(tablet || UIDevice.current.userInterfaceIdiom == .phone, "An actual iPhone or iPad is required.")
        try require(family == (tablet ? "tablet" : "phone"), "The actual device family must match.")
        try require(env["SIMULATOR_UDID"]?.lowercased() == udid.lowercased(), "The actual owned simulator must match.")
        hebrew = language == "he"
        XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
        artifacts = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent("minimap-native-\(family)-\(language)", isDirectory: true)
        try require(!FileManager.default.fileExists(atPath: artifacts.path), "Evidence requires a new directory.")
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        receipt = [
            "schemaVersion": 1, "sourceSHA": source, "simulator": udid, "language": language,
            "deviceFamily": family, "scope": "original_minimap_touch_and_canonical_identity",
            "swiftFlowSource": "b8d018fbe8a7e154bbdc4aaab0dbacfae97ec280",
            "demoSeed": true, "diskPersistenceAcceptance": false, "personalAccountAcceptance": false,
            "freshSimulatorClaim": false, "passed": false
        ]
        try persist()
    }

    private func exercise(style: String, launcherID: String) throws {
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = [
            "--demo-seed", "-AppleLanguages", hebrew ? "(he)" : "(en)",
            "-AppleLocale", hebrew ? "he_IL" : "en_US", "-gsd.hanlin.launcherStyle", style
        ]
        defer { app.terminate() }
        do {
            try openFlow(app)
            let fit = app.buttons["task-workspace.graph.fit"].firstMatch
            try require(fit.waitForExistence(timeout: 10) && fit.isHittable, "The original Fit action is required.")
            fit.tap()
            let before = try stableGeometry(app, launcherID: launcherID)
            try verifyControls(before, window: app.frame)
            let beforeWitnesses = visible(before, in: app)
            try require(beforeWitnesses.count >= 3, "Fit must expose three real task buttons.")
            try capture(app, style + "-before-touch", geometry: before)
            let gesture = try dragMiniMap(app, geometry: before)
            let after = try stableGeometry(app, launcherID: launcherID)
            try capture(app, style + "-after-touch", geometry: after)
            try verifyControls(after, window: app.frame)
            let witnesses = try verifyMovement(before, after, priorVisibleIDs: Set(beforeWitnesses.map(\.id)), in: app)
            try verifyCanonicalEditor(witnesses[0], canvas: after.canvas, app: app, style: style)
            observations.append([
                "style": style, "gesture": gesture,
                "witnesses": witnesses.map { ["id": $0.id, "title": $0.title, "status": $0.status] },
                "beforeCanvas": frame(before.canvas), "afterCanvas": frame(after.canvas)
            ])
            try persist()
        } catch {
            try capture(app, style + "-failure")
            throw error
        }
    }

    private func openFlow(_ app: XCUIApplication) throws {
        app.launch()
        let entry = UIDevice.current.userInterfaceIdiom == .pad
            ? app.descendants(matching: .any).matching(identifier: "gsd.sidebar.workspace").firstMatch
            : app.tabBars.buttons[hebrew ? "מרחב משימות" : "Workspace"]
        try require(entry.waitForExistence(timeout: 20) && entry.isHittable, "Original Workspace navigation is required.")
        entry.tap()
        let tab = app.buttons["task-workspace.tab.graph"].firstMatch
        try require(tab.waitForExistence(timeout: 10), "The original Flow presentation must exist.")
        let strips = app.scrollViews.containing(.button, identifier: tab.identifier)
            .allElementsBoundByIndex.filter { !$0.frame.isEmpty }
        guard let strip = strips.min(by: { $0.frame.height < $1.frame.height }) else {
            throw Failure.condition("The original presentation strip is missing.")
        }
        for _ in 0..<4 {
            if strip.frame.intersection(app.frame).contains(tab.frame) { break }
            if tab.frame.midX > strip.frame.midX { strip.swipeLeft() } else { strip.swipeRight() }
        }
        try require(strip.frame.intersection(app.frame).contains(tab.frame) && tab.isHittable,
                    "Flow must be physically visible before tapping.")
        tab.tap()
        try require(graph(app).waitForExistence(timeout: 10), "The original canvas must appear.")
    }

    private func dragMiniMap(_ app: XCUIApplication, geometry: Geometry) throws -> [String: Any] {
        let map = app.descendants(matching: .any)
            .matching(identifier: "task-workspace.graph.minimap").firstMatch
        try require(map.isHittable, "The original MiniMap must receive physical touch.")
        let content = geometry.minimap.insetBy(dx: Metrics.outerPadding, dy: Metrics.outerPadding)
        let usable = content.insetBy(dx: Metrics.innerPadding, dy: Metrics.innerPadding)
        try require(usable.width > 0 && usable.height > 0, "The measured native MiniMap content is required.")
        // Fit includes the whole graph. These source-bound paddings locate its visible
        // viewport center; the oracle below measures actual task motion independently.
        let ratio = min(usable.width / geometry.canvas.width, usable.height / geometry.canvas.height, 1)
        let start = CGPoint(x: usable.minX + geometry.canvas.width * ratio / 2,
                            y: usable.minY + geometry.canvas.height * ratio / 2)
        let end = CGPoint(x: start.x + Metrics.dragStep, y: start.y)
        try require(content.contains(start) && content.contains(end), "Both touch points must be inside the real MiniMap.")
        let origin = map.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: start.x - geometry.minimap.minX, dy: start.y - geometry.minimap.minY))
            .press(forDuration: 0.05, thenDragTo:
                origin.withOffset(CGVector(dx: end.x - geometry.minimap.minX, dy: end.y - geometry.minimap.minY)))
        return [
            "start": ["x": Double(start.x), "y": Double(start.y)],
            "end": ["x": Double(end.x), "y": Double(end.y)],
            "actualMiniMapFrame": frame(geometry.minimap)
        ]
    }

    private func verifyMovement(_ before: Geometry, _ after: Geometry, priorVisibleIDs: Set<String>, in app: XCUIApplication) throws -> [Node] {
        try require(difference(before.canvas, after.canvas) <= Metrics.tolerance, "A MiniMap drag must preserve canvas size.")
        let witnesses = visible(after, in: app).filter { priorVisibleIDs.contains($0.id) }
        try require(witnesses.count >= 3, "Three real task witnesses must remain hittable after touch.")
        let reference = witnesses[0]
        guard let previous = before.nodes[reference.id] else { throw Failure.condition("Missing initial witness.") }
        let dx = reference.frame.midX - previous.frame.midX
        let dy = reference.frame.midY - previous.frame.midY
        try require(dx < -Metrics.minimumMovement && abs(dy) <= Metrics.tolerance,
                    "Dragging the MiniMap right must move the graph left without a vertical jump or no-op.")
        for node in witnesses {
            guard let old = before.nodes[node.id] else { throw Failure.condition("Missing retained task identity.") }
            try require(old.title == node.title && old.status == node.status, "Touch must preserve observed task values.")
            try require(abs(node.frame.width - old.frame.width) <= Metrics.tolerance
                        && abs(node.frame.height - old.frame.height) <= Metrics.tolerance,
                        "MiniMap panning must preserve zoom and rendered task sizes.")
            try require(abs(node.frame.midX - old.frame.midX - dx) <= Metrics.tolerance
                        && abs(node.frame.midY - old.frame.midY - dy) <= Metrics.tolerance,
                        "All witnesses must translate together; moving a single card cannot pass.")
            try require(abs(distance(reference.frame, node.frame) - distance(previous.frame, old.frame)) <= Metrics.tolerance,
                        "MiniMap panning must preserve pair distances.")
        }
        return witnesses
    }

    private func verifyCanonicalEditor(_ node: Node, canvas: CGRect, app: XCUIApplication, style: String) throws {
        let button = app.buttons[node.id].firstMatch
        try require(button.isHittable && button.label == node.title, "The transformed actual task must remain usable.")
        button.tap()
        let title = app.textFields["editor-title"]
        try require(title.waitForExistence(timeout: 10) && title.value as? String == node.title,
                    "The transformed original task button must open its own canonical editor.")
        try capture(app, style + "-canonical-editor")
        let cancel = app.buttons["editor-cancel"]
        try require(cancel.isHittable, "The original editor Cancel must remain available.")
        cancel.tap()
        try require(title.waitForNonExistence(timeout: 10), "The original editor must close normally.")
        try require(difference(graph(app).frame, canvas) <= Metrics.tolerance, "Cancel must preserve the same Flow canvas.")
    }

    private func geometry(_ app: XCUIApplication, launcherID: String) throws -> Geometry {
        let canvas = graph(app)
        let snapshot: any XCUIElementSnapshot = try canvas.snapshot()
        var pending = snapshot.children
        var nodes: [String: Node] = [:]
        var frames: [String: CGRect] = [:]
        while let item = pending.popLast() {
            if item.identifier.hasPrefix("task-workspace.open.") {
                try require(nodes[item.identifier] == nil && !item.frame.isEmpty, "Task frames and IDs must be unique.")
                nodes[item.identifier] = Node(id: item.identifier, title: item.label,
                                              status: item.value as? String ?? "", frame: item.frame)
            } else {
                if ["task-workspace.graph.minimap", "task-workspace.graph.controls"].contains(item.identifier) {
                    frames[item.identifier] = item.frame
                }
                pending.append(contentsOf: item.children)
            }
        }
        guard let minimap = frames["task-workspace.graph.minimap"],
              let controls = frames["task-workspace.graph.controls"] else {
            throw Failure.condition("The measured original controls are missing.")
        }
        let launcher = app.descendants(matching: .any).matching(identifier: launcherID).firstMatch
        try require(launcher.exists && launcher.isHittable, "The original launcher must remain present and usable.")
        return Geometry(canvas: canvas.frame, minimap: minimap, controls: controls, launcher: launcher.frame, nodes: nodes)
    }

    private func stableGeometry(_ app: XCUIApplication, launcherID: String) throws -> Geometry {
        var previous: Geometry?
        var stable = 0
        for _ in 0..<8 {
            let current = try geometry(app, launcherID: launcherID)
            if let previous, Set(previous.nodes.keys) == Set(current.nodes.keys),
               difference(previous.canvas, current.canvas) <= 0.5,
               previous.nodes.allSatisfy({ id, node in
                   current.nodes[id].map { difference(node.frame, $0.frame) <= 0.5 } ?? false
               }) {
                stable += 1
                if stable == 2 { return current }
            } else { stable = 0 }
            previous = current
        }
        throw Failure.condition("Native Flow geometry did not settle within eight snapshots.")
    }

    private func verifyControls(_ geometry: Geometry, window: CGRect) throws {
        let viewport = geometry.canvas.intersection(window)
        for control in [geometry.minimap, geometry.controls] {
            try require(!control.isEmpty && viewport.contains(control), "Original controls must remain in the canvas.")
            try require(!control.intersects(geometry.launcher), "Original controls must remain clear of Hanlin.")
        }
    }

    private func visible(_ geometry: Geometry, in app: XCUIApplication) -> [Node] {
        geometry.nodes.values.sorted { $0.id < $1.id }.filter {
            geometry.canvas.intersection(app.frame).contains($0.frame)
                && !geometry.controls.intersects($0.frame) && !geometry.minimap.intersects($0.frame)
                && !geometry.launcher.intersects($0.frame) && app.buttons[$0.id].firstMatch.isHittable
        }
    }

    private func graph(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "task-workspace.graph.canvas").firstMatch
    }
    private func difference(_ a: CGRect, _ b: CGRect) -> CGFloat {
        [abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)].max() ?? 0
    }
    private func distance(_ a: CGRect, _ b: CGRect) -> CGFloat { hypot(a.midX - b.midX, a.midY - b.midY) }
    private func frame(_ value: CGRect) -> [Double] {
        [Double(value.minX), Double(value.minY), Double(value.width), Double(value.height)]
    }
    private func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.condition(message) }
    }
    private func persist() throws {
        receipt["observations"] = observations
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            .write(to: artifacts.appendingPathComponent("minimap-native-acceptance.json"), options: .atomic)
    }
    private func capture(_ app: XCUIApplication, _ name: String, geometry: Geometry? = nil) throws {
        let screen = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screen)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        try screen.pngRepresentation.write(to: artifacts.appendingPathComponent(name + ".png"), options: .atomic)
        try app.debugDescription.write(to: artifacts.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
        if let geometry {
            let data: [String: Any] = [
                "canvas": frame(geometry.canvas), "minimap": frame(geometry.minimap),
                "controls": frame(geometry.controls), "launcher": frame(geometry.launcher),
                "nodes": geometry.nodes.values.sorted { $0.id < $1.id }.map {
                    ["id": $0.id, "title": $0.title, "status": $0.status, "frame": frame($0.frame)] as [String: Any]
                }
            ]
            try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys])
                .write(to: artifacts.appendingPathComponent(name + ".json"), options: .atomic)
        }
    }
}
