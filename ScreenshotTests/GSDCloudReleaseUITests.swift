import Foundation
import UIKit
import XCTest

private struct UIAcceptanceFailure: LocalizedError {
    let message: String
    let file: String
    let line: UInt

    var errorDescription: String? { "\(file):\(line): \(message)" }
}

// Recording an XCTest assertion with continueAfterFailure=false can interrupt
// an async test before its invocation unwinds. Throw without recording first,
// so the existing strict account teardown can run on the normal error path.
private func requireAcceptance(_ condition: Bool, _ message: String,
                               file: StaticString = #fileID, line: UInt = #line) throws {
    guard condition else {
        throw UIAcceptanceFailure(message: message, file: String(describing: file), line: line)
    }
}

private func requireAcceptanceValue<T>(_ value: T?, _ message: String,
                                       file: StaticString = #fileID, line: UInt = #line) throws -> T {
    guard let value else {
        throw UIAcceptanceFailure(message: message, file: String(describing: file), line: line)
    }
    return value
}

/// Release acceptance on disposable simulators. Uses the real UI, TaskStore,
/// Keychain session and cloud endpoint; no app-only test authentication backdoor.
/// Scope: selected simulator screens, tab/sidebar RTL geometry, one chart range change,
/// and the Matrix element-description audit. This is not a VoiceOver focus/speech audit
/// or complete gesture, text-clipping, orientation, or manual-layout-direction coverage.
/// The widget test is an in-app view harness, not a WidgetKit timeline/deep-link test.
/// Share, Watch, Watch widgets, real Siri, system notifications, and physical devices
/// require separate runtime evidence. Cloud signup/sign-out/sign-in/deletion use the Hebrew
/// iPad simulator UI; personal ChatGPT authorization and plan inference are not exercised.
@MainActor
final class GSDCloudReleaseUITests: XCTestCase {
    private var language: String { ProcessInfo.processInfo.environment["GSD_TEST_LANGUAGE"] ?? "en" }
    private var hebrew: Bool { language == "he" }
    private func label(_ english: String, _ he: String) -> String { hebrew ? he : english }
    private var navigationAttempt = 0

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    private func application(demo: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = (demo ? ["--demo-seed"] : []) +
            ["-AppleLanguages", "(\(language))", "-AppleLocale", hebrew ? "he_IL" : "en_US"]
        return app
    }

    private func navigation(_ app: XCUIApplication, _ title: String) throws -> XCUIElement {
        let bar = app.tabBars.firstMatch
        if bar.exists { return bar.buttons[title].firstMatch }
        let sidebarIDs = [
            label("Matrix", "מטריצה"): "gsd.sidebar.matrix",
            label("Dashboard", "לוח בקרה"): "gsd.sidebar.dashboard",
            label("Saved", "שמורים"): "gsd.sidebar.saved",
            label("Archive", "ארכיון"): "gsd.sidebar.archive",
            label("Settings", "הגדרות"): "gsd.sidebar.settings"
        ]
        let identifier = try requireAcceptanceValue(sidebarIDs[title], "Unknown sidebar destination: \(title)")
        // SwiftUI propagates a row identifier to its decorative children. Resolve
        // the owning native Cell; the first matching descendant can be an Image.
        let rows = app.cells.containing(.any, identifier: identifier)
        if !rows.firstMatch.exists || !rows.firstMatch.isHittable {
            // The original 13-inch profile exposed Library at launch. On an
            // 11-inch window its native Sidebar List must actually be scrolled.
            // NavigationSplitView's first CollectionView is that original List.
            let sidebar = app.collectionViews.firstMatch
            try requireAcceptance(sidebar.waitForExistence(timeout: 15),
                                  "Native sidebar collection is unavailable")
            let startsAboveLibrary = identifier == "gsd.sidebar.matrix"
                || identifier == "gsd.sidebar.dashboard"
            for _ in 0..<4 {
                let row = rows.firstMatch
                if row.exists && row.isHittable { break }
                if row.exists {
                    if row.frame.minY < sidebar.frame.minY { sidebar.swipeDown() }
                    else { sidebar.swipeUp() }
                } else if startsAboveLibrary {
                    sidebar.swipeDown()
                } else {
                    sidebar.swipeUp()
                }
            }
        }
        try requireAcceptance(rows.firstMatch.waitForExistence(timeout: 15),
                              "Missing sidebar row: \(title)")
        try requireAcceptance(rows.count == 1, "Ambiguous sidebar row: \(title)")
        return rows.firstMatch
    }

