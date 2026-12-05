import XCTest

/// Real editor controls and the original renderer, in isolated demo storage.
/// The coordinator runs this on iPhone/iPad in English and Hebrew.
@MainActor
final class RichTaskContentTests: XCTestCase {
    func testMixedContentAndInteractiveValuesSurviveSaveAndReopen() throws {
        let app = try launch()
        createTask(app, title: "Rich content acceptance")
        openContent(app)
        insert(app, template: "text", content: "A useful rich note")
        XCTAssertTrue(element(app, "hanlin-rich-document").exists)
        app.buttons["task-rich-editor-undo"].tap()
        XCTAssertFalse(element(app, "hanlin-rich-document").exists)
        app.buttons["task-rich-editor-redo"].tap()
        XCTAssertTrue(element(app, "hanlin-rich-document").exists)

        insert(app, template: "checklist", title: "Preparation", row: "Bring documents")
        insert(app, template: "card", title: "Project card", content: "Keep the project context")
        insert(app, template: "table", firstColumn: "Item", secondColumn: "Value",
               row: "Travel", value: "25")
        editTableValue(app)
        insert(app, template: "chart", title: "Work chart", row: "Progress", value: "40")
        insert(app, template: "form", title: "Follow up", row: "Contact")
        let field = app.textFields.matching(NSPredicate(
            format: "identifier BEGINSWITH 'openui-native-Input-' AND identifier ENDSWITH '_field0'")).firstMatch
        reveal(field, app: app, container: "task-rich-editor")
        field.tap(); field.typeText("Persisted answer")
        app.buttons["task-rich-editor-done"].tap()
        XCTAssertTrue(element(app, "task-rich-editor").waitForNonExistence(timeout: 5))
        app.buttons["editor-save"].tap()
        XCTAssertTrue(element(app, "task-editor").waitForNonExistence(timeout: 5))

        reopen(app, title: "Rich content acceptance")
        let savedCell = app.webViews.staticTexts["75"].firstMatch
        reveal(savedCell, app: app, container: "task-editor")
        XCTAssertTrue(savedCell.exists, "The original React table snapshot must survive save and reopen")
        reveal(field, app: app, container: "task-editor")
        XCTAssertEqual(field.value as? String, "Persisted answer",
                       "The original SDK field snapshot must survive the canonical task save")
        // The task preview is interactive too. Save immediately after normal typing:
        // this exercises the outer boundary without a delay that could hide a missing acknowledgement.
        field.tap()
        app.typeKey("a", modifierFlags: .command)
        app.typeText("Saved from the task editor")
        app.buttons["editor-save"].tap()
        XCTAssertTrue(element(app, "task-editor").waitForNonExistence(timeout: 5))
        reopen(app, title: "Rich content acceptance")
        reveal(field, app: app, container: "task-editor")
        XCTAssertEqual(field.value as? String, "Saved from the task editor",
                       "Direct task-preview edits must be acknowledged before the task is saved")
        openContent(app)
        XCTAssertTrue(app.buttons["hanlin-rich-document-arrange"].waitForExistence(timeout: 5),
                      "The saved mixed document remains editable")
        waitForReopenedRichContentReadiness(app)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "rich-content-reopened"; screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testContentActionCompletesTheCanonicalTask() throws {
        let app = try launch()
        createTask(app, title: "Rich action acceptance")
        waitForInitialTitleSaveReadiness(app)
        app.buttons["editor-save"].tap()
        XCTAssertTrue(element(app, "task-editor").waitForNonExistence(timeout: 5))
        reopen(app, title: "Rich action acceptance")
        openContent(app)
        openTemplate(app, "action")
        let picker = element(app, "hanlin-rich-insert-action")
        XCTAssertTrue(picker.waitForExistence(timeout: 5)); picker.tap()
        let title = isHebrew ? "השלמת המשימה" : "Complete task"
        let option = app.buttons[title].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5)); option.tap()
        app.buttons["hanlin-rich-insert-confirm"].tap()
        XCTAssertTrue(app.buttons["hanlin-rich-insert-confirm"].waitForNonExistence(timeout: 5))
        app.buttons["task-rich-editor-done"].tap()
        XCTAssertTrue(element(app, "task-rich-editor").waitForNonExistence(timeout: 5))
        app.buttons["editor-save"].tap()
        XCTAssertTrue(element(app, "task-editor").waitForNonExistence(timeout: 5))
        let activeCard = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-card-' AND label CONTAINS 'Rich action acceptance'")).firstMatch
        XCTAssertTrue(activeCard.waitForExistence(timeout: 5))
        XCTAssertTrue(activeCard.label.contains(isHebrew ? "פעילה" : "active"),
                      "Rendering the content action must not execute it")
        reopen(app, title: "Rich action acceptance")
        let action = app.buttons[title].firstMatch
        reveal(action, app: app, container: "task-editor")
        action.tap()
        XCTAssertFalse(element(app, "task-rich-content-error").exists)
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(element(app, "task-editor").waitForNonExistence(timeout: 5))
        let card = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'task-card-' AND label CONTAINS 'Rich action acceptance'")).firstMatch
        // The matrix hides completed tasks unless its existing Show Completed preference is on.
        if card.waitForExistence(timeout: 2) {
            XCTAssertTrue(card.label.contains(isHebrew ? "הושלמה" : "completed"))
        }
        reopen(app, title: "Rich action acceptance")
        XCTAssertTrue(element(app, "task-editor").exists,
                      "The action completes the task; the same canonical task remains searchable")
    }

    private var isHebrew: Bool { ProcessInfo.processInfo.environment["RICH_CONTENT_LANGUAGE"] == "he" }

    private func launch() throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Rich-content acceptance runs only in isolated simulator storage")
        #else
        guard ProcessInfo.processInfo.environment["RICH_CONTENT"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_RICH_CONTENT=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let language = isHebrew ? "he" : "en"
        app.launchArguments = ["--demo-rich-input-observation", "--demo-clock", "1789146000", "--demo-appearance", "light",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", isHebrew ? "he_IL" : "en_US"]
        app.launch()
        return app
        #endif
    }

    private func waitForInitialTitleSaveReadiness(_ app: XCUIApplication) {
        waitForKeyboardAndButtonReadiness(app, buttonIdentifier: "editor-save",
            failureMessage: "The software keyboard and initial Save button must settle before saving")
    }

    private func waitForKeyboardAndButtonReadiness(_ app: XCUIApplication,
                                                  buttonIdentifier: String, failureMessage: String) {
        // Separate samples must span the same stable interval as the composer gate.
        let inputReadinessTimeout: TimeInterval = 10
        let minimumStableInterval: TimeInterval = 0.25
        let inputDeadline = ProcessInfo.processInfo.systemUptime + inputReadinessTimeout
        var previousInputFrames: [CGRect] = []
        var inputStableSince: TimeInterval?
        let inputReady = XCTNSPredicateExpectation(
            predicate: NSPredicate { [app] _, _ in
                guard ProcessInfo.processInfo.systemUptime < inputDeadline else { return false }
                let application = app
                let keyboard = application.keyboards.firstMatch
                let button = application.buttons[buttonIdentifier]
                guard keyboard.exists, button.exists, button.isEnabled, button.isHittable else {
                    previousInputFrames = []
                    inputStableSince = nil
                    return false
                }
                let viewport = application.frame
                let frames = [keyboard.frame, button.frame]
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
            }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [inputReady], timeout: inputReadinessTimeout), .completed,
                       failureMessage)
    }

    private func createTask(_ app: XCUIApplication, title: String) {
        for _ in 0..<4 {
            app.typeKey("n", modifierFlags: .command)
            if element(app, "task-editor").waitForExistence(timeout: 3) { break }
        }
        let field = app.textFields["editor-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(title)
    }

    private func openContent(_ app: XCUIApplication) {
        let edit = app.buttons["task-rich-content-edit"]
        reveal(edit, app: app, container: "task-editor")
        edit.tap()
        XCTAssertTrue(element(app, "task-rich-editor").waitForExistence(timeout: 10))
        waitForFrame(app.buttons["task-rich-editor-done"])
        waitForFrame(app.scrollViews["task-rich-editor-scroll"])
    }

    private func waitForReopenedRichContentReadiness(_ app: XCUIApplication) {
        let readinessTimeout: TimeInterval = 10
        let readinessDeadline = ProcessInfo.processInfo.systemUptime + readinessTimeout
        var lastObservation = "No reopened-editor readiness sample completed."
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { [app] _, _ in
                guard ProcessInfo.processInfo.systemUptime < readinessDeadline else { return false }
                let scroll = app.scrollViews["task-rich-editor-scroll"]
                let nativeHeading = scroll.staticTexts.matching(NSPredicate(
                    format: "identifier BEGINSWITH 'openui-native-TextContent-' AND label == %@",
                    "Preparation")).firstMatch
                let tableValue = scroll.webViews.staticTexts["75"].firstMatch
                let savedField = scroll.textFields.matching(NSPredicate(
                    format: "identifier BEGINSWITH 'openui-native-Input-' AND identifier ENDSWITH '_field0'")).firstMatch
                let elements = [scroll, nativeHeading, tableValue, savedField]
                let exists = elements.map { $0.exists }
                let frames = zip(elements, exists).map { pair in
                    pair.1 ? pair.0.frame : CGRect.null
                }
                let savedValue = exists[3] ? savedField.value as? String : nil
                let withinDeadline = ProcessInfo.processInfo.systemUptime < readinessDeadline
                lastObservation = """
                    Scope: the newly reopened task-rich-editor-scroll.
                    Element order: scroll, native Preparation heading, React table 75, native saved field.
                    Exists: \(exists)
                    Frames: \(frames)
                    Saved field value: \(savedValue ?? "<unavailable>")
                    Sample completed within the ten-second diagnostic readiness bound: \(withinDeadline)
                    """
                return withinDeadline && exists.allSatisfy { $0 }
                    && frames.allSatisfy { frame in
                        [frame.origin.x, frame.origin.y, frame.width, frame.height].allSatisfy { $0.isFinite }
                            && !frame.isNull && !frame.isEmpty
                    }
                    && frames[1].intersects(frames[0])
                    && savedValue == "Saved from the task editor"
            }, object: nil)
        let result = XCTWaiter.wait(for: [ready], timeout: readinessTimeout)
        let observation = XCTAttachment(string: lastObservation)
        observation.name = "rich-content-reopened-readiness"; observation.lifetime = .keepAlways
        add(observation)
        XCTAssertEqual(result, .completed,
                       "The reopened editor must expose its native heading, React table value, and saved native field before its screenshot")
    }

    private func openTemplate(_ app: XCUIApplication, _ template: String) {
        let add = app.buttons["hanlin-rich-document-add"]
        waitForFrame(add)
        let scroll = app.scrollViews["task-rich-editor-scroll"]
        for _ in 0..<16 {
            if isHittable(add) { break }
            scroll.swipeDown()
        }
        XCTAssertTrue(isHittable(add)); add.tap()
        let choice = app.buttons["hanlin-rich-template-\(template)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5)); choice.tap()
    }

    private var richInputObservationScreenshots = 0

    private func attachRichInputObservationScreen(_ app: XCUIApplication, name: String) {
        guard app.launchArguments.contains("--demo-rich-input-observation"),
              richInputObservationScreenshots < 2 else { return }
        richInputObservationScreenshots += 1
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func insert(_ app: XCUIApplication, template: String, title: String? = nil,
                        content: String? = nil, firstColumn: String? = nil, secondColumn: String? = nil,
                        row: String? = nil, value: String? = nil) {
        openTemplate(app, template)
        if template == "chart" {
            attachRichInputObservationScreen(app, name: "rich-input-observation-chart-open")
        }
        for (id, value) in [("title", title), ("first-column", firstColumn), ("second-column", secondColumn),
                            ("row-label-0", row), ("row-value-0", value), ("content", content)] {
            guard let value else { continue }
            if template == "chart", id == "row-value-0" {
                attachRichInputObservationScreen(app, name: "rich-input-observation-before-chart-row-value")
            }
            let field = element(app, "hanlin-rich-insert-\(id)")
            XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(value)
        }
        waitForKeyboardAndButtonReadiness(app, buttonIdentifier: "hanlin-rich-insert-confirm",
            failureMessage: "The software keyboard and insertion Add button must settle before inserting")
        app.buttons["hanlin-rich-insert-confirm"].tap()
        XCTAssertTrue(app.buttons["hanlin-rich-insert-confirm"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(element(app, "hanlin-rich-insert-error").exists)
    }

    private func editTableValue(_ app: XCUIApplication) {
        let cell = app.webViews.staticTexts["25"].firstMatch
        reveal(cell, app: app, container: "task-rich-editor")
        cell.tap(); cell.tap()
        let input = app.webViews.textFields.matching(NSPredicate(format: "value == '25'")).firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "25")
        // The original cell already focuses/selects its input. Another tap while
        // the keyboard moves can hit a key and invalidate a value-based query.
        app.typeKey("a", modifierFlags: .command)
        app.typeText("75\n")
        let save = app.webViews.buttons["Save Changes"].firstMatch
        reveal(save, app: app, container: "task-rich-editor")
        save.tap()
        XCTAssertTrue(app.webViews.staticTexts["75"].firstMatch.waitForExistence(timeout: 5))
    }

    private func reopen(_ app: XCUIApplication, title: String) {
        app.typeKey("k", modifierFlags: .command)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText(title)
        let row = element(app, "palette-row-\(title)")
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.tap()
        XCTAssertTrue(element(app, "task-editor").waitForExistence(timeout: 5))
    }

    private func reveal(_ target: XCUIElement, app: XCUIApplication, container: String) {
        let expand = app.buttons["editor-show-all-details"]
        if expand.exists && !isHittable(target) { expand.tap() }
        let root = container == "task-rich-editor" ? app.scrollViews["task-rich-editor-scroll"] : element(app, container)
        waitForFrame(root)
        for _ in 0..<28 {
            if isHittable(target) { break }
            root.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36))
                .press(forDuration: 0.05, thenDragTo: root.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
        }
        XCTAssertTrue(isHittable(target), "Could not reach the real content control")
    }

    private func waitForFrame(_ element: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { object, _ in
            guard let element = object as? XCUIElement, element.exists else { return false }
            return !element.frame.isEmpty && !element.frame.isNull
        }, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed,
                       "The presented content control must have a real layout frame")
    }

    private func isHittable(_ element: XCUIElement) -> Bool {
        guard element.exists, !element.frame.isEmpty, !element.frame.isNull else { return false }
        return element.isHittable
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}
