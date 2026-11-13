import XCTest

final class ChatBranchingUITests: XCTestCase {
    @MainActor
    func testCreatingBranchShowsDividerAndOpensOriginalChat() {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing"]
        app.launch()
        let reply = app.staticTexts["The road splits here."]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["chat.branch-origin"].exists)
        reply.press(forDuration: 1)
        app.buttons["Branch to New Chat"].tap()

        let divider = app.buttons["chat.branch-origin"]
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        XCTAssertTrue(divider.isHittable)
        XCTAssertFalse(app.staticTexts["Only in the original chat."].exists)
        XCTAssertTrue(divider.label.hasPrefix("Branched on "))
        attachScreenshot(app, name: "New branch divider")
        divider.tap()
        XCTAssertTrue(app.staticTexts["Only in the original chat."].waitForExistence(timeout: 5))
        XCTAssertTrue(divider.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testReopenedBranchPlacesDividerBeforeContinuation() {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-existing-branch"]
        app.launch()
        let divider = app.buttons["chat.branch-origin"]
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        let fork = app.staticTexts["The road splits here."]
        let continuation = app.staticTexts["Only in this branch."]
        XCTAssertTrue(fork.exists)
        XCTAssertTrue(continuation.exists)
        XCTAssertLessThan(fork.frame.maxY, divider.frame.minY)
        XCTAssertLessThan(divider.frame.maxY, continuation.frame.minY)
        attachScreenshot(app, name: "Reopened branch with continuation")
        divider.tap()
        XCTAssertTrue(app.staticTexts["Only in the original chat."].waitForExistence(timeout: 5))
        XCTAssertFalse(continuation.exists)
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
