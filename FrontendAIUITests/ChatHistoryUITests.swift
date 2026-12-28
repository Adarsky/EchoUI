import XCTest

final class ChatHistoryUITests: XCTestCase {
    @MainActor
    func testDeletingOpenConversationClearsItsMessages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing"]
        app.launch()
        let oldMessage = app.staticTexts["Only in the original chat."]
        XCTAssertTrue(oldMessage.waitForExistence(timeout: 5))
        app.buttons["chat.header.profile"].tap()
        app.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        deleteHistory("You: Only in the original chat.", in: app)
        XCTAssertTrue(app.staticTexts["No Conversations Yet"].waitForExistence(timeout: 5))
        returnToChat(in: app)
        XCTAssertFalse(oldMessage.exists && oldMessage.isHittable, "The deleted conversation remains visible.")
    }

    @MainActor
    func testDeletingAnotherConversationKeepsTheCurrentChat() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--character-profile-ui-testing"]
        app.launch()
        let current = app.staticTexts["The latest conversation."]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        app.buttons["chat.header.profile"].tap()
        app.buttons["History"].tap()
        deleteHistory("Luna: An earlier conversation.", in: app)
        returnToChat(in: app)
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(current.isHittable)
    }

    @MainActor
    private func deleteHistory(_ preview: String, in app: XCUIApplication) {
        let row = app.buttons.containing(.staticText, identifier: preview).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.press(forDuration: 1.0)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3), app.debugDescription)
        delete.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.navigationBars["History"].exists, app.debugDescription)
    }

    @MainActor
    private func returnToChat(in app: XCUIApplication) {
        app.navigationBars["History"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["History"].waitForExistence(timeout: 5))
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["chat.header.profile"].waitForExistence(timeout: 5))
    }
}
