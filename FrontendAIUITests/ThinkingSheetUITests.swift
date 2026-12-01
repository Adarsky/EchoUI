import XCTest

final class ThinkingSheetUITests: XCTestCase {
    @MainActor
    func testExpandingAndCollapsingKeepsTheReasoningOpen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing"]
        app.launch()
        app.buttons["streaming.send"].tap()
        app.buttons["streaming.think"].tap()
        app.buttons["chat.thinking"].tap()

        let expand = app.buttons["chat.thinking.expand"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        let sheetTop = expand.frame.minY
        expand.tap()

        let collapse = app.buttons["chat.thinking.collapse"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 5))
        XCTAssertFalse(expand.exists)
        XCTAssertLessThan(collapse.frame.minY, app.frame.height * 0.25)
        collapse.tap()

        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        XCTAssertEqual(expand.frame.minY, sheetTop, accuracy: 3)
        XCTAssertTrue(expand.isHittable)
    }
}
