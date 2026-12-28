import XCTest

final class ChatScrollRegressionUITests: XCTestCase {
    @MainActor
    func testFocusedSendKeepsLatestReplyAboveComposerThroughThinkingAndCompletion() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story", "--chat-pending-reply"]
        app.launch()
        app.buttons["Open chat"].tap()
        let scroll = app.scrollViews["chat.messages"]
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        input.typeText("Test message")
        let composerTop = composer.frame.minY
        app.buttons["Send message"].tap()

        let thinking = scroll.buttons["chat.thinking"]
        // The first streamed text replaces the dots and briefly moves both
        // accessibility frames. Existence alone can report the outgoing frame.
        XCTAssertTrue(thinking.isHittable || thinking.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Allow for the short answer arriving while the accessibility tree is being queried.
        XCTAssertTrue((0...128).contains(composerTop - thinking.frame.maxY),
                      "The thinking row jumped away from the bottom of the conversation")
        let sent = scroll.staticTexts["Test message"]
        XCTAssertTrue(sent.isHittable || sent.wait(for: \.isHittable, toEqual: true, timeout: 2))
        XCTAssertLessThan(sent.frame.maxY, composerTop)
        let reply = scroll.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "The river is clear.")).firstMatch
        XCTAssertTrue(reply.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue((0...100).contains(composerTop - reply.frame.maxY),
                      "The streaming reply must stay above the focused composer")

        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 10))
        let controls = scroll.buttons.matching(identifier: "Regenerate response")
        guard let lastControl = controls.allElementsBoundByIndex.last else { return XCTFail("Missing completed reply actions") }
        XCTAssertTrue(lastControl.isHittable)
        XCTAssertGreaterThanOrEqual(lastControl.frame.minY, reply.frame.maxY)
        XCTAssertTrue((0...32).contains(composerTop - lastControl.frame.maxY))
        XCTAssertEqual(composer.frame.minY, composerTop, accuracy: 1)
        XCTAssertTrue(sent.isHittable)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
    }

    @MainActor
    func testReopenedConversationEndsJustAboveComposer() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story", "--chat-long-history",
                               "--chat-from-home", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        let character = app.staticTexts["Branch preview"].firstMatch
        character.tap()
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let reply = app.scrollViews["chat.messages"].staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "I’m glad")
        ).firstMatch
        XCTAssertTrue(reply.isHittable)
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        character.tap()
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        let buttons = app.scrollViews["chat.messages"].buttons.matching(identifier: "Regenerate response")
        let lastButton = buttons.allElementsBoundByIndex.last
        guard let lastButton else { return XCTFail("Expected the final reply’s actions") }
        XCTAssertTrue(lastButton.isHittable)
        let gap = composer.frame.minY - lastButton.frame.maxY
        attach(app, "Reopened conversation")
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThan(gap, 32, "The last reply should rest immediately above the composer")
        app.scrollViews["chat.messages"].swipeUp()
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        // The lazy stack exposes fewer rows to accessibility after the keyboard reduces its height.
        guard let focusedButton = buttons.allElementsBoundByIndex.last else { return XCTFail("Missing final actions") }
        XCTAssertTrue(reply.isHittable, "The latest reply must remain visible as the keyboard opens")
        XCTAssertTrue(focusedButton.isHittable)
        XCTAssertGreaterThanOrEqual(focusedButton.frame.minY, reply.frame.maxY)
        XCTAssertTrue((0...32).contains(composer.frame.minY - focusedButton.frame.maxY))
        XCTAssertFalse(app.buttons["chat.scroll-to-bottom"].exists)
    }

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
        // On SE a raised keyboard leaves room for just two full paragraphs.
        let readingTop = min(200, max(app.navigationBars.firstMatch.frame.maxY, readingBottom * 0.4))
        let visibleParagraph = app.staticTexts.allElementsBoundByIndex.reversed().first {
            $0.label.hasPrefix("Paragraph ") && $0.frame.minY > readingTop && $0.frame.maxY < readingBottom && $0.isHittable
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
        attach(app, "Resumed following the active reply")
        XCTAssertTrue(app.buttons["chat.thinking"].isHittable)
        XCTAssertTrue(scrollButton.waitForNonExistence(timeout: 5))
        app.buttons["streaming.reply"].tap()
        let reply = streamingReply(in: scroll)
        XCTAssertTrue(reply.isHittable)
        let clearance = composer.frame.minY - reply.frame.maxY
        XCTAssertTrue((14...80).contains(clearance), "Reply clearance after resuming follow: \(clearance)")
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
    func testFollowingAGrowingReplyKeepsClearanceAboveTheComposer() {
        assertStreamingClearance(in: launch(["--chat-long-history"]))
    }

    @MainActor
    func testFollowingAShortReplyReservesSpaceForItsActions() {
        assertStreamingClearance(in: launch([]))
    }

    @MainActor
    private func assertStreamingClearance(in app: XCUIApplication) {
        let scroll = app.scrollViews["chat.messages"]
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        let text = streamingReply(in: scroll)
        app.buttons["Send message"].tap()
        let append = app.buttons["streaming.reply"]
        append.tap()
        XCTAssertTrue(text.isHittable)
        let firstHeight = text.frame.height
        let gap = composer.frame.minY - text.frame.maxY
        XCTAssertTrue((44...80).contains(gap), "Expected space for response actions, measured \(gap) pt")

        append.tap()
        append.tap()
        XCTAssertGreaterThan(text.frame.height, firstHeight)
        XCTAssertEqual(composer.frame.minY - text.frame.maxY, gap, accuracy: 3)
        XCTAssertFalse(app.buttons["chat.scroll-to-bottom"].exists)
        let lastLine = text.frame.maxY
        app.buttons["streaming.finish"].tap()
        guard let lastControl = scroll.buttons.matching(identifier: "Regenerate response").allElementsBoundByIndex.last
        else { return XCTFail("Missing completed reply actions") }
        XCTAssertEqual(text.frame.maxY, lastLine, accuracy: 3, "Completing the reply must not push its text upward")
        XCTAssertTrue((0...32).contains(composer.frame.minY - lastControl.frame.maxY))
    }

    @MainActor
    func testRegeneratingTallReplyKeepsNewReplyVisible() {
        let app = launch(["--chat-tall-reply"])
        let scroll = app.scrollViews["chat.messages"]
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        let prompt = scroll.staticTexts["Tell me a story."]
        app.buttons["Regenerate response"].tap()
        let typing = scroll.descendants(matching: .any).matching(identifier: "chat.typing").firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 5))
        let composerTop = composer.frame.minY
        XCTAssertTrue(prompt.isHittable)
        XCTAssertLessThan(prompt.frame.maxY, typing.frame.minY)
        XCTAssertTrue((14...80).contains(composerTop - typing.frame.maxY))
        app.buttons["streaming.think"].tap()
        let thinking = scroll.buttons["chat.thinking"]
        XCTAssertTrue(thinking.isHittable)
        XCTAssertLessThan(prompt.frame.maxY, thinking.frame.minY)
        XCTAssertLessThan(thinking.frame.maxY, composerTop)
        app.buttons["streaming.reply"].tap()
        let text = streamingReply(in: scroll)
        XCTAssertTrue(text.isHittable)
        XCTAssertTrue((14...80).contains(composerTop - text.frame.maxY))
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
        attach(app, "Short alternative after returning to the latest response")
        XCTAssertTrue(app.staticTexts["A short alternative response."].isHittable)
    }

    @MainActor
    func testSwitchingAnEarlierResponseKeepsTheReadingPosition() {
        let app = launch(["--chat-reply-in-history"])
        let scroll = app.scrollViews["chat.messages"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        let end = start.withOffset(CGVector(dx: 0, dy: 240))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["chat.scroll-to-bottom"].exists)
        let prompt = scroll.staticTexts["Which route should I take?"]
        let shortReply = scroll.staticTexts["The concise answer."]
        let expandedReply = scroll.staticTexts["The expanded answer."]
        XCTAssertTrue(shortReply.waitForExistence(timeout: 5))
        // The same swipe can leave the question hidden behind the small screen's toolbar.
        let clearance = app.navigationBars.firstMatch.frame.maxY + 64 - prompt.frame.minY
        if clearance > 0 {
            let target = start.withOffset(CGVector(dx: 0, dy: clearance))
            start.press(forDuration: 0.05, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(prompt.isHittable)
        let readingY = prompt.frame.minY

        scroll.buttons["Next response"].tap()
        XCTAssertTrue(expandedReply.isHittable)
        XCTAssertTrue(prompt.isHittable)
        XCTAssertEqual(prompt.frame.minY, readingY, accuracy: 3)

        scroll.buttons["Previous response"].tap()
        XCTAssertTrue(shortReply.isHittable)
        XCTAssertTrue(prompt.isHittable)
        XCTAssertEqual(prompt.frame.minY, readingY, accuracy: 3)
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
        let rowBounds = scroll.frame.insetBy(dx: 8, dy: 0)
        let visibleText = scroll.staticTexts.allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertFalse(visibleText.isEmpty, file: file, line: line)
        for text in visibleText {
            XCTAssertGreaterThanOrEqual(text.frame.minX, rowBounds.minX - 1, file: file, line: line)
            XCTAssertLessThanOrEqual(text.frame.maxX, rowBounds.maxX + 1, file: file, line: line)
        }
        let greeting = app.staticTexts["Welcome to the chat."]
        if greeting.isHittable {
            XCTAssertEqual(greeting.frame.minX, rowBounds.minX + 12, accuracy: 1, file: file, line: line)
        }
        let retry = app.buttons["Try Again"]
        if retry.isHittable {
            XCTAssertGreaterThanOrEqual(retry.frame.minX, rowBounds.minX + 16 - 1, file: file, line: line)
        }
    }

    @MainActor
    private func streamingReply(in scroll: XCUIElement) -> XCUIElement {
        scroll.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "A formatted", "A formatted")
        ).firstMatch
    }

    @MainActor
    private func launch(_ flags: [String]) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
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
