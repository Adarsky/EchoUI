import XCTest

final class ChatInteractionUITests: XCTestCase {
    @MainActor
    func testOpeningChatFromListUsesSelectedCharacter() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--folder-paging-ui-testing"]
        app.launch()

        for name in ["Travel assistant", "Work assistant"] {
            let row = app.staticTexts[name]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5))
            XCTAssertTrue(app.scrollViews["chat.messages"].staticTexts["Hello"].waitForExistence(timeout: 5))
            app.navigationBars.buttons["BackButton"].tap()
        }
    }

    @MainActor
    func testAssistantMessageMenuShowsChatActions() {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing"]
        app.launch()

        let reply = app.scrollViews["chat.messages"].staticTexts["The road splits here."]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        reply.press(forDuration: 1)

        let actions = app.collectionViews.buttons
        XCTAssertTrue(actions["Copy"].waitForExistence(timeout: 5))
        for title in ["Edit", "Branch to New Chat", "Select", "Delete"] {
            XCTAssertTrue(actions[title].exists, "Missing menu action: \(title)")
        }
        XCTAssertFalse(app.buttons["chat.delete.confirm"].exists)
        attachScreenshot(app, name: "Assistant message context menu")
    }

    @MainActor
    func testCopyMessageShowsTemporaryConfirmationAtTop() {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing"]
        app.launch()

        let message = app.staticTexts["The road splits here."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.press(forDuration: 1)
        app.buttons["Copy"].tap()

        let confirmation = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "Copied to clipboard")
        ).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        XCTAssertLessThan(confirmation.frame.maxY, app.frame.midY)
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testGreetingHasNoControlsButCompletedReplyDoes() {
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing", "--chat-greeting"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Welcome to the chat."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Previous response"].exists)
        XCTAssertFalse(app.buttons["Next response"].exists)
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        app.buttons["streaming.send"].tap()
        app.buttons["streaming.think"].tap()
        app.buttons["streaming.reply"].tap()
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        app.buttons["streaming.finish"].tap()
        XCTAssertTrue(app.buttons["Regenerate response"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "Regenerate response").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "Previous response").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "Next response").count, 1)
        attachScreenshot(app, name: "Greeting without controls above completed reply")
    }

    @MainActor
    func testControlsWaitForCompletionAndHaveEqualTouchTargets() {
        let app = launchManualChat()
        app.buttons["streaming.send"].tap()
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        app.buttons["streaming.think"].tap()
        XCTAssertTrue(app.buttons["chat.thinking"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Previous response"].exists)
        XCTAssertFalse(app.buttons["Next response"].exists)
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        app.buttons["streaming.reply"].tap()
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        app.buttons["streaming.finish"].tap()
        let regenerate = app.buttons["Regenerate response"]
        XCTAssertTrue(regenerate.waitForExistence(timeout: 5))
        let previous = app.buttons["Previous response"]
        let next = app.buttons["Next response"]
        XCTAssertEqual(previous.frame.width, next.frame.width, accuracy: 0.5)
        XCTAssertEqual(previous.frame.height, next.frame.height, accuracy: 0.5)
        XCTAssertEqual(previous.frame.width, regenerate.frame.width, accuracy: 0.5)
        XCTAssertEqual(previous.frame.height, regenerate.frame.height, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(regenerate.frame.width, 44)
        XCTAssertGreaterThanOrEqual(regenerate.frame.height, 44)
        attachScreenshot(app, name: "Completed reply with equal action buttons")
        regenerate.tap()
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        XCTAssertFalse(app.buttons["Previous response"].exists)
        app.buttons["streaming.think"].tap()
        app.buttons["streaming.reply"].tap()
        app.buttons["Stop generating"].tap()
        XCTAssertTrue(regenerate.waitForExistence(timeout: 5))
        XCTAssertTrue(previous.isEnabled)
        XCTAssertTrue(next.isEnabled)
        previous.tap()
        XCTAssertTrue(app.staticTexts["1/2"].exists)
        next.tap()
        XCTAssertTrue(app.staticTexts["2/2"].exists)
    }

    @MainActor
    func testStoppingDuringThinkingRevealsControls() {
        let app = launchManualChat()
        app.buttons["streaming.send"].tap()
        app.buttons["streaming.think"].tap()
        XCTAssertFalse(app.buttons["Regenerate response"].exists)
        app.buttons["Stop generating"].tap()
        XCTAssertTrue(app.buttons["Regenerate response"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.thinking"].exists)
    }

    @MainActor
    func testEditIsDisabledWhileAReplyIsBeingGenerated() {
        let app = launchManualChat()
        app.buttons["streaming.send"].tap()
        app.buttons["streaming.reply"].tap()
        let prompt = app.staticTexts["Show me streaming Markdown."]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))

        prompt.press(forDuration: 1)
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertFalse(edit.isEnabled)
        // Copy dismisses the menu without changing the message or stream.
        app.buttons["Copy"].tap()
        XCTAssertFalse(app.textViews["message-editor.text"].exists)

        app.buttons["streaming.finish"].tap()
        prompt.press(forDuration: 1)
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertTrue(edit.isEnabled)
        edit.tap()
        XCTAssertTrue(app.textViews["message-editor.text"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["message-editor.text"].value as? String, "Show me streaming Markdown.")
    }

    @MainActor
    func testScrollDownButtonReturnsToLatestMessageAndHides() {
        let app = launchManualChat(longHistory: true)
        let button = app.buttons["chat.scroll-to-bottom"]
        XCTAssertFalse(button.exists)
        let scroll = app.scrollViews.firstMatch
        scroll.swipeDown()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
        attachScreenshot(app, name: "Scroll to latest button above composer")
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["History message 24."].isHittable)
        // Sending from history preserves the reader's position until they choose to follow.
        scroll.swipeDown()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        app.buttons["streaming.send"].tap()
        XCTAssertTrue(button.exists)
        app.buttons["streaming.think"].tap()
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.thinking"].isHittable)
    }

    @MainActor
    private func launchManualChat(longHistory: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing"]
        if longHistory { app.launchArguments.append("--chat-long-history") }
        app.launch()
        return app
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
