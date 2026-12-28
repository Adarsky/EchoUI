import XCTest

final class ChatSendAnimationUITests: XCTestCase {
    private var initialNavigationBarFrame: CGRect?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testRepeatedFocusedSendsKeepTheComposerAndMessagesInsideTheScreen() {
        let app = launch()
        let initialViewport = app.scrollViews["chat.messages"].frame

        input(in: app).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Send message"].tap()
        assertSent("Show me streaming Markdown.", in: app)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Sending preserves composer focus")
        assertScreenBounds(app, expectedViewport: initialViewport)

        for index in 1...3 {
            app.buttons["Stop generating"].tap()
            let text = "Repeated send \(index)."
            let field = input(in: app)
            field.tap()
            field.typeText(text)
            app.buttons["Send message"].tap()
            assertSent(text, in: app)
            assertScreenBounds(app, expectedViewport: initialViewport)
        }
        attach(app, "Repeated focused sends remain aligned")
    }

    @MainActor
    func testMultilineSendRecoversAfterRotation() {
        let app = launch(["--chat-long-draft"])
        input(in: app).tap()
        app.buttons["Send message"].tap()
        let sentText = app.scrollViews["chat.messages"].staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Tell me a long story about something.")
        ).firstMatch
        XCTAssertTrue(sentText.waitForExistence(timeout: 5))
        XCTAssertTrue(sentText.isHittable)
        XCTAssertTrue(["", "Message"].contains(input(in: app).value as? String ?? ""))
        XCTAssertLessThan(composer(in: app).frame.height, 60)
        assertScreenBounds(app)

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["Stop generating"].isHittable)
        assertScreenBounds(app)
        XCUIDevice.shared.orientation = .portrait
        assertScreenBounds(app)
        XCTAssertTrue(sentText.isHittable)
        attach(app, "Multiline send after orientation changes")
    }

    @MainActor
    func testLeavingDuringSendAndReturningRevealsExactlyOneMessage() {
        let app = launch(["--chat-navigate-during-send"])
        let initialViewport = app.scrollViews["chat.messages"].frame
        input(in: app).tap()
        app.buttons["Send message"].tap()
        let details = app.navigationBars["Send details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Streaming preview"].waitForExistence(timeout: 5))
        assertSent("Show me streaming Markdown.", in: app)
        assertScreenBounds(app, expectedViewport: initialViewport)
        app.buttons["Stop generating"].tap()
        input(in: app).tap()
        input(in: app).typeText("The composer still accepts input.")
        XCTAssertTrue(app.buttons["Send message"].isHittable)
        attach(app, "Chat restored after interrupted send")
    }

    @MainActor
    func testBackgroundingAfterSendDoesNotMoveTheChat() {
        let app = launch()
        let initialViewport = app.scrollViews["chat.messages"].frame
        input(in: app).tap()
        app.buttons["Send message"].tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        assertSent("Show me streaming Markdown.", in: app)
        assertScreenBounds(app, expectedViewport: initialViewport)
        XCTAssertTrue(app.buttons["Stop generating"].isHittable)
    }

    @MainActor
    func testDisabledSendAnimationAndAccessibilityTextStillCompleteTheSend() {
        let app = launch(["--chat-disable-send-animation", "--chat-accessibility-text"])
        input(in: app).tap()
        app.buttons["Send message"].tap()
        assertSent("Show me streaming Markdown.", in: app)
        assertScreenBounds(app)
        XCTAssertTrue(app.buttons["Stop generating"].isHittable)
        XCTAssertLessThan(composer(in: app).frame.height, 100)
        attach(app, "Send animation disabled with accessibility text")
    }

    @MainActor
    func testRejectedSendKeepsTheDraftAndRestoresInput() {
        let app = launch(["--chat-reject-send"])
        let initialViewport = app.scrollViews["chat.messages"].frame
        input(in: app).tap()
        app.buttons["Send message"].tap()
        XCTAssertEqual(input(in: app).value as? String, "Show me streaming Markdown.")
        XCTAssertFalse(app.buttons["Stop generating"].exists)
        XCTAssertTrue(app.buttons["Send message"].isHittable)
        assertScreenBounds(app, expectedViewport: initialViewport)
        input(in: app).tap()
        input(in: app).typeText(" Still editable.")
        let editedDraft = input(in: app).value as? String ?? ""
        XCTAssertTrue(editedDraft.contains(" Still editable."))
        XCTAssertEqual(editedDraft.replacingOccurrences(of: " Still editable.", with: ""), "Show me streaming Markdown.")
        XCTAssertEqual(app.scrollViews["chat.messages"].staticTexts.matching(identifier: "Show me streaming Markdown.").count, 0)
    }

    @MainActor
    private func launch(_ flags: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing"] + flags
        app.launch()
        XCTAssertTrue(input(in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.scrollViews["chat.messages"].waitForExistence(timeout: 5))
        let navigationBar = app.navigationBars["Streaming preview"]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 5))
        initialNavigationBarFrame = navigationBar.frame
        return app
    }

    @MainActor
    private func input(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
    }

    @MainActor
    private func composer(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
    }

    @MainActor
    private func assertSent(_ text: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let sent = app.scrollViews["chat.messages"].staticTexts.matching(identifier: text)
        XCTAssertTrue(sent.firstMatch.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertEqual(sent.count, 1, "The send overlay must hand off to one real message", file: file, line: line)
        if !sent.firstMatch.isHittable {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            attach(app, "Message visibility failure")
        }
        XCTAssertTrue(sent.firstMatch.isHittable, "The real message must be revealed after sending", file: file, line: line)
    }

    @MainActor
    private func assertScreenBounds(_ app: XCUIApplication, expectedViewport: CGRect? = nil,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        let scroll = app.scrollViews["chat.messages"]
        XCTAssertTrue(scroll.exists, file: file, line: line)
        let viewport = scroll.frame
        let composerFrame = composer(in: app).frame
        let navigationBar = app.navigationBars["Streaming preview"]
        XCTAssertTrue(navigationBar.exists, file: file, line: line)
        let navigationFrame = navigationBar.frame
        XCTAssertEqual(navigationFrame.minX, window.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(navigationFrame.width, window.width, accuracy: 1, file: file, line: line)
        if let initialNavigationBarFrame, abs(navigationFrame.width - initialNavigationBarFrame.width) < 1 {
            XCTAssertEqual(navigationFrame.minY, initialNavigationBarFrame.minY, accuracy: 1, file: file, line: line)
            XCTAssertEqual(navigationFrame.height, initialNavigationBarFrame.height, accuracy: 1, file: file, line: line)
        }
        XCTAssertEqual(composerFrame.midX, window.midX, accuracy: 1, file: file, line: line)
        let keyboard = app.keyboards.firstMatch
        // A hardware keyboard can leave the software keyboard in the
        // accessibility tree below the window. Only its visible area counts.
        let visibleKeyboard = keyboard.exists ? keyboard.frame.intersection(window) : .null
        let availableBottom = visibleKeyboard.isEmpty ? window.maxY : visibleKeyboard.minY
        XCTAssertGreaterThanOrEqual(composerFrame.minY, navigationFrame.maxY - 1, file: file, line: line)
        XCTAssertLessThanOrEqual(composerFrame.maxY, availableBottom + 1, file: file, line: line)
        let bottomGap = availableBottom - composerFrame.maxY
        // The keyboard's accessibility frame can exclude its 44 pt predictive bar.
        XCTAssertLessThanOrEqual(bottomGap, 64,
                                 "The composer must stay docked to the keyboard or bottom safe area", file: file, line: line)
        XCTAssertTrue(input(in: app).isHittable, file: file, line: line)
        let renderedTexts = scroll.staticTexts.allElementsBoundByIndex
        // An empty SwiftUI ScrollView exposes its content anchor as its accessibility
        // frame. Only a populated viewport has a meaningful frame to compare.
        if !renderedTexts.isEmpty {
            XCTAssertEqual(viewport.minX, window.minX, accuracy: 1, file: file, line: line)
            XCTAssertEqual(viewport.width, window.width, accuracy: 1, file: file, line: line)
            if let expectedViewport {
                XCTAssertEqual(viewport.minY, expectedViewport.minY, accuracy: 1, file: file, line: line)
                XCTAssertEqual(viewport.width, expectedViewport.width, accuracy: 1, file: file, line: line)
            }
        }
        // History now extends beneath both bars. Text wholly behind them has no
        // valid hit point, so only inspect the unobscured part of the viewport.
        let readableViewport = CGRect(x: viewport.minX, y: navigationFrame.maxY,
                                      width: viewport.width,
                                      height: max(0, composerFrame.minY - navigationFrame.maxY))
        for text in renderedTexts where text.frame.intersects(readableViewport) && text.isHittable {
            XCTAssertGreaterThanOrEqual(text.frame.minX, window.minX + 14, file: file, line: line)
            XCTAssertLessThanOrEqual(text.frame.maxX, window.maxX - 14, file: file, line: line)
        }
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
