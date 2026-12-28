import XCTest
import UIKit

final class TypingIndicatorUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testWhitespaceKeepsIndicatorUntilVisibleTextArrives() {
        let app = launch()
        app.buttons["streaming.send"].tap()
        let dot = indicator(in: app)
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        app.buttons["streaming.chunk"].tap()
        app.buttons["streaming.whitespace"].tap()
        XCTAssertTrue(dot.exists)
        app.buttons["streaming.reply"].tap()
        XCTAssertTrue(dot.waitForNonExistence(timeout: 5))
        app.buttons["streaming.finish"].tap()
        XCTAssertTrue(app.buttons["Regenerate response"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testThinkingAndEmptyRegenerationDoNotLeaveAnIndicatorBehind() {
        let app = launch()
        app.buttons["streaming.send"].tap()
        let dot = indicator(in: app)
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        app.buttons["streaming.think"].tap()
        let thinking = app.buttons["chat.thinking"]
        XCTAssertTrue(thinking.waitForExistence(timeout: 5))
        XCTAssertTrue(dot.isHittable)
        XCTAssertLessThan(thinking.frame.maxY, dot.frame.minY)
        app.buttons["streaming.chunk"].tap()
        app.buttons["streaming.end-thinking"].tap()
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        app.buttons["streaming.reply"].tap()
        XCTAssertTrue(dot.waitForNonExistence(timeout: 5))
        app.buttons["streaming.finish"].tap()

        for _ in 0..<2 {
            app.buttons["Regenerate response"].tap()
            XCTAssertTrue(dot.waitForExistence(timeout: 5))
            app.buttons["streaming.chunk"].tap()
            app.buttons["streaming.whitespace"].tap()
            app.buttons["Stop generating"].tap()
            XCTAssertTrue(dot.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Regenerate response"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["1/1"].exists)
        }
    }

    @MainActor
    func testStoppingDuringThinkingRemovesDotsAndKeepsReasoningReadable() {
        let app = launch()
        app.buttons["streaming.send"].tap()
        app.buttons["streaming.think"].tap()
        let thinking = app.buttons["chat.thinking"]
        XCTAssertTrue(thinking.waitForExistence(timeout: 5))
        app.buttons["Stop generating"].tap()
        XCTAssertTrue(indicator(in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Regenerate response"].waitForExistence(timeout: 5))
        XCTAssertTrue(thinking.isHittable)
        thinking.tap()
        XCTAssertTrue(app.staticTexts["chat.thinking.title"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPulseRestartsAfterBackgroundingWithoutMovingItsLayout() throws {
        let app = launch()
        app.buttons["streaming.send"].tap()
        let dot = indicator(in: app)
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        try assertPulse(in: app, indicator: dot)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        try assertPulse(in: app, indicator: dot)
        app.buttons["Stop generating"].tap()
        XCTAssertTrue(dot.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testFailureRemovesTheIndicator() {
        let app = launch()
        app.buttons["streaming.send"].tap()
        let dot = indicator(in: app)
        XCTAssertTrue(dot.waitForExistence(timeout: 5))
        app.buttons["streaming.fail"].tap()
        XCTAssertTrue(dot.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "--streaming-chat-ui-testing", "--chat-controls-ui-testing",
            "--typing-indicator-ui-testing", "--chat-disable-send-animation"
        ] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func indicator(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "chat.typing").firstMatch
    }

    @MainActor
    private func assertPulse(in app: XCUIApplication, indicator: XCUIElement) throws {
        let center = CGPoint(x: indicator.frame.midX, y: indicator.frame.midY)
        // Accessibility reports the scaled drawing's bounds. Sample its fixed layout slot.
        let frame = CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16)
        var samples = Set<Data>()
        for _ in 0..<5 {
            let screenshot = app.screenshot().image
            let image = try XCTUnwrap(screenshot.cgImage)
            let scale = CGFloat(image.width) / app.frame.width
            let crop = CGRect(x: frame.minX * scale, y: frame.minY * scale,
                              width: frame.width * scale, height: frame.height * scale)
            let dotImage = try XCTUnwrap(image.cropping(to: crop))
            samples.insert(try XCTUnwrap(UIImage(cgImage: dotImage).pngData()))
            XCTAssertEqual(indicator.frame.midX, center.x, accuracy: 0.5)
            XCTAssertEqual(indicator.frame.midY, center.y, accuracy: 0.5)
        }
        XCTAssertGreaterThan(samples.count, 1, "The indicator should keep pulsing while awaiting a reply")
    }
}
