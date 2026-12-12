import XCTest

final class ChatMessageSelectionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testNavigationTrashKeepsSelectionOnDismissalAndClosesGapsOnConfirmation() {
        let app = launchChat()
        let greeting = "Welcome to the chat."
        let firstPrompt = "Take the left path."
        let reply = "The road splits here."
        let lastPrompt = "Only in the original chat."

        let first = app.staticTexts[firstPrompt]
        let last = app.staticTexts[lastPrompt]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        let initialDistance = last.frame.minY - first.frame.maxY
        XCTAssertFalse(app.navigationBars.buttons["chat.selection.start"].exists)
        beginSelection(from: greeting, in: app)
        let count = app.navigationBars.staticTexts["chat.selection.count"]
        XCTAssertEqual(count.label, "1 selected")
        XCTAssertTrue(selectionButton(for: greeting, in: app).isSelected)
        XCTAssertFalse(selectionButton(for: reply, in: app).isSelected)
        selectionButton(for: lastPrompt, in: app).tap()
        selectionButton(for: reply, in: app).tap()
        selectionButton(for: lastPrompt, in: app).tap()
        XCTAssertTrue(selectionButton(for: reply, in: app).isSelected)
        XCTAssertFalse(selectionButton(for: lastPrompt, in: app).isSelected)
        XCTAssertEqual(count.label, "2 selected")

        let trash = app.navigationBars.buttons["chat.selection.delete"]
        let confirm = app.buttons["chat.delete.confirm"]
        trash.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.55)).tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertEqual(count.label, "2 selected")
        XCTAssertTrue(selectionButton(for: greeting, in: app).isSelected)
        XCTAssertTrue(selectionButton(for: reply, in: app).isSelected)

        trash.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(last.exists)
        XCTAssertTrue(app.staticTexts[greeting].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[reply].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars.buttons["chat.selection.cancel"].exists)
        XCTAssertLessThan(last.frame.minY - first.frame.maxY, initialDistance - 20)
    }

    @MainActor
    func testMessageMenuConfirmsDeletionWithKeyboardOpen() {
        let app = launchChat()
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let message = app.staticTexts["Only in the original chat."]
        message.press(forDuration: 1)
        app.collectionViews.buttons["Delete"].tap()
        let confirm = app.buttons["chat.delete.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(message.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The road splits here."].exists)
    }

    @MainActor
    func testDismissingThenConfirmingMiddleMessageDeletionWithKeyboardClosed() {
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-long-history"]
        app.launch()
        let scroll = app.scrollViews["chat.messages"]
        let previous = scroll.staticTexts["History message 22."]
        let target = scroll.staticTexts["History message 23."]
        let next = scroll.staticTexts["History message 24."]
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        let draft = "Show me streaming Markdown."
        let confirm = app.buttons["chat.delete.confirm"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, draft)
        XCTAssertFalse(app.keyboards.firstMatch.exists)

        target.press(forDuration: 1)
        app.collectionViews.buttons["Delete"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.14)).tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(target.isHittable)
        XCTAssertEqual(input.value as? String, draft)

        target.press(forDuration: 1)
        app.collectionViews.buttons["Delete"].tap()
        confirm.tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 5))
        XCTAssertTrue(previous.isHittable)
        XCTAssertTrue(next.isHittable)
        XCTAssertEqual(input.value as? String, draft)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    @MainActor
    func testNavigationCancelStaysInTheChatAndPreservesTheDraft() {
        let app = launchChat(reopenedStory: true)
        app.buttons["Open chat"].tap()
        let prompt = "Cool!"
        let replyPrefix = "I’m glad you liked the story."
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("Unsent draft")
        beginSelection(from: prompt, in: app)

        let promptButton = selectionButton(for: prompt, in: app)
        let delete = app.navigationBars.buttons["chat.selection.delete"]
        let cancel = app.navigationBars.buttons["chat.selection.cancel"]
        let count = app.navigationBars.staticTexts["chat.selection.count"]
        XCTAssertTrue(cancel.isHittable)
        XCTAssertFalse(app.navigationBars.buttons["Back"].exists)
        XCTAssertFalse(app.navigationBars.buttons["New Chat"].exists)
        XCTAssertFalse(input.exists)
        XCTAssertTrue(promptButton.isSelected)
        promptButton.tap()
        XCTAssertFalse(promptButton.isSelected)
        XCTAssertFalse(delete.isEnabled)
        XCTAssertEqual(count.label, "0 selected")

        promptButton.tap()
        selectionButton(for: replyPrefix, in: app).tap()
        XCTAssertTrue(delete.isEnabled)
        cancel.tap()

        XCTAssertTrue(app.staticTexts[prompt].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", replyPrefix)).firstMatch.exists)
        XCTAssertTrue(app.navigationBars.buttons["Back"].isHittable)
        XCTAssertFalse(delete.exists)
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Unsent draft")
    }

    @MainActor
    private func launchChat(reopenedStory: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing"]
        if reopenedStory { app.launchArguments.append("--chat-reopened-story") }
        app.launch()
        return app
    }

    @MainActor
    private func beginSelection(from text: String, in app: XCUIApplication) {
        let message = app.staticTexts[text]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.press(forDuration: 1)
        app.collectionViews.buttons["Select"].tap()
        XCTAssertTrue(selectionButton(for: text, in: app).waitForExistence(timeout: 5))
    }

    @MainActor
    private func selectionButton(for text: String, in app: XCUIApplication) -> XCUIElement {
        app.scrollViews["chat.messages"].buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
