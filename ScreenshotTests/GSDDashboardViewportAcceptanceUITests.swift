import Foundation
import UIKit
import XCTest

#if !targetEnvironment(macCatalyst)
/// Native bounds and end-of-content acceptance for the original Dashboard.
@MainActor
final class GSDDashboardViewportAcceptanceUITests: XCTestCase {
    private enum Failure: Error { case condition(String) }
    private var hebrew = false
    private var artifacts = URL(fileURLWithPath: "/")

    func testOriginalDashboardViewportAndLastDeadlineAcrossLauncherStyles() throws {
        continueAfterFailure = false
        try prepare()
        for (style, launcherID) in [
            ("floatingCapsule", "hanlin-launcher-floating"),
            ("quickComposer", "hanlin-launcher-quick"),
            ("toolbarCapsule", "hanlin-launcher-toolbar")
        ] {
            try exercise(style: style, launcherID: launcherID)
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
        try require(tablet || UIDevice.current.userInterfaceIdiom == .phone,
                    "An actual iPhone or iPad is required.")
        try require(family == (tablet ? "tablet" : "phone")
                    && env["SIMULATOR_UDID"]?.lowercased() == udid.lowercased(),
                    "The actual owned device and family must match.")
        hebrew = language == "he"
        XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
        artifacts = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent("dashboard-viewport-\(family)-\(language)", isDirectory: true)
        try require(!FileManager.default.fileExists(atPath: artifacts.path), "Evidence requires a new directory.")
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        try write([
            "sourceSHA": source, "simulator": udid, "language": language, "deviceFamily": family,
            "scope": "original_dashboard_viewport_and_last_deadline", "demoSeed": true,
            "diskPersistenceAcceptance": false, "personalAccountAcceptance": false
        ], name: "binding")
    }

    private func exercise(style: String, launcherID: String) throws {
        let app = XCUIApplication(bundleIdentifier: "com.itorah.gsd")
        app.launchArguments = [
            "--demo-seed", "--dashboard-viewport-acceptance",
            "-AppleLanguages", hebrew ? "(he)" : "(en)",
            "-AppleLocale", hebrew ? "he_IL" : "en_US", "-gsd.hanlin.launcherStyle", style
        ]
        defer { app.terminate() }
        do {
            app.launch()
            try openDashboard(app)
            let scrolls = app.scrollViews.matching(identifier: "dashboard.scroll")
            let scroll = scrolls.firstMatch
            let launchers = app.buttons.matching(identifier: launcherID)
            let launcher = launchers.firstMatch
            try require(scroll.waitForExistence(timeout: 10) && launcher.waitForExistence(timeout: 10),
                        "The original Dashboard scroll view and launcher must exist.")
            try require(scrolls.count == 1 && launchers.count == 1,
                        "The original Dashboard scroll view and launcher must be unique.")
            try require(launcher.isHittable, "The original launcher must remain usable.")
            var container = try measuredFrames(scroll).container
            let lastRow = app.buttons["dashboard.deadline.open.demo-passport"].firstMatch
            try capture(app, style + "-before-scroll", scroll: scroll, container: container, launcher: launcher, row: lastRow)
            try verifyViewport(scroll, container: container, in: app, launcher: launcher, floating: style != "toolbarCapsule")

            // DemoFixtures has five active future deadlines; demo-passport (+30 days) is last.
            // Keep swiping the native ScrollView until the final row no longer moves.
            let pixel = 1 / UIScreen.main.scale
            var previous: CGRect?
            var stableEndObservations = 0
            var reachedEnd = false
            var gestures: [[String: Any]] = []
            for attempt in 0..<12 {
                scroll.swipeUp()
                let rowFrame = lastRow.exists ? lastRow.frame : .zero
                let viewport = try measuredFrames(scroll).viewport
                let fullyVisible = !rowFrame.isEmpty && viewport.contains(rowFrame) && lastRow.isHittable
                gestures.append(["attempt": attempt + 1, "row": frame(rowFrame), "fullyVisible": fullyVisible])
                if fullyVisible, let previous, difference(previous, rowFrame) <= pixel {
                    stableEndObservations += 1
                } else {
                    stableEndObservations = 0
                }
                previous = fullyVisible ? rowFrame : nil
                if stableEndObservations == 2 {
                    reachedEnd = true
                    break
                }
            }
            try write(["gestures": gestures, "reachedStableEnd": reachedEnd], name: style + "-scroll")
            container = try measuredFrames(scroll).container
            try capture(app, style + "-at-end", scroll: scroll, container: container, launcher: launcher, row: lastRow)
            try require(reachedEnd, "The actual final deadline must reach a stable native scroll end.")
            try verifyViewport(scroll, container: container, in: app, launcher: launcher, floating: style != "toolbarCapsule")
            let endViewport = try measuredFrames(scroll).viewport
            try require(lastRow.isHittable && endViewport.contains(lastRow.frame),
                        "The complete final deadline must be reachable inside the original viewport.")
            try require(!lastRow.frame.intersects(launcher.frame),
                        "The original launcher must not cover the final deadline at scroll end.")

            lastRow.tap()
            let title = app.textFields["editor-title"]
            try require(title.waitForExistence(timeout: 10)
                        && title.value as? String == (hebrew ? "לחדש דרכון" : "Renew passport"),
                        "The original final deadline must open its own canonical task editor.")
            try capture(app, style + "-canonical-editor")
            let cancel = app.buttons["editor-cancel"]
            try require(cancel.exists && cancel.isHittable, "Original Cancel must remain available.")
            cancel.tap()
            try require(title.waitForNonExistence(timeout: 10), "The original editor must close normally.")
            let returnedViewport = try measuredFrames(scroll).viewport
            try require(lastRow.isHittable && returnedViewport.contains(lastRow.frame)
                        && !lastRow.frame.intersects(launcher.frame),
                        "Cancel must retain the reachable, unobscured original deadline.")
            container = try measuredFrames(scroll).container
            try verifyViewport(scroll, container: container, in: app, launcher: launcher, floating: style != "toolbarCapsule")
            try capture(app, style + "-after-cancel", scroll: scroll, container: container, launcher: launcher, row: lastRow)
        } catch {
            try capture(app, style + "-failure")
            throw error
        }
    }

    private func openDashboard(_ app: XCUIApplication) throws {
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists {
            let tab = tabBar.buttons[hebrew ? "לוח בקרה" : "Dashboard"]
            try require(tab.waitForExistence(timeout: 15) && tab.isHittable,
                        "The original Dashboard tab must be usable.")
            tab.tap()
        } else {
            let row = app.cells.containing(.any, identifier: "gsd.sidebar.dashboard").firstMatch
            let sidebar = app.collectionViews.firstMatch
            try require(sidebar.waitForExistence(timeout: 15), "The original sidebar must exist.")
            for _ in 0..<4 {
                if row.exists && row.isHittable { break }
                if row.exists && row.frame.minY >= sidebar.frame.minY { sidebar.swipeUp() }
                else { sidebar.swipeDown() }
            }
            try require(row.exists && row.isHittable, "The original Dashboard sidebar row must be usable.")
            row.tap()
        }
        try require(app.staticTexts[hebrew ? "מגמת השלמה" : "Completion Trend"]
            .waitForExistence(timeout: 10), "The original populated Dashboard must open.")
    }

    private func measuredFrames(_ scroll: XCUIElement) throws -> (container: CGRect, viewport: CGRect) {
        guard let raw = scroll.value as? String, let confirmed = scroll.value as? String else {
            throw Failure.condition("The original Dashboard container and ScrollView must expose their actual measured frames.")
        }
        try require(raw == confirmed,
                    "Two current geometry snapshots must agree after the original launcher is visible.")
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        try require(parts.count == 9 && parts.first == "dashboard.geometry.global.v2",
                    "The container and ScrollView measurements must use their independent global-frame contract.")
        let values = parts.dropFirst().compactMap { Double($0) }
        try require(values.count == 8 && values.allSatisfy { $0.isFinite },
                    "The actual container and ScrollView measurements must have eight finite coordinates.")
        let container = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
        let viewport = CGRect(x: values[4], y: values[5], width: values[6], height: values[7])
        try require(container.width > 0 && container.height > 0
                    && viewport.width > 0 && viewport.height > 0,
                    "Both actual measured Dashboard frames must have positive dimensions.")
        return (container, viewport)
    }

    private func verifyViewport(_ scroll: XCUIElement, container: CGRect, in app: XCUIApplication,
                                launcher: XCUIElement, floating: Bool) throws {
        let viewport = try measuredFrames(scroll).viewport
        let available = container
        try require(!viewport.isEmpty && !available.isEmpty
                    && app.frame.contains(viewport) && app.frame.contains(available),
                    "The original Dashboard viewport and container must remain inside the window.")
        let edgeDifference = [
            abs(viewport.minX - available.minX), abs(viewport.maxX - available.maxX),
            abs(viewport.minY - available.minY), abs(viewport.maxY - available.maxY)
        ].max() ?? .infinity
        // Independently measured global layout edges can round by one physical pixel.
        try require(edgeDifference <= 1 / UIScreen.main.scale,
                    "The native ScrollView must fill the original Dashboard container on every edge.")
        if floating {
            try require(viewport.maxY > launcher.frame.maxY,
                        "The full native Dashboard viewport must extend beneath the floating launcher.")
        }
    }

    private func capture(_ app: XCUIApplication, _ name: String, scroll: XCUIElement? = nil,
                         container: CGRect? = nil, launcher: XCUIElement? = nil,
                         row: XCUIElement? = nil) throws {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        try screenshot.pngRepresentation.write(to: artifacts.appendingPathComponent(name + ".png"), options: .atomic)
        try app.debugDescription.write(to: artifacts.appendingPathComponent(name + ".txt"),
                                       atomically: true, encoding: .utf8)
        if let scroll, let container, let launcher, let row {
            try write([
                "window": frame(app.frame), "container": frame(container),
                "containerMeasurement": "existing GeometryReader global frame",
                "geometryRawValue": scroll.value as? String ?? "",
                "viewportMeasurement": "original ScrollView onGeometryChange global frame",
                "viewport": frame(try measuredFrames(scroll).viewport),
                "rawAXViewport": frame(scroll.frame), "launcher": frame(launcher.frame),
                "physicalPixel": Double(1 / UIScreen.main.scale),
                "lastRow": frame(row.exists ? row.frame : .zero),
                "lastRowHittable": row.exists && row.isHittable
            ], name: name)
        }
    }

    private func write(_ value: [String: Any], name: String) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: artifacts.appendingPathComponent(name + ".json"), options: .atomic)
    }

    private func frame(_ value: CGRect) -> [Double] {
        [Double(value.minX), Double(value.minY), Double(value.width), Double(value.height)]
    }

    private func difference(_ a: CGRect, _ b: CGRect) -> CGFloat {
        [abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)].max() ?? 0
    }

    private func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.condition(message) }
    }
}
#endif
