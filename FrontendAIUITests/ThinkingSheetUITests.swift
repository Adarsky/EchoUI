import XCTest

final class ThinkingSheetUITests: XCTestCase {
    @MainActor
    func testDraggingTheSheetBetweenMediumAndLargeDuringGeneration() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing"]
        app.launch()
        app.buttons["streaming.send"].tap()
        app.buttons["streaming.think"].tap()
        app.buttons["chat.thinking"].tap()

        let title = app.staticTexts["chat.thinking.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let mediumY = title.frame.minY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let centerX = app.frame.width / 2
        let mediumGrabber = origin.withOffset(CGVector(dx: centerX, dy: mediumY - 12))
        let top = origin.withOffset(CGVector(dx: centerX, dy: app.frame.height * 0.1))
        mediumGrabber.press(forDuration: 0.1, thenDragTo: top, withVelocity: .slow, thenHoldForDuration: 0.1)
        let largeY = title.frame.minY
        XCTAssertLessThan(largeY, mediumY - app.frame.height * 0.25)

        let largeGrabber = origin.withOffset(CGVector(dx: centerX, dy: largeY - 12))
        largeGrabber.press(forDuration: 0.1, thenDragTo: mediumGrabber, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertEqual(title.frame.minY, mediumY, accuracy: 3)
    }
}
