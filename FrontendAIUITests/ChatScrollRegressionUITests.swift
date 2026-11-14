import XCTest

final class ChatScrollRegressionUITests: XCTestCase {
    @MainActor
    func testMultilineComposerCollapsesAfterSending() {
        let app = launch(["--chat-long-draft"])
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        let expandedHeight = composer.frame.height
        XCTAssertGreaterThan(expandedHeight, 60)
        app.buttons["Send message"].tap()
        XCTAssertLessThan(input.frame.height, 40, "Clearing a draft must release its multiline editor height")
        XCTAssertLessThan(composer.frame.height, 50, "The whole input bar must collapse, not just its text field")
        XCTAssertLessThan(composer.frame.height, expandedHeight)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Sending keeps the keyboard available for the next draft")
        XCTAssertTrue(app.buttons["Stop generating"].isHittable)
        let indicator = app.descendants(matching: .any).matching(identifier: "chat.typing").firstMatch
        XCTAssertTrue(indicator.isHittable)
        XCTAssertLessThan(composer.frame.minY - indicator.frame.maxY, 40,
                          "Clearing a multiline draft must not leave empty space above the composer")
        attach(app, "Composer collapsed after multiline send")
    }

    @MainActor
    func testSendWhileReadingHistoryKeepsTheReadingPosition() {
        let app = launch(["--chat-tall-reply"])
        let scroll = app.scrollViews["chat.messages"]
        scroll.swipeDown()
        scroll.swipeDown()
        let scrollButton = app.buttons["chat.scroll-to-bottom"]
        XCTAssertTrue(scrollButton.waitForExistence(timeout: 5))
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        input.tap()
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        let readingBottom = composer.frame.minY - 20
        let visibleParagraph = app.staticTexts.allElementsBoundByIndex.reversed().first {
            $0.label.hasPrefix("Paragraph ") && $0.frame.minY > 200 && $0.frame.maxY < readingBottom && $0.isHittable
        }
        guard let visibleParagraph else { return XCTFail("Expected a visible paragraph from the long reply") }
        let paragraph = app.staticTexts[visibleParagraph.label]
        let readingY = paragraph.frame.minY
        app.buttons["Send message"].tap()
        XCTAssertTrue(scrollButton.exists, "Sending must not resume following on the user's behalf")
        XCTAssertTrue(paragraph.isHittable)
        XCTAssertEqual(paragraph.frame.minY, readingY, accuracy: 3)
        app.buttons["streaming.think"].tap()
        app.buttons["streaming.reply"].tap()
        XCTAssertTrue(paragraph.isHittable)
        XCTAssertEqual(paragraph.frame.minY, readingY, accuracy: 3)
        attach(app, "Reading position preserved during a new reply")
        scrollButton.tap()
        XCTAssertTrue(app.buttons["chat.thinking"].isHittable)
        XCTAssertTrue(scrollButton.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testSendAtBottomKeepsThePreviousReplyAndNewMessageVisible() {
        let app = launch(["--chat-long-history"])
        app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let scroll = app.scrollViews["chat.messages"]
        let previousReply = scroll.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "History message 24.")
        ).firstMatch
        XCTAssertTrue(previousReply.isHittable)
        let previousY = previousReply.frame.minY

        app.buttons["Send message"].tap()
        let sentMessage = scroll.staticTexts["Show me streaming Markdown."]
        XCTAssertTrue(sentMessage.isHittable)
        XCTAssertTrue(previousReply.isHittable)
        XCTAssertLessThan(previousReply.frame.minY, previousY)
        XCTAssertLessThan(previousReply.frame.maxY, sentMessage.frame.minY)
        XCTAssertFalse(app.buttons["chat.scroll-to-bottom"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
    }

    @MainActor
    func testRegeneratingTallReplyKeepsNewReplyVisible() {
        let app = launch(["--chat-tall-reply"])
        app.buttons["Regenerate response"].tap()
        app.buttons["streaming.think"].tap()
        XCTAssertTrue(app.buttons["chat.thinking"].isHittable, "Regeneration must not leave the viewport below the shorter reply")
        app.buttons["streaming.reply"].tap()
        app.buttons["streaming.finish"].tap()
        XCTAssertTrue(app.buttons["Regenerate response"].isHittable)
        attach(app, "Tall response replaced by visible short reply")
    }

    @MainActor
    func testSwitchingBetweenLongAndShortResponsesKeepsTheResponseVisible() {
        let app = launch(["--chat-tall-reply"])
        app.buttons["Next response"].tap()
        XCTAssertTrue(app.staticTexts["A short alternative response."].isHittable)
        XCTAssertTrue(app.buttons["Previous response"].isHittable)
        app.buttons["Previous response"].tap()
        XCTAssertTrue(app.staticTexts["Long response begins here"].isHittable, "A longer alternative should open at its beginning")
        attach(app, "Long alternative opens at its beginning")
        app.scrollViews["chat.messages"].swipeUp()
        XCTAssertFalse(app.staticTexts["Long response begins here"].isHittable,
                       "The selected response anchor must release when the reader scrolls")
        app.buttons["chat.scroll-to-bottom"].tap()
        XCTAssertTrue(app.buttons["Next response"].isHittable)
        app.buttons["Next response"].tap()
        XCTAssertTrue(app.staticTexts["A short alternative response."].isHittable)
    }

    @MainActor
    func testMessagesStayHorizontallyAlignedThroughSendStreamAndRetry() {
        let app = launch(["--chat-greeting"])
        assertMessageAlignment(app)
        app.buttons["Send message"].tap()
        assertMessageAlignment(app)
        app.buttons["streaming.think"].tap()
        assertMessageAlignment(app)
        app.buttons["streaming.reply"].tap()
        assertMessageAlignment(app)
        app.buttons["streaming.fail"].tap()
        XCTAssertTrue(app.buttons["Try Again"].waitForExistence(timeout: 5))
        assertMessageAlignment(app)
        app.buttons["Try Again"].tap()
        assertMessageAlignment(app)
        app.buttons["streaming.reply"].tap()
        app.buttons["streaming.finish"].tap()
        assertMessageAlignment(app)
        app.buttons["Previous response"].tap()
        assertMessageAlignment(app)
        app.buttons["Next response"].tap()
        assertMessageAlignment(app)
    }

    @MainActor
    private func assertMessageAlignment(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let scroll = app.scrollViews["chat.messages"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), file: file, line: line)
        let viewport = scroll.frame
        let visibleText = scroll.staticTexts.allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertFalse(visibleText.isEmpty, file: file, line: line)
        for text in visibleText {
            XCTAssertGreaterThanOrEqual(text.frame.minX, viewport.minX + 15 - 1, file: file, line: line)
            XCTAssertLessThanOrEqual(text.frame.maxX, viewport.maxX - 15 + 1, file: file, line: line)
        }
        let greeting = app.staticTexts["Welcome to the chat."]
        if greeting.isHittable {
            XCTAssertEqual(greeting.frame.minX, viewport.minX + 27, accuracy: 1, file: file, line: line)
        }
        let retry = app.buttons["Try Again"]
        if retry.isHittable {
            XCTAssertGreaterThanOrEqual(retry.frame.minX, viewport.minX + 31 - 1, file: file, line: line)
        }
    }

    @MainActor
    private func launch(_ flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing"] + flags
        app.launch()
        return app
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
