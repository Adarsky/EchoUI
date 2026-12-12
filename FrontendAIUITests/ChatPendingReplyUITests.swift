import XCTest

final class ChatPendingReplyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testGeneratingFromAnExistingPromptAddsOnlyOneAssistantMessage() {
        let app = launchChat()
        let generate = app.buttons["Generate response"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.tap()
        XCTAssertTrue(app.buttons["Stop generating"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 12))
        XCTAssertFalse(generate.exists)

        let messages = app.scrollViews["chat.messages"]
        messages.staticTexts["Only in the original chat."].press(forDuration: 1)
        app.collectionViews.buttons["Select"].tap()
        let rows = messages.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.selection.'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows.matching(NSPredicate(format: "label BEGINSWITH 'You,'")).count, 2)
        XCTAssertEqual(rows.matching(NSPredicate(format: "label CONTAINS 'The river is clear. Go.'")).count, 1)
    }

    @MainActor
    func testTypingANewDraftStillSendsANewMessage() {
        let app = launchChat()
        let generate = app.buttons["Generate response"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        input.tap()
        input.typeText("Which way next?")
        XCTAssertFalse(generate.exists)
        app.buttons["Send message"].tap()
        XCTAssertTrue(app.scrollViews["chat.messages"].staticTexts["Which way next?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Stop generating"].exists)
    }

    @MainActor
    private func launchChat() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-pending-reply"]
        app.launch()
        return app
    }
}