    private func navigate(_ app: XCUIApplication, _ title: String, test: String = #function) throws {
        navigationAttempt += 1
        let checkpointName = "00-navigation-\(test.prefix(6))-\(navigationAttempt)"
        var checkpoint = try beginNavigationCheckpoint(checkpointName, destination: title)
        let item = try navigation(app, title)
        let exists = item.waitForExistence(timeout: 15)
        checkpoint?["stage"] = "existence-wait-returned"
        checkpoint?["exists"] = exists
        try saveNavigationCheckpoint(checkpoint, name: checkpointName)
        try requireAcceptance(exists, "Missing navigation item: \(title)")
        let hittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: item)
        let result = XCTWaiter.wait(for: [hittable], timeout: 10)
        checkpoint?["stage"] = "hittability-wait-returned"
        checkpoint?["hittabilityWaitResult"] = result.rawValue
        try saveNavigationCheckpoint(checkpoint, name: checkpointName)
        try requireAcceptance(result == .completed, "Navigation item is obscured: \(title)")
        item.tap()
    }

    private func beginNavigationCheckpoint(_ name: String, destination: String) throws -> [String: Any]? {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return nil }
        // Persist the screen before the first remote AX query. Never request a fresh
        // hierarchy/frame after a timeout; that request can stall for the same reason.
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(language)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let destination = ProcessInfo.processInfo.environment["GSD_SCREENSHOT_DIR"] {
            let directory = URL(fileURLWithPath: destination, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try screenshot.pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
        }
        let image = screenshot.image
        let pixels = try requireAcceptanceValue(image.cgImage, "Navigation screenshot has no bitmap")
        let swapsAxes: Bool
        switch image.imageOrientation {
        case .left, .leftMirrored, .right, .rightMirrored: swapsAxes = true
        default: swapsAxes = false
        }
        let checkpoint: [String: Any] = [
            "schemaVersion": 1, "diagnosticOnly": true, "captureSource": "XCUIScreen.main",
            "name": name, "language": language, "destination": destination, "stage": "before-AX-query",
            "deviceOrientation": XCUIDevice.shared.orientation.rawValue,
            "imageOrientation": image.imageOrientation.rawValue,
            "pixelWidth": pixels.width, "pixelHeight": pixels.height,
            "displayedWidth": swapsAxes ? pixels.height : pixels.width,
            "displayedHeight": swapsAxes ? pixels.width : pixels.height
        ]
        try saveNavigationCheckpoint(checkpoint, name: name)
        return checkpoint
    }

    private func saveNavigationCheckpoint(_ checkpoint: [String: Any]?, name: String) throws {
        guard let checkpoint else { return }
        let data = try JSONSerialization.data(withJSONObject: checkpoint, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "\(language)-\(name)-\(checkpoint["stage"] as? String ?? "unknown")"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let destination = ProcessInfo.processInfo.environment["GSD_SCREENSHOT_DIR"] {
            let directory = URL(fileURLWithPath: destination, isDirectory: true)
            try data.write(to: directory.appendingPathComponent(name + ".navigation.json"))
        }
    }

    private func capture(_ app: XCUIApplication, _ name: String) throws {
        // App-only captures were cropped on landscape iPad. Keep one unmodified
        // full-screen capture for both the attachment and the exported evidence.
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(language)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        // AX-derived application/window frames can stall; keep the raw screen first.
        if let destination = ProcessInfo.processInfo.environment["GSD_SCREENSHOT_DIR"] {
            let directory = URL(fileURLWithPath: destination, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try screenshot.pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
        }
        let image = screenshot.image
        let pixels = try requireAcceptanceValue(image.cgImage, "Full-screen screenshot has no bitmap")
        let swapsAxes: Bool
        switch image.imageOrientation {
        case .left, .leftMirrored, .right, .rightMirrored: swapsAxes = true
        default: swapsAxes = false
        }
        let displayedWidth = swapsAxes ? pixels.height : pixels.width
        let displayedHeight = swapsAxes ? pixels.width : pixels.height
        let appFrame = app.frame
        let orientationMatches = (displayedWidth > displayedHeight) == (appFrame.width > appFrame.height)
        let geometry: [String: Any] = [
            "schemaVersion": 1,
            "captureSource": "XCUIScreen.main",
            "name": name,
            "language": language,
            "appFrame": captureFrame(appFrame),
            "windowFrames": app.windows.allElementsBoundByIndex.map { captureFrame($0.frame) },
            "deviceOrientation": XCUIDevice.shared.orientation.rawValue,
            "imageOrientation": image.imageOrientation.rawValue,
            "pixelWidth": pixels.width,
            "pixelHeight": pixels.height,
            "displayedWidth": displayedWidth,
            "displayedHeight": displayedHeight,
            "orientationMatchesApp": orientationMatches
        ]
        if let destination = ProcessInfo.processInfo.environment["GSD_SCREENSHOT_DIR"] {
            let directory = URL(fileURLWithPath: destination, isDirectory: true)
            try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
                .write(to: directory.appendingPathComponent(name + ".geometry.json"))
        }
        // Persist the raw failure evidence before checking its displayed orientation.
        try requireAcceptance(appFrame.width > 0, "App frame width is empty during capture")
        try requireAcceptance(appFrame.height > 0, "App frame height is empty during capture")
        try requireAcceptance(orientationMatches, "Full-screen screenshot orientation disagrees with app frame: \(name)")
    }

    private func captureFrame(_ frame: CGRect) -> [String: Double] {
        ["x": Double(frame.minX), "y": Double(frame.minY),
         "width": Double(frame.width), "height": Double(frame.height)]
    }

    private func accessibilityTextWithoutBidiControls(_ text: String) -> String {
        // Preserve every visible character, punctuation mark and digit. Localized
        // interpolation may surround values with Unicode direction controls.
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            switch scalar.value {
            case 0x061C, 0x200E...0x200F, 0x202A...0x202E, 0x2066...0x2069: false
            default: true
            }
        }))
    }

    private func captureSeededRecurringLabel(_ rawLabel: String) throws {
        // Called only for the built-in row in the disposable --demo-seed app.
        // Persist the original label before checking it; no account or user data.
        let receipt: [String: Any] = [
            "schemaVersion": 1,
            "language": language,
            "identifier": "browse-view-recurring",
            "rawLabel": rawLabel,
            "unicodeScalars": rawLabel.unicodeScalars.map { String(format: "U+%04X", $0.value) }
        ]
        let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "\(language)-05-recurring-accessibility-label"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let destination = ProcessInfo.processInfo.environment["GSD_SCREENSHOT_DIR"] {
            let directory = URL(fileURLWithPath: destination, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("05-recurring-accessibility-label.json"))
        }
    }

    private func tapContextBackdrop(_ app: XCUIApplication, menuAction: XCUIElement) throws {
        // Resolve a coordinate through the visible menu's native window, not the
        // application root. Keep one physical tap and the caller's dismissal gate.
        let preview = app.otherElements.matching(
            NSPredicate(format: "label == %@", label("Preview", "תצוגה מקדימה"))
        ).firstMatch
        let menu = app.collectionViews.containing(.button, identifier: menuAction.label).firstMatch
        let window = app.windows.containing(.button, identifier: menuAction.label).firstMatch
        try requireAcceptance(preview.exists && menu.exists && window.exists,
                              "Context menu preview, collection, or owning window missing")
        try requireAcceptance(menuAction.isHittable, "Context menu anchor is not hittable")
        let windowFrame = window.frame
        let previewFrame = preview.frame
        let actionFrame = menuAction.frame
        let menuFrames = menu.buttons.allElementsBoundByIndex.map { $0.frame }
            .filter { !$0.isEmpty && !$0.isNull && $0.intersects(windowFrame) }
        try requireAcceptance(!menuFrames.isEmpty, "Context menu action frames missing")
        let menuFrame = menuFrames.reduce(CGRect.null) { $0.union($1) }
        let excluded = previewFrame.union(menuFrame).insetBy(dx: -24, dy: -24)
        let viewport = windowFrame.insetBy(dx: 24, dy: 24)
        let backdrop = CGRect(x: viewport.minX, y: viewport.minY,
                              width: viewport.width, height: excluded.minY - viewport.minY)
        try requireAcceptance(backdrop.width >= 44 && backdrop.height >= 44,
                              "Measured context-menu backdrop has no usable interior")
        let point = CGPoint(x: min(max(previewFrame.midX, backdrop.minX + 22), backdrop.maxX - 22),
                            y: backdrop.midY)
        try requireAcceptance(viewport.contains(point) && !excluded.contains(point),
                              "Context backdrop point overlaps menu/preview or leaves the window")
        let geometry: [String: Any] = [
            "schemaVersion": 1, "language": language,
            "anchorIdentifier": menuAction.identifier, "anchorLabel": menuAction.label,
            "windowFrame": captureFrame(windowFrame), "previewFrame": captureFrame(previewFrame),
            "menuFrame": captureFrame(menuFrame), "actionFrame": captureFrame(actionFrame),
            "backdropFrame": captureFrame(backdrop), "excludedFrame": captureFrame(excluded),
            "point": ["x": Double(point.x), "y": Double(point.y)]
        ]
        let data = try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "\(language)-03-context-backdrop-observed-elements"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let coordinate = measuredNativeCoordinate(
            on: menuAction, at: point,
            observationName: "\(language)-03-context-backdrop-native-coordinate") else {
            throw UIAcceptanceFailure(message: "Native context coordinate disagrees with measured backdrop",
                                      file: #fileID, line: #line)
        }
        guard let windowCoordinate = measuredNativeCoordinate(
            on: window, at: point,
            observationName: "\(language)-03-context-backdrop-window-coordinate") else {
            throw UIAcceptanceFailure(message: "Owning window coordinate could not be measured",
                                      file: #fileID, line: #line)
        }
        let actionPoint = coordinate.screenPoint
        let windowPoint = windowCoordinate.screenPoint
        let agreement = XCTAttachment(string:
            "displayTarget=\(point) actionNative=\(actionPoint) windowNative=\(windowPoint)")
        agreement.name = "\(language)-03-context-backdrop-coordinate-agreement"
        agreement.lifetime = .keepAlways
        add(agreement)
        try requireAcceptance(abs(actionPoint.x - windowPoint.x) < 1
                              && abs(actionPoint.y - windowPoint.y) < 1,
                              "Native action and owning window disagree on the backdrop target")
        // The tap is a backdrop action, not an action on the menu item.
        // Use the independently measured owning window so XCTest never
        // synthesizes an out-of-bounds gesture relative to the menu button.
        windowCoordinate.tap()
    }

    func test01LocalizedNavigationEditorChartsAndRTL() throws {
        let app = application(demo: true)
        app.launch()
        let matrix = label("Matrix", "מטריצה")
        let settings = label("Settings", "הגדרות")
        try navigate(app, matrix)
        let card = app.descendants(matching: .any).matching(identifier: "task-card-demo-deck").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20), "Seeded Matrix content missing")
        XCTAssertTrue(app.textFields["capture-field"].exists)
        let matrixItem = try navigation(app, matrix)
        let matrixFrame = matrixItem.frame
        let settingsItem = try navigation(app, settings)
        XCTAssertTrue(settingsItem.exists)
        try capture(app, "01-matrix-diagnostic-before-assertion")
        if app.tabBars.firstMatch.exists {
            if hebrew {
                XCTAssertGreaterThan(matrixFrame.midX, settingsItem.frame.midX, "Hebrew tab order must mirror")
            } else {
                XCTAssertLessThan(matrixFrame.midX, settingsItem.frame.midX, "English tab order must remain LTR")
            }
        } else {
            if hebrew {
                XCTAssertGreaterThan(matrixFrame.midX, app.frame.midX, "Hebrew sidebar must be at the right")
            } else {
                XCTAssertLessThan(matrixFrame.midX, app.frame.midX, "English sidebar must be at the left")
            }
        }
        if !app.tabBars.firstMatch.exists {
            // Inspect Settings without changing the selected detail, then restore
            // the same visible Matrix sidebar before the original element audit.
            _ = try navigation(app, matrix)
        }
        try capture(app, "01-matrix")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription])
        card.tap()
        let cancel = app.buttons["editor-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8), "Task editor did not open")
        XCTAssertEqual(cancel.label, label("Cancel", "ביטול"))
        let form = app.descendants(matching: .any).matching(identifier: "task-editor").firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 5), "Task editor form is missing")
        XCTAssertTrue(form.isHittable, "Task editor form cannot receive gestures")
        form.swipeUp()
        let save = app.buttons["editor-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Editor save action disappeared after scroll")
        XCTAssertEqual(save.label, label("Save", "שמירה"))
        XCTAssertTrue(save.isEnabled, "Seeded task must remain saveable after scrolling")
        XCTAssertTrue(save.isHittable, "Editor save action is obscured after scrolling")
        try capture(app, "02-editor")
        cancel.tap()
        card.press(forDuration: 1)
        let completeAction = app.buttons[label("Complete", "סימון כהושלמה")]
        XCTAssertTrue(completeAction.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[label("Delete", "מחיקה")].exists)
        try capture(app, "03-context-menu")
        if hebrew && UIDevice.current.userInterfaceIdiom == .pad {
            try tapContextBackdrop(app, menuAction: completeAction)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.50)).tap()
        }
        XCTAssertTrue(completeAction.waitForNonExistence(timeout: 5), "Context menu did not dismiss")
        try navigate(app, label("Dashboard", "לוח בקרה"))
        try capture(app, "04-dashboard-diagnostic-before-assertion")
        XCTAssertTrue(app.staticTexts[label("Completion Trend", "מגמת השלמה")]
            .waitForExistence(timeout: 10), "Dashboard chart section did not open")
        let dashboardScroll = app.scrollViews.firstMatch
        XCTAssertTrue(dashboardScroll.waitForExistence(timeout: 5), "Dashboard content is missing")
        let thirtyDays = app.segmentedControls.buttons[label("30d", "30 יום")].firstMatch
        for _ in 0..<3 where !thirtyDays.isHittable { dashboardScroll.swipeUp() }
        XCTAssertTrue(thirtyDays.waitForExistence(timeout: 5), "Dashboard range picker is missing")
        XCTAssertTrue(thirtyDays.isHittable, "Dashboard range picker is obscured")
        let sevenDayChart = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", label("Completion trend over 7 days", "מגמת השלמה לאורך 7 ימים"))).firstMatch
        XCTAssertTrue(sevenDayChart.waitForExistence(timeout: 5), "Seven-day chart is missing")
        thirtyDays.tap()
        let thirtyDayChart = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", label("Completion trend over 30 days", "מגמת השלמה לאורך 30 ימים"))).firstMatch
        XCTAssertTrue(thirtyDayChart.waitForExistence(timeout: 5), "Chart did not respond to its range control")
        try capture(app, "04-dashboard")
        if UIDevice.current.userInterfaceIdiom == .pad {
            let quadrants = ["urgent-important", "not-urgent-important",
                             "urgent-not-important", "not-urgent-not-important"]
            let values = quadrants.map { app.staticTexts["dashboard.quadrant.value." + $0].firstMatch }
            for _ in 0..<3 where !values.allSatisfy({ $0.isHittable }) { dashboardScroll.swipeUp() }
            let assistant = app.buttons["hanlin-launcher-floating"].firstMatch
            try capture(app, "04-quadrant-values-diagnostic-before-assertion")
            XCTAssertTrue(assistant.waitForExistence(timeout: 5), "Dashboard assistant is missing")
            XCTAssertTrue(assistant.isHittable, "Dashboard assistant is obscured")
            for (value, count) in zip(values, ["3", "3", "2", "2"]) {
                XCTAssertTrue(value.waitForExistence(timeout: 5), "Dashboard legend value is missing")
                XCTAssertEqual(accessibilityTextWithoutBidiControls(value.label), count, "Seeded quadrant value changed")
                XCTAssertTrue(value.isHittable, "Dashboard legend value is obscured")
                XCTAssertTrue(dashboardScroll.frame.contains(value.frame), "Dashboard legend value is clipped")
                XCTAssertFalse(value.frame.intersects(assistant.frame),
                               "Dashboard assistant covers a quadrant legend value")
            }
            try capture(app, "04-quadrant-values")
        }
        if app.tabBars.firstMatch.exists {
            // Scrolling collapses the compact tab bar; scrolling back reveals its destinations.
            dashboardScroll.swipeDown()
            try navigate(app, label("Browse", "עיון"))
            let savedLink = app.descendants(matching: .any).matching(identifier: "browse-saved").firstMatch
            XCTAssertTrue(savedLink.waitForExistence(timeout: 8), "Browse list did not open")
            XCTAssertTrue(savedLink.isHittable, "Browse content is obscured")
            // Locate the actual link independently from localized interpolation controls.
            let recurring = app.buttons["browse-view-recurring"].firstMatch
            let assistant = app.buttons["hanlin-launcher-floating"].firstMatch
            let browseList = app.descendants(matching: .any).matching(identifier: "browse-list").firstMatch
            XCTAssertTrue(browseList.waitForExistence(timeout: 5))
            XCTAssertTrue(assistant.waitForExistence(timeout: 5))
            // A floating launcher can cover a partially hittable row. Scroll the
            // original list until the complete target clears the actual overlay.
            revealBrowseRow(recurring, in: browseList, clearOf: assistant)
            try capture(app, "05-browse-diagnostic-before-assertion")
            XCTAssertTrue(recurring.waitForExistence(timeout: 5), "Recurring Tasks row is missing")
            let rawRecurringLabel = recurring.label
            try captureSeededRecurringLabel(rawRecurringLabel)
            XCTAssertEqual(accessibilityTextWithoutBidiControls(rawRecurringLabel),
                           label("Recurring Tasks, 1 tasks", "משימות חוזרות, מספר המשימות: 1"),
                           "Recurring Tasks accessibility label must contain its localized name and count")
            XCTAssertTrue(recurring.isHittable, "Recurring Tasks row cannot be reached")
            XCTAssertTrue(assistant.waitForExistence(timeout: 5), "Browse assistant action is missing")
            XCTAssertTrue(assistant.isHittable, "Browse assistant action is obscured")
            XCTAssertFalse(recurring.frame.intersects(assistant.frame),
                           "Browse assistant covers the Recurring Tasks row")
            // The final built-in row must also scroll clear; otherwise an inset
            // that only happens to expose Recurring still strands the end of the list.
            let lastRow = app.buttons["browse-view-ready-to-work"].firstMatch
            revealBrowseRow(lastRow, in: browseList, clearOf: assistant)
            XCTAssertTrue(lastRow.exists && lastRow.isHittable, "The final Browse row must be reachable")
            XCTAssertFalse(lastRow.frame.intersects(assistant.frame), "Assistant covers the final Browse row")
            XCTAssertGreaterThan(browseList.frame.maxY, assistant.frame.maxY,
                                 "The original list viewport must extend beneath the floating launcher")
            try capture(app, "05-browse-last-row-clear")
            revealBrowseRow(recurring, in: browseList, clearOf: assistant)
            XCTAssertTrue(recurring.isHittable)
            XCTAssertFalse(recurring.frame.intersects(assistant.frame),
                           "Recurring Tasks must remain clear before opening its real destination")
            try capture(app, "05-browse")
            recurring.tap()
            XCTAssertTrue(app.navigationBars[label("Recurring Tasks", "משימות חוזרות")]
                .waitForExistence(timeout: 8), "Recurring Tasks row did not open its destination")
            try capture(app, "05-recurring-tasks-opened")
        } else {
            // Regular iPad has no Browse tab. Its sidebar browses the Library directly.
            try navigate(app, label("Saved", "שמורים"))
            let savedLibrary = app.descendants(matching: .any).matching(identifier: "saved-library").firstMatch
            XCTAssertTrue(savedLibrary.waitForExistence(timeout: 8), "Sidebar did not open the Saved library")
            try capture(app, "05-browse")
        }
        if app.tabBars.firstMatch.exists {
            // Reveal the compact tab bar after scrolling to the lower Browse row.
            app.swipeDown()
        }
        try navigate(app, settings)
        let account = app.buttons["gsd.cloud.open"]
        for _ in 0..<4 where !account.isHittable { app.swipeUp() }
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        try capture(app, "06-settings")
        account.tap()
        XCTAssertTrue(app.textFields["gsd.cloud.email"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["gsd.cloud.password"].exists)
        XCTAssertTrue(app.buttons["gsd.cloud.submit"].exists)
        try capture(app, "07-account-sign-in")
    }


    /// Covers provider copy and the original Hanlin SDK/provider-to-host execution
    /// path. Only provider HTTP is deterministic; task writes still require the UI
    /// approval and flow through the canonical store before their live card appears.
    func test04LocalizedHanlinProvidersAndChatGPTAccount() throws {
        let app = application(demo: true)
        app.launchArguments.append("--gsd-native-hanlin-fixture")
        app.launch()
        try navigate(app, label("Matrix", "מטריצה"))
        let assistant = app.buttons["hanlin-launcher-floating"].firstMatch
        XCTAssertTrue(assistant.waitForExistence(timeout: 15))
        assistant.tap()

        let modelTitle = label("Hanlin model settings", "הגדרות המודל של Hanlin")
        let settings = app.navigationBars[modelTitle]
        // A fresh provider configuration opens this sheet automatically.
        if !settings.waitForExistence(timeout: 5) {
            let model = app.buttons["gsd.assistant.model"].firstMatch
            XCTAssertTrue(model.waitForExistence(timeout: 5))
            model.tap()
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        try capture(app, "12-hanlin-model-settings")

        let providerName = label("Provider", "ספק")
        let provider = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", providerName)).firstMatch
        if provider.exists {
            provider.tap()
        } else {
            let currentProvider = app.buttons["OpenRouter"].firstMatch
            XCTAssertTrue(currentProvider.waitForExistence(timeout: 5), "Provider picker is not reachable")
            currentProvider.tap()
        }
        let plan = app.buttons[label("ChatGPT plan", "מכסת ChatGPT")].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["OpenRouter"].exists, "OpenRouter option must remain available")
        XCTAssertTrue(app.buttons["OpenAI"].exists, "OpenAI API option must remain available")
        try capture(app, "13-hanlin-provider-options")
        plan.tap()

        let accountSettings = app.buttons["hanlin.chatgpt.settings"]
        XCTAssertTrue(accountSettings.waitForExistence(timeout: 5))
        XCTAssertEqual(accountSettings.label, label("Continue with ChatGPT", "המשך עם ChatGPT"))
        accountSettings.tap()
        XCTAssertTrue(app.navigationBars[label("ChatGPT account", "חשבון ChatGPT")].waitForExistence(timeout: 5))
        let status = app.descendants(matching: .any).matching(identifier: "chatgpt.account.status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        try capture(app, "14-chatgpt-account-diagnostic-before-assertion")
        XCTAssertEqual(status.label, label(
            "Continue with ChatGPT to use your plan for eligible AI requests.",
            "יש לבחור ״המשך עם ChatGPT״ כדי להשתמש במכסה שלך עבור בקשות AI הזכאיות לכך."))
        let continueButton = app.buttons["chatgpt.continue"]
        XCTAssertTrue(continueButton.exists)
        XCTAssertEqual(continueButton.label, label("Continue with ChatGPT", "המשך עם ChatGPT"))
        XCTAssertFalse(app.alerts[label("You're using your ChatGPT plan", "השימוש נעשה במכסת ChatGPT שלך")].exists,
                       "An unauthenticated fixture must not claim active ChatGPT plan use")
        try capture(app, "14-chatgpt-account-before-consent")
        // The actual authorization button is intentionally not activated.
        app.buttons[label("Done", "סיום")].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        app.buttons[label("Cancel", "ביטול")].firstMatch.tap()

        XCTAssertTrue(app.staticTexts[label("Task AI assistant", "עוזר המשימות")].waitForExistence(timeout: 5))
        try capture(app, "15-hanlin-assistant")
        let menu = app.buttons["hanlin-composer-general-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let mcp = app.buttons["gsd.assistant.mcp"]
        XCTAssertTrue(mcp.waitForExistence(timeout: 5))
        mcp.tap()
        XCTAssertTrue(app.navigationBars[label("ChatGPT and GSD Cloud", "ChatGPT ו־GSD Cloud")].waitForExistence(timeout: 5))
        let plugin = app.links[label("Open GSD Tasks in ChatGPT", "פתיחת GSD Tasks ב־ChatGPT")].firstMatch
        let pluginButton = app.buttons[label("Open GSD Tasks in ChatGPT", "פתיחת GSD Tasks ב־ChatGPT")].firstMatch
        XCTAssertTrue(plugin.exists || pluginButton.exists, "Cloud plugin connection entry is missing")
        try capture(app, "16-cloud-plugin-connection")
        app.buttons[label("Done", "סיום")].firstMatch.tap()

        let actionPanel = app.descendants(matching: .any).matching(identifier: "morphing-action-panel").firstMatch
        XCTAssertTrue(actionPanel.waitForNonExistence(timeout: 5),
                      "Choosing MCP must dismiss the original composer action panel")

        // The user's requested chat-only surface must not expose a duplicate
        // task-manager toolbar. The real tool result below is the entry point.
        XCTAssertFalse(app.buttons["gsd.assistant.workspace"].exists)
        let workspace = app.descendants(matching: .any).matching(identifier: "task-workspace").firstMatch
        XCTAssertFalse(workspace.exists, "A task workspace must not appear before a tool result")

        // Send through the real composer. The provider fixture requests create_task,
        // consumes its actual result ID, then requests show_task_workspace. It cannot
        // return final text until both real tool results satisfy its strict contract.
        let prompt = app.descendants(matching: .any).matching(identifier: "gsd.assistant.prompt").firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 10))
        prompt.tap()
        prompt.typeText("Create the Hanlin native workspace acceptance task and show it in a table.")
        // typeText can finish before the software keyboard moves the composer.
        // A stable interval also rejects immediate repeated predicate evaluations.
        let inputReadinessTimeout: TimeInterval = 10
        let minimumStableInterval: TimeInterval = 0.25
        let inputDeadline = ProcessInfo.processInfo.systemUptime + inputReadinessTimeout
        var previousInputFrames: [CGRect] = []
        var inputStableSince: TimeInterval?
        let inputReady = XCTNSPredicateExpectation(
            predicate: NSPredicate { object, _ in
                guard ProcessInfo.processInfo.systemUptime < inputDeadline,
                      let application = object as? XCUIApplication else { return false }
                let keyboard = application.keyboards.firstMatch
                let send = application.buttons["gsd.assistant.send"]
                guard keyboard.exists, send.exists, send.isEnabled, send.isHittable else {
                    previousInputFrames = []
                    inputStableSince = nil
                    return false
                }
                let viewport = application.frame
                let frames = [keyboard.frame, send.frame]
                guard ([viewport] + frames).allSatisfy({ frame in
                    [frame.origin.x, frame.origin.y, frame.width, frame.height].allSatisfy { $0.isFinite }
                        && !frame.isEmpty && frame.intersects(viewport)
                }) else {
                    previousInputFrames = []
                    inputStableSince = nil
                    return false
                }
                let now = ProcessInfo.processInfo.systemUptime
                guard now < inputDeadline else { return false }
                if frames == previousInputFrames, let since = inputStableSince {
                    return now - since >= minimumStableInterval
                }
                previousInputFrames = frames
                inputStableSince = now
                return false
            }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [inputReady], timeout: inputReadinessTimeout), .completed,
                       "The software keyboard and Send button must settle before sending")
        app.buttons["gsd.assistant.send"].tap()
        let approval = app.buttons["gsd.assistant.allow-change"].firstMatch
        XCTAssertTrue(approval.waitForExistence(timeout: 20), "The real host write must request consent")
        try capture(app, "18-hanlin-create-approval")
        approval.tap()
        let ready = app.textViews["Hanlin native workspace ready."].firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 30), "The original SDK did not consume both real tool results")
        XCTAssertFalse(actionPanel.exists, "Sending must keep the original composer action panel collapsed")
        let expand = app.buttons["gsd.assistant.expand-workspace"].firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 10), "The real show_task_workspace result did not render its card")
        let conversation = app.scrollViews["gsd.assistant.conversation"].firstMatch
        XCTAssertTrue(conversation.exists)
        for _ in 0..<6 where !expand.isHittable { conversation.swipeUp() }
        XCTAssertTrue(expand.isHittable)
        let createdTitle = "Hanlin native workspace acceptance"
        let inlineCreated = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "task-workspace.open.", createdTitle)).firstMatch
        XCTAssertTrue(inlineCreated.waitForExistence(timeout: 10))
        XCTAssertTrue(inlineCreated.isHittable, "The embedded card must expose its real task together with Expand")
        let canonicalTaskIdentifier = inlineCreated.identifier
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Sending a task request must release the composer keyboard")
        try capture(app, "19-hanlin-real-tool-workspace-card")
        expand.tap()
        let expandedWorkspace = app.descendants(matching: .any)["gsd.task-workspace.expanded"].firstMatch
        XCTAssertTrue(expandedWorkspace.waitForExistence(timeout: 10), "The actual expanded workspace must be presented")
        // The inline card deliberately retains the same canonical task. Scope the
        // lookup to the full-screen workspace instead of its obscured inline copy.
        let created = expandedWorkspace.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "task-workspace.open.", createdTitle)).firstMatch
        XCTAssertTrue(created.waitForExistence(timeout: 10), "The expanded card lost the actual created task")
        XCTAssertEqual(created.identifier, canonicalTaskIdentifier,
                       "Expanding must retain the exact canonical task ID from the tool result")
        let expandedTaskReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: created)
        XCTAssertEqual(XCTWaiter.wait(for: [expandedTaskReady], timeout: 10), .completed,
                       "The expanded canonical task must become interactive after presentation")
        try capture(app, "20-hanlin-expanded-created-task")
        created.tap()
        let editor = app.textFields["editor-title"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertEqual(editor.value as? String, createdTitle, "The card must open the canonical created task")
        try capture(app, "21-hanlin-created-task-canonical-editor")
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(expandedWorkspace.waitForExistence(timeout: 10))
        // Keep the original create/cancel check, now inside the tool-requested expanded workspace.
        expandedWorkspace.buttons["task-workspace.create"].tap()
        XCTAssertTrue(app.textFields["editor-title"].waitForExistence(timeout: 10))
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(expandedWorkspace.waitForExistence(timeout: 10))
        expandedWorkspace.buttons[label("Close", "סגירה")].firstMatch.tap()
        XCTAssertFalse(app.buttons["gsd.assistant.workspace"].exists)
        app.buttons["hanlin-presentation-close"].tap()
        XCTAssertTrue(assistant.waitForExistence(timeout: 10))
        app.terminate()
    }

    /// Uses the existing real widget view harness. This proves rendered strings
    /// and layout, not the separate SpringBoard WidgetKit timeline lifecycle.
    func test03LocalizedWidgetView() throws {
        let app = application(demo: false)
        app.launchArguments.insert("--demo-home", at: 0)
        app.launch()
        let screen = app.descendants(matching: .any).matching(identifier: "demo-home-screen").firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 15))
        let heading = app.staticTexts[label("Today's Focus", "המיקוד להיום")].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 10), "Widget header was not localized")
        let overdue = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@", label("overdue", "באיחור"))).firstMatch
        XCTAssertTrue(overdue.exists, "Widget due-state accessibility text was not localized")
        try capture(app, "11-widget-view")
        app.terminate()
    }

    @MainActor
    /// Fresh-provider setup can open automatically. This gate closes it first
    /// and then requires the original bottom Model button itself to open settings.
    func testOriginalModelControlOpensSettingsManuallyAcrossLauncherStyles() throws {
        continueAfterFailure = false
        for (style, launcherID) in [
            ("toolbarCapsule", "hanlin-launcher-toolbar"),
            ("floatingCapsule", "hanlin-launcher-floating"),
            ("quickComposer", "hanlin-launcher-quick")
        ] {
            let app = application(demo: true)
            app.launchArguments += ["--gsd-native-hanlin-fixture", "-gsd.hanlin.launcherStyle", style]
            app.launch()
            defer { app.terminate() }
            let launcher = app.buttons[launcherID].firstMatch
            XCTAssertTrue(launcher.waitForExistence(timeout: 20) && launcher.isHittable)
            launcher.tap()
            if style == "quickComposer" {
                let ask = app.buttons[label("Ask Hanlin", "שאל את Hanlin")].firstMatch
                XCTAssertTrue(ask.waitForExistence(timeout: 5) && ask.isHittable)
                ask.tap()
            }
            let settings = app.navigationBars[label("Hanlin model settings", "הגדרות המודל של Hanlin")]
            if settings.waitForExistence(timeout: 5) {
                settings.buttons[label("Cancel", "ביטול")].tap()
            }
            XCTAssertTrue(settings.waitForNonExistence(timeout: 5),
                          "Automatic provider setup must be closed before testing manual input.")
            let draft = app.descendants(matching: .any).matching(identifier: "gsd.assistant.prompt").firstMatch
            XCTAssertTrue(draft.waitForExistence(timeout: 10))
            let panel = app.descendants(matching: .any).matching(identifier: "morphing-action-panel").firstMatch
            XCTAssertFalse(panel.exists, "The first manual opening must start with the original action panel closed.")

            for expanded in [false, true] {
                if expanded {
                    let plus = app.buttons["hanlin-composer-general-menu"].firstMatch
                    XCTAssertTrue(plus.waitForExistence(timeout: 5) && plus.isHittable)
                    plus.tap()
                    XCTAssertTrue(panel.waitForExistence(timeout: 5))
                    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5),
                                  "The original panel-opening action must leave the editor unfocused.")
                }
                let matches = app.buttons.matching(identifier: "gsd.assistant.model")
                XCTAssertEqual(matches.count, 1, "Only the original Model control may satisfy this gate.")
                let model = matches.element(boundBy: 0)
                XCTAssertTrue(model.waitForExistence(timeout: 5) && model.isEnabled && model.isHittable)
                XCTAssertGreaterThanOrEqual(model.frame.width, 44)
                XCTAssertGreaterThanOrEqual(model.frame.height, 44)
                XCTAssertTrue(app.frame.contains(model.frame))
                let state = expanded ? "expanded" : "collapsed"
                let observation: [String: Any] = [
                    "style": style, "panelState": state, "modelFrame": captureFrame(model.frame),
                    "windowFrame": captureFrame(app.frame), "keyboardVisibleBeforeTap": app.keyboards.firstMatch.exists,
                    "modelControlCount": matches.count, "settingsAbsentBeforeTap": !settings.exists
                ]
                let data = try JSONSerialization.data(withJSONObject: observation, options: [.sortedKeys])
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
                attachment.name = "original-model-target-" + style + "-" + state
                attachment.lifetime = .keepAlways
                add(attachment)
                try capture(app, "manual-model-before-" + style + "-" + state)
                XCTAssertFalse(settings.exists)
                model.tap()
                XCTAssertTrue(settings.waitForExistence(timeout: 5),
                              "The real Model button must open the original settings; focusing the editor cannot pass.")
                try capture(app, "manual-model-settings-" + style + "-" + state)
                settings.buttons[label("Cancel", "ביטול")].tap()
                XCTAssertTrue(settings.waitForNonExistence(timeout: 5))
                XCTAssertTrue(draft.waitForExistence(timeout: 5))
            }
            let close = app.buttons["hanlin-presentation-close"]
            XCTAssertTrue(close.waitForExistence(timeout: 5) && close.isHittable)
            close.tap()
            XCTAssertTrue(draft.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    func testOriginalHanlinLauncherModesAndDraftHandoff() throws {
        continueAfterFailure = false
        for (style, identifier) in [
            ("toolbarCapsule", "hanlin-launcher-toolbar"),
            ("floatingCapsule", "hanlin-launcher-floating"),
            ("quickComposer", "hanlin-launcher-quick")
        ] {
            let app = application(demo: true)
            app.launchArguments += ["--gsd-native-hanlin-fixture", "-gsd.hanlin.launcherStyle", style]
            app.launch()
            let settings = app.navigationBars[label("Hanlin model settings", "הגדרות המודל של Hanlin")]
            let closedPrompt = app.descendants(matching: .any)
                .matching(identifier: "gsd.assistant.prompt").firstMatch
            let launch = app.buttons[identifier].firstMatch
            XCTAssertTrue(launch.waitForExistence(timeout: 20), style)
            XCTAssertTrue(launch.isHittable)
            XCTAssertEqual(app.buttons.matching(identifier: identifier).count, 1)
            XCTAssertFalse(settings.exists,
                           "A closed original Hanlin host must not open model setup")
            XCTAssertFalse(closedPrompt.exists,
                           "A closed original Hanlin host must not mount its chat")
            launch.tap()
            if style == "quickComposer" {
                let quick = app.textFields["hanlin-quick-field"]
                XCTAssertTrue(quick.waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["hanlin-quick-send"].exists)
                // Open the chat from the actual SDK quick field; never send to a paid provider.
                let ask = app.buttons[label("Ask Hanlin", "שאל את Hanlin")].firstMatch
                XCTAssertTrue(ask.isHittable)
                ask.tap()
            }
            if settings.waitForExistence(timeout: 5) {
                app.buttons[label("Cancel", "ביטול")].firstMatch.tap()
            }
            let close = app.buttons["hanlin-presentation-close"]
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["gsd.assistant.workspace"].exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "hanlin.dashboard").firstMatch.exists)
            let draft = app.descendants(matching: .any).matching(identifier: "gsd.assistant.prompt").firstMatch
            XCTAssertTrue(draft.waitForExistence(timeout: 10))
            draft.tap()
            draft.typeText("Draft preserved 123")
            XCTAssertTrue((draft.value as? String)?.contains("Draft preserved 123") == true)
            let switcher = app.buttons["hanlin-presentation-switch"]
            if UIDevice.current.userInterfaceIdiom == .pad {
                XCTAssertTrue(switcher.waitForExistence(timeout: 5), "Regular iPad must offer the original inspector switch")
                switcher.tap()
                let inspector = app.descendants(matching: .any).matching(identifier: "hanlin-native-inspector").firstMatch
                XCTAssertTrue(inspector.waitForExistence(timeout: 10))
                XCTAssertTrue((draft.value as? String)?.contains("Draft preserved 123") == true)
                XCTAssertTrue(switcher.waitForExistence(timeout: 5))
                switcher.tap()
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "hanlin-native-sheet").firstMatch.waitForExistence(timeout: 10))
                XCTAssertTrue((draft.value as? String)?.contains("Draft preserved 123") == true)
            } else {
                XCTAssertFalse(switcher.exists, "Compact phone must remain in the native sheet")
            }
            let evidence = XCTAttachment(screenshot: app.screenshot())
            evidence.name = "Original Hanlin " + style
            evidence.lifetime = .keepAlways
            add(evidence)
            close.tap()
            XCTAssertTrue(launch.waitForExistence(timeout: 10))
            XCTAssertTrue(launch.isHittable)
            XCTAssertTrue(closedPrompt.waitForNonExistence(timeout: 5),
                          "Closing the original host must unmount its chat")
            XCTAssertFalse(settings.exists,
                           "Closing the original host must not reopen model setup")
            if UIDevice.current.userInterfaceIdiom == .phone {
                try navigate(app, label("Browse", "עיון"))
                let browseList = app.descendants(matching: .any).matching(identifier: "browse-list").firstMatch
                let lastRow = app.buttons["browse-view-ready-to-work"].firstMatch
                XCTAssertTrue(browseList.waitForExistence(timeout: 5))
                XCTAssertTrue(launch.waitForExistence(timeout: 5))
                let recurring = app.buttons["browse-view-recurring"].firstMatch
                revealBrowseRow(recurring, in: browseList, clearOf: launch)
                let recurringFrame = recurring.frame
                let launcherFrame = launch.frame
                let clearance: [String: Any] = [
                    "style": style, "canonicalViewID": "recurring",
                    "recurringFrame": captureFrame(recurringFrame),
                    "launcherFrame": captureFrame(launcherFrame),
                    "nativeListFrame": captureFrame(browseList.frame)
                ]
                let clearanceData = try JSONSerialization.data(withJSONObject: clearance,
                                                               options: [.sortedKeys])
                let clearanceEvidence = XCTAttachment(data: clearanceData, uniformTypeIdentifier: "public.json")
                clearanceEvidence.name = "original-" + style + "-browse-recurring-clearance"
                clearanceEvidence.lifetime = .keepAlways
                add(clearanceEvidence)
                XCTAssertTrue(recurring.exists && recurring.isHittable,
                              style + " must keep Recurring Tasks reachable")
                XCTAssertFalse(recurringFrame.intersects(launcherFrame),
                               style + " must not cover Recurring Tasks")
                XCTAssertEqual(accessibilityTextWithoutBidiControls(recurring.label),
                               label("Recurring Tasks, 1 tasks", "משימות חוזרות, מספר המשימות: 1"))
                revealBrowseRow(lastRow, in: browseList, clearOf: launch)
                let finalRowFrame = lastRow.frame
                let finalLauncherFrame = launch.frame
                let finalListFrame = browseList.frame
                let finalClearance: [String: Any] = [
                    "style": style, "canonicalViewID": "ready-to-work",
                    "rowFrame": captureFrame(finalRowFrame),
                    "launcherFrame": captureFrame(finalLauncherFrame),
                    "nativeListFrame": captureFrame(finalListFrame)
                ]
                let finalData = try JSONSerialization.data(withJSONObject: finalClearance, options: [.sortedKeys])
                let finalEvidence = XCTAttachment(data: finalData, uniformTypeIdentifier: "public.json")
                finalEvidence.name = "original-" + style + "-browse-final-row-clearance"
                finalEvidence.lifetime = .keepAlways
                add(finalEvidence)
                XCTAssertTrue(lastRow.exists && lastRow.isHittable, style + " must keep the last row reachable")
                XCTAssertFalse(finalRowFrame.intersects(finalLauncherFrame), style + " must not cover the last row")
                if style == "toolbarCapsule" {
                    XCTAssertFalse(app.buttons["hanlin-launcher-floating"].exists)
                    XCTAssertFalse(app.buttons["hanlin-launcher-quick"].exists)
                } else {
                    XCTAssertGreaterThan(finalListFrame.maxY, finalLauncherFrame.maxY,
                                         "Floating launchers must not reserve a fixed viewport strip")
                }
                try capture(app, "original-" + style + "-browse-last-row")
                lastRow.tap()
                XCTAssertTrue(app.navigationBars[label("Ready to Work", "זמינות לביצוע")]
                    .waitForExistence(timeout: 8), style + " must open the final row's real destination")
            }
            app.terminate()
        }
    }

    /// A real-UI regression: compare the same card-center action in all three
    /// original launcher placements. Every failed mode remains an XCTest failure;
    /// continuing only lets each independent placement report its actual outcome.
    func testMatrixCardCenterOpensEditorWithOriginalLauncherStyles() throws {
        continueAfterFailure = true
        var observations: [[String: Any]] = []
        defer {
            if let data = try? JSONSerialization.data(withJSONObject: observations, options: [.sortedKeys]) {
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
                attachment.name = "matrix-card-launcher-style-observations"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        for (style, launcherID) in [
            ("floatingCapsule", "hanlin-launcher-floating"),
            ("toolbarCapsule", "hanlin-launcher-toolbar"),
            ("quickComposer", "hanlin-launcher-quick")
        ] {
            let app = application(demo: true)
            app.launchArguments += ["-gsd.hanlin.launcherStyle", style]
            app.launch()
            defer { app.terminate() }
            try navigate(app, label("Matrix", "מטריצה"))
            let card = app.buttons["task-card-demo-deck"].firstMatch
            try requireAcceptance(card.waitForExistence(timeout: 15), "The real Matrix fixture card is absent")
            if UIDevice.current.userInterfaceIdiom == .pad {
                _ = try navigation(app, label("Settings", "הגדרות"))
                _ = try navigation(app, label("Matrix", "מטריצה"))
            }
            try app.performAccessibilityAudit(for: [.sufficientElementDescription])
            XCTAssertTrue(app.buttons[launcherID].firstMatch.waitForExistence(timeout: 5))
            let frame = card.frame
            let hittable = card.isHittable
            try capture(app, "matrix-center-" + style + "-before")
            XCTAssertTrue(hittable, "The actual card must be hittable before the ordinary tap")
            card.tap()
            let cancel = app.buttons["editor-cancel"]
            let opened = cancel.waitForExistence(timeout: 8)
            observations.append([
                "style": style, "canonicalTaskID": "demo-deck",
                "cardFrame": [frame.minX, frame.minY, frame.width, frame.height],
                "cardHittableBeforeTap": hittable, "ordinaryCardTapOpenedEditor": opened
            ])
            try capture(app, "matrix-center-" + style + "-after")
            XCTAssertTrue(opened, style + " must open the original editor from the actual task card")
            // Diagnostic branch only: the original primary deadline and failure
            // are already recorded above. This cannot rescue the acceptance result.
            if !opened, language == "en",
               ProcessInfo.processInfo.environment["GSD_MATRIX_POST_FAILURE_MENU_PROBE"] == "1" {
                observations[observations.count - 1]["postFailureMenuProbe"] =
                    try matrixPostFailureMenuProbe(app, card: card, style: style)
            }
            if opened {
                XCTAssertEqual(app.textFields["editor-title"].value as? String, "Finish the Q3 board deck")
                cancel.tap()
                XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
                if UIDevice.current.userInterfaceIdiom == .pad {
                    try verifyBottomMatrixCardReachable(app, launcherID: launcherID, style: style)
                }
            }
        }
    }

    /// Executes once after the ordinary tap has already failed its original
    /// deadline. Uses the existing native card menu and the same real editor.
    /// It adds no app callback, gesture, state, logging, or alternate editor.
    private func matrixPostFailureMenuProbe(
        _ app: XCUIApplication, card: XCUIElement, style: String
    ) throws -> [String: Any] {
        let cancel = app.buttons["editor-cancel"]
        var probe: [String: Any] = [
            "scope": "DIAGNOSTIC_ONLY_PRIMARY_GATE_FAILED",
            "canonicalTaskID": "demo-deck",
            "primaryDeadlineSeconds": 8,
            "probeStartedAtUptime": ProcessInfo.processInfo.systemUptime
        ]
        let lateEditor = cancel.exists
        probe["editorAppearedAfterPrimaryDeadlineBeforeProbe"] = lateEditor
        if lateEditor {
            probe["lateEditorTitle"] = app.textFields["editor-title"].value as? String ?? "<missing>"
            try capture(app, "matrix-post-failure-" + style + "-late-editor")
            return probe
        }

        probe["cardStillExists"] = card.exists
        guard card.exists else { return probe }
        probe["cardStillHittable"] = card.isHittable
        // The existing helper reports its actual selected branch; a separate
        // visibility query must not infer whether a context press already ran.
        probe["originalMenuEntry"] = card.openCardMenu()
        let completeVisible = app.buttons["Complete"].waitForExistence(timeout: 5)
        let deleteVisible = app.buttons["Delete"].exists
        probe["originalCompleteActionVisible"] = completeVisible
        probe["originalDeleteActionVisible"] = deleteVisible
        try capture(app, "matrix-post-failure-" + style + "-original-menu")
        guard completeVisible && deleteVisible else {
            probe["editorVisibleAfterOriginalMenuEntry"] = cancel.exists
            // A second diagnostic path is allowed only after both original
            // tap paths have already failed. It never changes the primary result.
            if !completeVisible, !deleteVisible, !cancel.exists,
               probe["originalMenuEntry"] as? String == "existing-more-actions-button",
               ProcessInfo.processInfo.environment["GSD_MATRIX_POST_FAILURE_CONTEXT_PROBE"] == "1" {
                probe["postFailureContextMenuProbe"] =
                    try matrixPostFailureContextMenuProbe(app, card: card, style: style)
            }
            return probe
        }

        let editCandidates = app.buttons.matching(identifier: "Edit")
            .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        probe["hittableOriginalEditActionCount"] = editCandidates.count
        guard editCandidates.count == 1 else { return probe }
        let edit = editCandidates[0]
        let frame = edit.frame
        probe["originalEditActionFrame"] = [frame.minX, frame.minY, frame.width, frame.height]
        edit.tap()
        let opened = cancel.waitForExistence(timeout: 8)
        probe["originalMenuEditOpenedEditor"] = opened
        if opened {
            let title = app.textFields["editor-title"].value as? String ?? "<missing>"
            probe["originalMenuEditorTitle"] = title
            probe["originalMenuOpenedSameCanonicalTask"] = title == "Finish the Q3 board deck"
        }
        try capture(app, "matrix-post-failure-" + style + "-after-original-edit")
        probe["probeFinishedAtUptime"] = ProcessInfo.processInfo.systemUptime
        return probe
    }

    /// Tests the existing native contextMenu after the primary tap and original
    /// More actions tap have both failed. Exactly one existing one-second press.
    private func matrixPostFailureContextMenuProbe(
        _ app: XCUIApplication, card: XCUIElement, style: String
    ) throws -> [String: Any] {
        let cancel = app.buttons["editor-cancel"]
        var probe: [String: Any] = [
            "scope": "DIAGNOSTIC_ONLY_BOTH_ORIGINAL_TAPS_FAILED",
            "canonicalTaskID": "demo-deck",
            "primaryDeadlineSeconds": 8,
            "contextPressDurationSeconds": 1,
            "probeStartedAtUptime": ProcessInfo.processInfo.systemUptime
        ]
        let lateEditor = cancel.exists
        let priorMenuVisible = app.buttons["Complete"].exists || app.buttons["Delete"].exists
        probe["editorVisibleBeforeContextPress"] = lateEditor
        probe["originalMenuVisibleBeforeContextPress"] = priorMenuVisible
        probe["cardStillExists"] = card.exists
        probe["cardStillHittable"] = card.exists && card.isHittable
        guard !lateEditor, !priorMenuVisible, card.exists, card.isHittable else { return probe }
        let frame = card.frame
        probe["cardFrameBeforeContextPress"] = [frame.minX, frame.minY, frame.width, frame.height]
        try capture(app, "matrix-post-failure-" + style + "-before-original-context")
        // SavedFlowTests already uses this same native context-menu gesture
        // when More actions is absent; here it is an explicitly separate probe.
        card.press(forDuration: 1)
        probe["contextPressPerformed"] = true
        let completeVisible = app.buttons["Complete"].waitForExistence(timeout: 5)
        let deleteVisible = app.buttons["Delete"].exists
        let editorBeforeEdit = cancel.exists
        probe["originalCompleteActionVisible"] = completeVisible
        probe["originalDeleteActionVisible"] = deleteVisible
        probe["editorVisibleAfterContextPressBeforeEdit"] = editorBeforeEdit
        try capture(app, "matrix-post-failure-" + style + "-original-context-menu")
        guard completeVisible, deleteVisible, !editorBeforeEdit else { return probe }
        let edits = app.buttons.matching(identifier: "Edit")
            .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        probe["hittableOriginalEditActionCount"] = edits.count
        guard edits.count == 1 else { return probe }
        let editFrame = edits[0].frame
        probe["originalEditActionFrame"] = [editFrame.minX, editFrame.minY, editFrame.width, editFrame.height]
        edits[0].tap()
        let opened = cancel.waitForExistence(timeout: 8)
        probe["originalContextMenuEditOpenedEditor"] = opened
        if opened {
            let title = app.textFields["editor-title"].value as? String ?? "<missing>"
            probe["originalContextMenuEditorTitle"] = title
            probe["originalContextMenuOpenedSameCanonicalTask"] = title == "Finish the Q3 board deck"
        }
        try capture(app, "matrix-post-failure-" + style + "-after-original-context-edit")
        probe["probeFinishedAtUptime"] = ProcessInfo.processInfo.systemUptime
        return probe
    }

    /// Scroll the actual outer matrix through its inter-column gap, leaving each
    /// bounded quadrant's independent scroll position intact. The final card must
    /// be fully visible, clear of the original launcher, and open its real editor.
    private func verifyBottomMatrixCardReachable(_ app: XCUIApplication,
                                                 launcherID: String, style: String) throws {
        let identifier = "task-card-demo-downloads"
        let card = app.buttons[identifier].firstMatch
        try requireAcceptance(card.waitForExistence(timeout: 10),
                              "The last canonical card in the bottom quadrant is absent")
        let ancestors = app.scrollViews.containing(.button, identifier: identifier)
            .allElementsBoundByIndex
        guard let outer = ancestors.max(by: { $0.frame.height < $1.frame.height }) else {
            try requireAcceptance(false, "The original matrix scroll container is absent")
            return
        }
        let launcher = app.buttons[launcherID].firstMatch
        for _ in 0..<4 {
            let viewport = outer.frame.intersection(app.frame).insetBy(dx: 0, dy: 4)
            if viewport.contains(card.frame) && card.isHittable
                && !card.frame.intersects(launcher.frame) { break }
            let columns = outer.scrollViews.allElementsBoundByIndex.map(\.frame)
                .filter { $0.width > 0 && $0.width < outer.frame.width / 2 }
            guard let left = columns.min(by: { $0.minX < $1.minX }),
                  let right = columns.max(by: { $0.minX < $1.minX }),
                  right.minX > left.maxX else {
                try requireAcceptance(false, "Both original matrix columns are required for scrolling")
                return
            }
            let x = (left.maxX + right.minX) / 2
            let startY = viewport.maxY - 48
            let endY = max(viewport.minY + 48, startY - 300)
            let origin = outer.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: x - outer.frame.minX,
                                                   dy: startY - outer.frame.minY))
            let end = origin.withOffset(CGVector(dx: x - outer.frame.minX,
                                                 dy: endY - outer.frame.minY))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertEqual(app.buttons.matching(identifier: identifier).count, 1)
        XCTAssertTrue(outer.frame.intersection(app.frame).contains(card.frame),
                      "The complete last card must be visible after native scrolling")
        XCTAssertFalse(card.frame.intersects(launcher.frame),
                       "The original launcher must not cover the final task card")
        XCTAssertTrue(card.isHittable)
        if style != "toolbarCapsule" {
            XCTAssertGreaterThanOrEqual(outer.frame.maxY, launcher.frame.maxY,
                "The original scroll viewport must extend behind the floating launcher")
        }
        try capture(app, "matrix-last-card-" + style)
        card.tap()
        let cancel = app.buttons["editor-cancel"]
        try requireAcceptance(cancel.waitForExistence(timeout: 8),
                              "The last Matrix card did not open its canonical editor")
        XCTAssertEqual(app.textFields["editor-title"].value as? String, "Sort the downloads folder")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
    }

    private func revealBrowseRow(_ row: XCUIElement, in list: XCUIElement,
                                 clearOf launcher: XCUIElement) {
        for _ in 0..<4 {
            let frame = row.exists ? row.frame : CGRect.null
            if row.isHittable && !frame.intersects(launcher.frame) { return }
            // Returning from the last row can leave a prior row above the viewport.
            // Use observed geometry to scroll back instead of pushing it farther away.
            if !frame.isNull && frame.minY < list.frame.minY {
                list.swipeDown()
            } else {
                list.swipeUp()
            }
        }
    }

    private func pasteCloudPassword(_ value: String, into field: XCUIElement,
                                    after previousField: XCUIElement? = nil) throws {
        // A fresh simulator's pasteboard service can reject its first write.
        // Verify delivery on both sides of the standard paste gesture before
        // proceeding; do not mistake a secure field's placeholder for input.
        let pasteboard = UIPasteboard.general
        defer { pasteboard.items = [] }
        for attempt in 0..<3 {
            pasteboard.setItems([["public.utf8-plain-text": value]], options: [
                .localOnly: true, .expirationDate: Date().addingTimeInterval(300)
            ])
            let clipboardReady = XCTNSPredicateExpectation(
                predicate: NSPredicate { object, _ in
                    (object as? UIPasteboard)?.string == value
                }, object: pasteboard)
            guard XCTWaiter.wait(for: [clipboardReady], timeout: 5) == .completed else { continue }
            try requireAcceptance(field.waitForExistence(timeout: 5),
                                  "Native secure input disappeared before paste")
            try requireAcceptance(field.wait(for: \.isHittable, toEqual: true, timeout: 5),
                                  "Native secure input is obscured before paste")
            // Native Tab transfers focus from the password to its confirmation
            // without an additional out-of-process AutoFill overlay tap.
            // If keyboard traversal does not deliver input, the next attempt
            // uses the original physical tap. Never select-all an empty field:
            // it can summon the text-edit overlay and stall XCTest animations.
            if attempt == 0, let previousField {
                previousField.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: [])
            } else {
                field.tap()
            }
            if let entered = field.value as? String,
               !entered.isEmpty, entered != field.placeholderValue {
                field.typeKey("a", modifierFlags: .command)
            }
            field.typeKey("v", modifierFlags: .command)
            let inputReady = XCTNSPredicateExpectation(
                predicate: NSPredicate { object, _ in
                    guard let input = object as? XCUIElement,
                          let entered = input.value as? String else { return false }
                    return entered != input.placeholderValue && entered.count == value.count
                }, object: field)
            if XCTWaiter.wait(for: [inputReady], timeout: 8) == .completed { return }
        }
        try requireAcceptance(false, "Generated fixture password did not reach the native secure input")
    }

    func test02CloudChangesArriveAfterClosedAppAndLocalChangesUpload() async throws {
        guard ProcessInfo.processInfo.environment["GSD_CLOUD_SYSTEM_TEST"] == "1" else {
            throw XCTSkip("Live cloud acceptance requires explicit CI opt-in")
        }
        let base = ProcessInfo.processInfo.environment["GSD_CLOUD_TEST_BASE"] ??
            "https://torah-social.tail0a6c7d.ts.net:10000/gsd-cloud"
        let baseURL = try requireAcceptanceValue(URL(string: base), "Invalid cloud acceptance base URL")
        let fixture = CloudFixture(base: baseURL)
        // Register cleanup before any native signup work; the fixture never creates an account by API.
        addTeardownBlock { try await fixture.removeAccount() }
        let app = application(demo: false)
        app.launch()
        let skip = app.buttons[label("Skip", "דילוג")]
        if skip.waitForExistence(timeout: 5) { skip.tap() }
        try navigate(app, label("Settings", "הגדרות"))
        let open = app.buttons["gsd.cloud.open"]
        for _ in 0..<4 where !open.isHittable { app.swipeUp() }
        try requireAcceptance(open.waitForExistence(timeout: 10), "Native cloud account entry is missing")
        open.tap()
        let mode = app.segmentedControls["gsd.cloud.mode"]
        try requireAcceptance(mode.waitForExistence(timeout: 5), "Native account mode picker is missing")
        mode.buttons[label("Create account", "יצירת חשבון")].tap()
        let email = app.textFields["gsd.cloud.email"]
        try requireAcceptance(email.waitForExistence(timeout: 5), "Native cloud email field is missing")
        email.tap()
        email.typeText(fixture.email)
        let password = app.secureTextFields["gsd.cloud.password"]
        try pasteCloudPassword(fixture.password, into: password)
        let confirmation = app.secureTextFields["gsd.cloud.confirmation"]
        try requireAcceptance(confirmation.waitForExistence(timeout: 5), "Native signup confirmation is missing")
        try pasteCloudPassword(fixture.password, into: confirmation, after: password)
        let submit = app.buttons["gsd.cloud.submit"]
        try requireAcceptance(submit.label == label("Create GSD account", "יצירת חשבון GSD"), "Native signup action label is not localized")
        if !submit.wait(for: \.isEnabled, toEqual: true, timeout: 8) {
            let emailEntered = (email.value as? String) == fixture.email
            let passwordLength = (password.value as? String)?.count ?? 0
            let confirmationLength = (confirmation.value as? String)?.count ?? 0
            try requireAcceptance(false, "Valid native signup must enable submission " +
                "(email entered: \(emailEntered), secure field lengths: \(passwordLength), \(confirmationLength))")
        }
        for _ in 0..<3 where !submit.isHittable { app.swipeUp() }
        try requireAcceptance(submit.isHittable, "Native signup action is obscured")
        submit.tap()
        try requireAcceptance(email.waitForNonExistence(timeout: 30), "Native cloud signup did not finish")
        let signedIn = app.descendants(matching: .any).matching(identifier: "gsd.cloud.signed-in").firstMatch
        try requireAcceptance(signedIn.waitForExistence(timeout: 10), "Native signup did not establish a session")
        try capture(app, "08-account-created")
        // Authenticate only the account just created by the app, for server assertions and cleanup.
        try await fixture.authenticateExistingAccount()
        let signOut = app.buttons["gsd.cloud.sign-out"]
        try requireAcceptance(signOut.waitForExistence(timeout: 5), "Native sign-out action is missing")
        for _ in 0..<3 where !signOut.isHittable { app.swipeUp() }
        try requireAcceptance(signOut.isHittable, "Native sign-out action is obscured")
        signOut.tap()
        try requireAcceptance(signedIn.waitForNonExistence(timeout: 10), "Native sign-out did not clear the account UI")
        try requireAcceptance(open.waitForExistence(timeout: 10), "Native sign-in action did not return after sign-out")
        try capture(app, "08-account-signed-out")
        open.tap()
        try requireAcceptance(mode.waitForExistence(timeout: 5), "Native account mode picker is missing after sign-out")
        mode.buttons[label("Sign in", "התחברות")].tap()
        try requireAcceptance(email.waitForExistence(timeout: 5), "Native cloud email field is missing")
        try requireAcceptance(!confirmation.exists, "Ordinary sign-in must not require signup confirmation")
        email.tap()
        email.typeText(fixture.email)
        try pasteCloudPassword(fixture.password, into: password)
        try requireAcceptance(submit.label == label("Sign in to GSD Cloud", "התחברות ל־GSD Cloud"), "Native sign-in action label is not localized")
        try requireAcceptance(submit.isEnabled, "Valid native sign-in must enable submission")
        for _ in 0..<3 where !submit.isHittable { app.swipeUp() }
        try requireAcceptance(submit.isHittable, "Native sign-in action is obscured")
        submit.tap()
        try requireAcceptance(email.waitForNonExistence(timeout: 30), "Cloud sign-in did not finish")
        try requireAcceptance(signedIn.waitForExistence(timeout: 10), "Native sign-in did not restore the same account session")
        try capture(app, "08-account-connected")
        app.terminate()
        try requireAcceptance(app.state == .notRunning, "Server mutation must occur while native app is closed")
        let serverTitle = "Cloud closed app " + UUID().uuidString.prefix(8)
        let serverID = try await fixture.createTask(title: serverTitle)
        app.launch()
        try navigate(app, label("Matrix", "מטריצה"))
        let serverCard = app.descendants(matching: .any).matching(identifier: "task-card-" + serverID).firstMatch
        try requireAcceptance(serverCard.waitForExistence(timeout: 45), "Cloud task missing after closed-app mutation/relaunch")
        try requireAcceptance(serverCard.label.contains(serverTitle), "Closed-app task title differs from the fixture task")
        try capture(app, "09-closed-app-cloud-task")
        let localTitle = "Native upload " + UUID().uuidString.prefix(8)
        let field = app.textFields["capture-field"]
        try requireAcceptance(field.exists, "Native Matrix capture field is missing")
        field.tap()
        field.typeText(localTitle + " !!\n")
        let uploaded = try await fixture.waitForTask(title: localTitle)
        try requireAcceptance(uploaded, "Native TaskStore mutation did not reach Oracle")
        app.terminate()
        app.launch()
        try navigate(app, label("Matrix", "מטריצה"))
        let localCard = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-card-' AND label CONTAINS %@", localTitle)).firstMatch
        try requireAcceptance(localCard.waitForExistence(timeout: 30), "Local/cloud task did not persist across relaunch")
        try capture(app, "10-cloud-round-trip")

        // Delete only this same disposable account through the real native confirmation.
        try await fixture.verifyCurrentOwner()
        try navigate(app, label("Settings", "הגדרות"))
        let deleteAccount = app.buttons[label("Delete Account…", "מחיקת חשבון…")].firstMatch
        for _ in 0..<4 where !deleteAccount.isHittable { app.swipeUp() }
        try requireAcceptance(signedIn.waitForExistence(timeout: 5), "Account must be signed in before deletion")
        try requireAcceptance(deleteAccount.waitForExistence(timeout: 5), "Native account deletion is missing")
        try requireAcceptance(deleteAccount.isEnabled, "Native account deletion is disabled")
        try requireAcceptance(deleteAccount.isHittable, "Native account deletion is obscured")
        deleteAccount.tap()
        try requireAcceptance(app.staticTexts[label("Delete your account?", "למחוק את החשבון שלך?")]
            .waitForExistence(timeout: 5), "Account deletion confirmation is missing")
        let keepTasks = app.buttons[label("Delete & keep tasks on this device", "מחיקת החשבון ושמירת המשימות במכשיר")].firstMatch
        let eraseEverything = app.buttons[label("Delete & erase everything", "מחיקת החשבון וכל הנתונים")].firstMatch
        try requireAcceptance(keepTasks.waitForExistence(timeout: 5), "Keep-local-tasks choice is missing")
        try requireAcceptance(eraseEverything.waitForExistence(timeout: 5), "Erase-local-tasks choice is missing")
        try requireAcceptance(eraseEverything.isEnabled, "Erase-local-tasks choice is disabled")
        try requireAcceptance(eraseEverything.isHittable, "Erase-local-tasks choice is obscured")
        try capture(app, "17-delete-account-confirmation")
        eraseEverything.tap()
        try requireAcceptance(signedIn.waitForNonExistence(timeout: 30), "Native account deletion did not sign out")
        try requireAcceptance(open.waitForExistence(timeout: 10), "Sign-in must return after account deletion")
        try capture(app, "18-account-deleted-signed-out")
        try navigate(app, label("Matrix", "מטריצה"))
        try requireAcceptance(field.waitForExistence(timeout: 10), "Matrix did not open after account deletion")
        try requireAcceptance(serverCard.waitForNonExistence(timeout: 10), "Server-created task remains after erase")
        try requireAcceptance(localCard.waitForNonExistence(timeout: 10), "Native-created task remains after erase")
        try capture(app, "19-account-deleted-empty-matrix")
        // Public rejections prove credentials stopped working. Exact database/cascade absence
        // is independently checked on Oracle using only the sanitized owner marker below.
        try await fixture.verifyDeletionByApp()
        app.terminate()
    }
    /// Additive real-app coverage for the account Share provider wired in GSDApp.init.
    /// The host fixture writes only a pending Share file through the real GSDSnapshot producer.
    /// All credential admission, generation fetches, local writes and uploads run in the app.
    func test05AccountShareCaptureRequiresCurrentDatasetGeneration() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["GSD_SHARE_ACCOUNT_NATIVE_TEST"] == "1" else {
            throw XCTSkip("Account Share acceptance requires its explicit owned fixture")
        }
        let source = try requireAcceptanceValue(environment["GSD_SYSTEM_SURFACE_APP_SOURCE"], "Missing exact app source")
        let simulator = try requireAcceptanceValue(environment["GSD_SYSTEM_SURFACE_SIMULATOR_UDID"], "Missing owned simulator")
        let artifactPath = try requireAcceptanceValue(environment["GSD_SYSTEM_SURFACE_ARTIFACTS"], "Missing native artifacts")
        try requireAcceptance(environment["GSD_SYSTEM_SURFACE_FRESH_SIMULATOR"] == "1"
            && source.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil
            && UUID(uuidString: simulator) != nil, "Account Share requires a fresh source-bound simulator")
        let artifacts = URL(fileURLWithPath: artifactPath, isDirectory: true)
            .appendingPathComponent("share-account-generation", isDirectory: true)
        try requireAcceptance(!FileManager.default.fileExists(atPath: artifacts.path), "Native fixture evidence must be fresh")
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        let base = environment["GSD_CLOUD_TEST_BASE"] ??
            "https://torah-social.tail0a6c7d.ts.net:10000/gsd-cloud"
        let fixture = CloudFixture(base: try requireAcceptanceValue(URL(string: base), "Invalid cloud base"))
        addTeardownBlock { try await fixture.removeAccount() }
        let app = application(demo: false)
        app.launch()
        let skip = app.buttons[label("Skip", "דילוג")]
        if skip.waitForExistence(timeout: 5) { skip.tap() }
        try navigate(app, label("Settings", "הגדרות"))
        let open = app.buttons["gsd.cloud.open"]
        for _ in 0..<4 where !open.isHittable { app.swipeUp() }
        try requireAcceptance(open.waitForExistence(timeout: 10) && open.isHittable, "Native account entry is unavailable")
        open.tap()
        let mode = app.segmentedControls["gsd.cloud.mode"]
        try requireAcceptance(mode.waitForExistence(timeout: 5), "Native account mode picker is unavailable")
        mode.buttons[label("Create account", "יצירת חשבון")].tap()
        let email = app.textFields["gsd.cloud.email"]
        try requireAcceptance(email.waitForExistence(timeout: 5), "Native account email is unavailable")
        email.tap(); email.typeText(fixture.email)
        try pasteCloudPassword(fixture.password, into: app.secureTextFields["gsd.cloud.password"])
        try pasteCloudPassword(fixture.password, into: app.secureTextFields["gsd.cloud.confirmation"],
                               after: app.secureTextFields["gsd.cloud.password"])
        let submit = app.buttons["gsd.cloud.submit"]
        try requireAcceptance(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8), "Native signup cannot submit")
        for _ in 0..<3 where !submit.isHittable { app.swipeUp() }
        try requireAcceptance(submit.isHittable, "Native signup action is obscured")
        submit.tap()
        try requireAcceptance(email.waitForNonExistence(timeout: 30), "Native account creation did not finish")
        let signedIn = app.descendants(matching: .any).matching(identifier: "gsd.cloud.signed-in").firstMatch
        try requireAcceptance(signedIn.waitForExistence(timeout: 10), "Real native Keychain session is not established")
        try await fixture.authenticateExistingAccount()
        let admission = try await fixture.shareCaptureAdmission()
        let currentID = UUID().uuidString
        let staleID = UUID().uuidString
        let currentTitle = "Account share " + UUID().uuidString.prefix(8)
        let staleTitle = "Held share " + UUID().uuidString.prefix(8)
        try await fixture.requireShareTaskCount(id: currentID, title: currentTitle, count: 0)
        try await fixture.requireShareTaskCount(id: staleID, title: staleTitle, count: 0)
        app.terminate()
        try requireAcceptance(app.wait(for: .notRunning, timeout: 10), "Capture preparation requires a terminated app")
        let seeded = try shareAccountCheckpoint("seed-current", artifacts: artifacts, source: source,
            simulator: simulator, owner: admission.owner, generation: admission.generation,
            taskID: currentID, title: currentTitle)
        try requireAcceptance(seeded["canonicalTaskAbsent"] as? Bool == true
            && seeded["pendingCaptureWrittenByRealProducer"] as? Bool == true,
            "The positive capture must begin only in the real Share outbox")
        app.launch()
        try navigate(app, label("Matrix", "מטריצה"))
        let currentCard = app.descendants(matching: .any).matching(identifier: "task-card-" + currentID).firstMatch
        try requireAcceptance(currentCard.waitForExistence(timeout: 45)
            && currentCard.label.contains(currentTitle), "The real foreground drain did not materialize the account capture")
        try await fixture.waitForExactShareTask(id: currentID, title: currentTitle)
        try shareAccountScreenshot(app, artifacts: artifacts, name: "01-current-generation-applied")
        app.terminate()
        try requireAcceptance(app.wait(for: .notRunning, timeout: 10), "Canonical verification requires a terminated app")
        let applied = try shareAccountCheckpoint("verify-applied", artifacts: artifacts, source: source,
            simulator: simulator, owner: admission.owner, generation: admission.generation,
            taskID: currentID, title: currentTitle)
        try requireAcceptance(applied["canonicalTaskMatches"] as? Bool == true
            && applied["pendingCaptureAbsent"] as? Bool == true && applied["inFlightCaptureAbsent"] as? Bool == true,
            "The canonical row must match and the applied pending and in-flight capture must be retired")
        let rotated = try await fixture.resetShareFixture(expectedGeneration: admission.generation)
        try requireAcceptance(!rotated.utf8.elementsEqual(admission.generation.utf8), "The real server reset must change authority")
        try await fixture.requireShareTaskCount(id: currentID, title: currentTitle, count: 0)
        let staleSeed = try shareAccountCheckpoint("seed-stale", artifacts: artifacts, source: source,
            simulator: simulator, owner: admission.owner, generation: admission.generation,
            taskID: staleID, title: staleTitle)
        try requireAcceptance(staleSeed["canonicalTaskAbsent"] as? Bool == true
            && staleSeed["pendingCaptureWrittenByRealProducer"] as? Bool == true
            && staleSeed["scope"] as? [String: String] == seeded["scope"] as? [String: String],
            "The stale capture must retain the same originating account and local dataset")
        app.launch()
        try navigate(app, label("Matrix", "מטריצה"))
        let staleCard = app.descendants(matching: .any).matching(identifier: "task-card-" + staleID).firstMatch
        try requireAcceptance(!staleCard.waitForExistence(timeout: 15), "An old-generation capture was recreated by the real app")
        try await fixture.requireShareTaskCount(id: staleID, title: staleTitle, count: 0)
        try shareAccountScreenshot(app, artifacts: artifacts, name: "02-stale-generation-held")
        app.terminate()
        try requireAcceptance(app.wait(for: .notRunning, timeout: 10), "Held-capture verification requires a terminated app")
        let held = try shareAccountCheckpoint("verify-held", artifacts: artifacts, source: source,
            simulator: simulator, owner: admission.owner, generation: admission.generation,
            taskID: staleID, title: staleTitle)
        try requireAcceptance(held["canonicalTaskAbsent"] as? Bool == true
            && held["syncMutationAbsent"] as? Bool == true && held["pendingCaptureByteIdentical"] as? Bool == true,
            "The old capture must remain durable without a canonical or queued mutation")
        app.launch()
        try navigate(app, label("Matrix", "מטריצה"))
        try requireAcceptance(!staleCard.waitForExistence(timeout: 15), "A second app launch replayed an old-generation capture")
        try await fixture.requireShareTaskCount(id: staleID, title: staleTitle, count: 0)
        try shareAccountScreenshot(app, artifacts: artifacts, name: "03-stale-generation-after-relaunch")
        app.terminate()
        try requireAcceptance(app.wait(for: .notRunning, timeout: 10), "Cold persistence verification requires a terminated app")
        let persisted = try shareAccountCheckpoint("verify-held-relaunch", artifacts: artifacts, source: source,
            simulator: simulator, owner: admission.owner, generation: admission.generation,
            taskID: staleID, title: staleTitle)
        try requireAcceptance(persisted["canonicalTaskAbsent"] as? Bool == true
            && persisted["syncMutationAbsent"] as? Bool == true && persisted["pendingCaptureByteIdentical"] as? Bool == true,
            "The same pending bytes must survive the second real app process")
        try await fixture.removeShareFixtureAndVerify()
        let checks = [
            "nativeSignupInstalledRealSession", "matchingCaptureAbsentBeforeForeground",
            "matchingCaptureMaterializedAndUploadedOnce", "resetRotatedRemoteAuthority",
            "staleCaptureRemainedPendingWithoutMutation", "staleCapturePreservedAfterColdRelaunch",
            "ownedFixtureAccountRemoved"
        ]
        let report: [String: Any] = [
            "schemaVersion": 1, "sourceSHA": source, "simulator": simulator, "language": language,
            "scope": "real_app_account_share_generation_and_foreground_drain",
            "demoSeed": false, "inMemoryStore": false, "personalAccount": false,
            "appAuthenticationBackdoor": false, "sqlWritesByFixture": 0,
            "owner": admission.owner, "appliedTaskID": currentID, "heldTaskID": staleID,
            "initialGeneration": admission.generation, "rotatedGeneration": rotated,
            "checks": checks,
            "passed": true
        ]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: artifacts.appendingPathComponent("acceptance.json"), options: .atomic)
    }

    private func shareAccountCheckpoint(_ phase: String, artifacts: URL, source: String,
                                        simulator: String, owner: String, generation: String,
                                        taskID: String, title: String) throws -> [String: Any] {
        let nonce = UUID().uuidString
        let request = artifacts.appendingPathComponent(phase + ".request.json")
        let ackURL = artifacts.appendingPathComponent(phase + ".ack.json")
        try requireAcceptance(!FileManager.default.fileExists(atPath: request.path)
            && !FileManager.default.fileExists(atPath: ackURL.path), "Share checkpoint evidence must be fresh")
        let value: [String: Any] = [
            "schemaVersion": 1, "phase": phase, "nonce": nonce, "sourceSHA": source,
            "simulator": simulator, "owner": owner, "generation": generation,
            "taskID": taskID, "title": title, "appTerminatedRequired": true
        ]
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: request, options: .atomic)
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline && !FileManager.default.fileExists(atPath: ackURL.path) {
            Thread.sleep(forTimeInterval: 0.2)
        }
        let raw = try Data(contentsOf: ackURL)
        let ack = try requireAcceptanceValue(try JSONSerialization.jsonObject(with: raw) as? [String: Any],
                                             "Invalid Share checkpoint acknowledgment")
        try requireAcceptance(ack["schemaVersion"] as? Int == 1 && ack["phase"] as? String == phase
            && ack["nonce"] as? String == nonce && ack["sourceSHA"] as? String == source
            && ack["simulator"] as? String == simulator && ack["owner"] as? String == owner
            && ack["taskID"] as? String == taskID && ack["generation"] as? String == generation
            && ack["captureComplete"] as? Bool == true && ack["appTerminatedVerified"] as? Bool == true,
            "Share checkpoint must bind the exact owned source, simulator, account, capture and phase")
        return ack
    }

    private func shareAccountScreenshot(_ app: XCUIApplication, artifacts: URL, name: String) throws {
        let screenshot = app.screenshot()
        try screenshot.pngRepresentation.write(to: artifacts.appendingPathComponent(name + ".png"), options: .atomic)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }

}

