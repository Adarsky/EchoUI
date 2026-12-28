import XCTest

final class ChatFullWidthUITests: XCTestCase {
    // Both full-width roles use the chat stack's outer margin, without
    // the 12 pt of horizontal padding used inside a regular bubble.
    private let fullWidthInset: CGFloat = 8

    @MainActor
    func testResponseButtonsAlignWithReplyTextInBothLayouts() throws {
        let app = XCUIApplication()
        for fullWidth in ["NO", "YES"] {
            app.launchArguments = [
                "--branching-chat-ui-testing", "--chat-reopened-story",
                "-chatBotMessageFullWidth", fullWidth,
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"
            ]
            app.launch()
            app.buttons["Open chat"].tap()
            let scroll = app.scrollViews["chat.messages"]
            let reply = scroll.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "I’m glad")).firstMatch
            XCTAssertTrue(reply.waitForExistence(timeout: 5))
            let previous = try XCTUnwrap(scroll.buttons.matching(identifier: "Previous response").allElementsBoundByIndex.last)
            // At the default text size, the visible circle is 32 pt across.
            XCTAssertEqual(previous.frame.midX - 16, reply.frame.minX, accuracy: 1, "Full-width setting: \(fullWidth)")
            XCTAssertGreaterThanOrEqual(previous.frame.width, 44)
            app.terminate()
        }
    }

    @MainActor
    func testFullWidthOptionUpdatesTheConversation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story", "-chatBotMessageFullWidth", "NO"]
        app.launch()
        app.buttons["Open chat"].tap()

        let scroll = app.scrollViews["chat.messages"]
        let reply = scroll.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "I’m glad")).firstMatch
        let user = scroll.staticTexts["Cool!"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        let previousReplyInset = reply.frame.minX - scroll.frame.minX
        let userX = user.frame.minX

        app.buttons["chat.header.profile"].tap()
        let appearance = app.buttons["Chat Appearance"]
        if !appearance.isHittable { app.swipeUp() }
        appearance.tap()
        let botMessages = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Bot messages")).firstMatch
        if !botMessages.isHittable { app.swipeUp() }
        botMessages.tap()

        let width = app.sliders["Width"]
        let fullWidth = app.switches["Full-Width Text"].firstMatch
        XCTAssertTrue(fullWidth.waitForExistence(timeout: 5))
        XCTAssertEqual(fullWidth.value as? String, "0")
        // The Form exposes the whole row as a switch. Activate its trailing control.
        fullWidth.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(fullWidth.value as? String, "1")
        width.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertTrue(fullWidth.waitForNonExistence(timeout: 3))
        width.adjust(toNormalizedSliderPosition: 1)
        XCTAssertTrue(fullWidth.waitForExistence(timeout: 3))
        XCTAssertEqual(fullWidth.value as? String, "1")

        for _ in 0..<3 {
            app.navigationBars.buttons["BackButton"].tap()
        }
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        let inset = reply.frame.minX - scroll.frame.minX
        XCTAssertEqual(inset, fullWidthInset, accuracy: 1)
        XCTAssertEqual(previousReplyInset - inset, 12, accuracy: 1)
        XCTAssertEqual(user.frame.minX, userX, accuracy: 1)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Full-width bot response"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testShortFullWidthUserMessageStartsAtTheLeadingMargin() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--branching-chat-ui-testing", "--chat-reopened-story",
            "-chatUserMessageBubbleWidthRatio", "1", "-chatUserMessageFullWidth", "YES"
        ]
        app.launch()
        app.buttons["Open chat"].tap()
        let scroll = app.scrollViews["chat.messages"]
        let message = scroll.staticTexts["Cool!"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(message.frame.minX - scroll.frame.minX, fullWidthInset, accuracy: 1)
    }
}