@MainActor
private final class CloudFixture {
    private struct User: Decodable, Sendable { let id: String }
    private struct Session: Decodable, Sendable { let token: String; let record: User }
    private struct Row: Decodable, Sendable { let task_id: String; let title: String }
    private struct Page: Decodable, Sendable { let items: [Row] }
    let base: URL
    let email = "gsd-native-ci-" + UUID().uuidString.lowercased() + "@example.test"
    let password = UUID().uuidString + "Aa1!"
    private var token: String?
    private var owner: String?
    private var deletionVerified = false
    private let session = URLSession(configuration: .ephemeral)

    init(base: URL) {
        self.base = base
        // Mask before any XCTest typing activity; all credentials belong to this disposable account.
        print("::add-mask::" + password)
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil,
                         includeAuthorization: Bool = true,
                         expectedRejection: (status: Int, message: String)? = nil) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if includeAuthorization, let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "GSDCloudAcceptance", code: 0,
                          userInfo: [NSLocalizedDescriptionKey: "Missing cloud HTTP response: \(method) \(path)"])
        }
        if let expected = expectedRejection {
            // PocketBase 0.40 uses status, not code. A generic 400/401/404 is insufficient:
            // require the exact endpoint error, empty details, and no successful session payload.
            let error = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard http.statusCode == expected.status,
                  error?["status"] as? Int == expected.status,
                  error?["message"] as? String == expected.message,
                  let details = error?["data"] as? [String: Any], details.isEmpty,
                  error?["token"] == nil, error?["record"] == nil else {
                throw NSError(domain: "GSDCloudAcceptance", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: "Unexpected cloud rejection: \(method) \(path)"])
            }
        } else if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "GSDCloudAcceptance", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Cloud fixture request failed: \(method) \(path)"])
        }
        return data
    }

    func authenticateExistingAccount() async throws {
        let authData = try await request("api/collections/users/auth-with-password", method: "POST",
                                        body: ["identity": email, "password": password])
        let auth = try JSONDecoder().decode(Session.self, from: authData)
        token = auth.token
        owner = auth.record.id
    }

    func verifyCurrentOwner() async throws {
        let expectedOwner = try requireAcceptanceValue(owner, "Missing fixture owner before deletion")
        _ = try requireAcceptanceValue(token, "Missing fixture token before deletion")
        let data = try await request("api/collections/users/records/" + expectedOwner)
        let current = try JSONDecoder().decode(User.self, from: data)
        guard current.id == expectedOwner else {
            throw NSError(domain: "GSDCloudAcceptance", code: 0,
                          userInfo: [NSLocalizedDescriptionKey: "Disposable account owner changed before deletion"])
        }
    }

    func verifyDeletionByApp() async throws {
        let deletedOwner = try requireAcceptanceValue(owner, "Missing fixture owner for deletion verification")
        _ = try requireAcceptanceValue(token, "Missing former token for deletion verification")
        guard deletedOwner.range(of: "^[A-Za-z0-9_-]{10,80}$", options: .regularExpression) != nil else {
            throw NSError(domain: "GSDCloudAcceptance", code: 0,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid disposable owner identifier"])
        }
        _ = try await request("api/collections/users/records/" + deletedOwner,
                              expectedRejection: (404, "The requested resource wasn't found."))
        _ = try await request("api/collections/users/auth-refresh", method: "POST",
                              expectedRejection: (401, "The request requires valid record authorization token."))
        _ = try await request("api/collections/users/auth-with-password", method: "POST",
                              body: ["identity": email, "password": password], includeAuthorization: false,
                              expectedRejection: (400, "Failed to authenticate."))
        // This flag is reachable only after the native UI validations and all three explicit checks.
        // No failed authentication or generic HTTP error can silently skip teardown.
        deletionVerified = true
        token = nil
        owner = nil
        print("GSD_NATIVE_ACCOUNT_DELETION_PUBLIC_PASS owner=" + deletedOwner)
    }

    func removeAccount() async throws {
        defer { session.invalidateAndCancel() }
        if deletionVerified { return }
        // Native validation may fail after registration but before fixture authentication.
        // Recover only this fixture's credentials and propagate every failure, including 400.
        // An authentication failure is not evidence that no account exists.
        if token == nil { try await authenticateExistingAccount() }
        _ = try await request("api/gsd/account", method: "DELETE")
        token = nil
        owner = nil
    }

    func createTask(title: String) async throws -> String {
        let id = UUID().uuidString
        let now = ISO8601DateFormatter().string(from: Date())
        let body: [String: Any] = [
            "owner": try requireAcceptanceValue(owner, "Missing fixture owner for task creation"), "task_id": id, "title": title,
            "urgent": true, "important": true, "completed": false, "recurrence": "none",
            "tags": [], "subtasks": [], "dependencies": [], "time_entries": [],
            "client_created_at": now, "client_updated_at": now, "device_id": "gsd-xcui-server"
        ]
        _ = try await request("api/collections/tasks/records", method: "POST", body: body)
        return id
    }

    func waitForTask(title: String) async throws -> Bool {
        for _ in 0..<20 {
            let data = try await request("api/collections/tasks/records")
            if try JSONDecoder().decode(Page.self, from: data).items.contains(where: { $0.title == title }) {
                return true
            }
            try await Task.sleep(for: .seconds(2))
        }
        return false
    }
}


private extension CloudFixture {
    func shareCaptureAdmission() async throws -> (owner: String, generation: String) {
        try await verifyCurrentOwner()
        let expectedOwner = try requireAcceptanceValue(owner, "Missing owned Share fixture account")
        let data = try await request("api/gsd/dataset")
        let value = try requireAcceptanceValue(try JSONSerialization.jsonObject(with: data) as? [String: Any],
                                               "Invalid dataset discovery response")
        let generation = try requireAcceptanceValue(value["generation"] as? String, "Missing real dataset generation")
        try requireAcceptance(!generation.isEmpty, "Empty dataset generation is not a valid fixture")
        return (expectedOwner, generation)
    }

    func requireShareTaskCount(id: String, title: String, count: Int) async throws {
        let data = try await request("api/collections/tasks/records")
        let rows = try JSONDecoder().decode(Page.self, from: data).items.filter { $0.task_id == id }
        try requireAcceptance(rows.count == count && rows.allSatisfy { $0.title == title },
                              "Canonical Share task identity, title or count differs")
    }

    func waitForExactShareTask(id: String, title: String) async throws {
        for _ in 0..<20 {
            let data = try await request("api/collections/tasks/records")
            let rows = try JSONDecoder().decode(Page.self, from: data).items.filter { $0.task_id == id }
            if !rows.isEmpty {
                try requireAcceptance(rows.count == 1 && rows[0].title == title, "Account Share upload duplicated or changed the capture")
                return
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw UIAcceptanceFailure(message: "Account Share capture was not uploaded by the app", file: #fileID, line: #line)
    }

    func resetShareFixture(expectedGeneration: String) async throws -> String {
        try await verifyCurrentOwner()
        let requestID = UUID().uuidString
        let data = try await request("api/gsd/dataset/reset", method: "POST",
                                    body: ["expected_generation": expectedGeneration, "request_id": requestID])
        let value = try requireAcceptanceValue(try JSONSerialization.jsonObject(with: data) as? [String: Any],
                                               "Invalid real reset receipt")
        let generation = try requireAcceptanceValue(value["generation"] as? String, "Reset has no generation")
        try requireAcceptance(value["request_id"] as? String == requestID
            && value["deleted_tasks"] as? Int == 1 && value["tombstoned_library"] as? Int == 0
            && !generation.utf8.elementsEqual(expectedGeneration.utf8),
            "The owned reset must rotate authority and remove exactly its one uploaded task")
        return generation
    }

    func removeShareFixtureAndVerify() async throws {
        try await verifyCurrentOwner()
        let removedOwner = try requireAcceptanceValue(owner, "Missing cleanup owner")
        _ = try await request("api/gsd/account", method: "DELETE")
        _ = try await request("api/collections/users/records/" + removedOwner,
                              expectedRejection: (404, "The requested resource wasn't found."))
        _ = try await request("api/collections/users/auth-refresh", method: "POST",
                              expectedRejection: (401, "The request requires valid record authorization token."))
        _ = try await request("api/collections/users/auth-with-password", method: "POST",
                              body: ["identity": email, "password": password], includeAuthorization: false,
                              expectedRejection: (400, "Failed to authenticate."))
        deletionVerified = true; token = nil; owner = nil
        print("GSD_NATIVE_SHARE_ACCOUNT_CLEANUP_PASS owner=" + removedOwner)
    }
}
