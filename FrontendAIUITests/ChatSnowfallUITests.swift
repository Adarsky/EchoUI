import XCTest

final class ChatSnowfallUITests: XCTestCase {
    @MainActor
    func testSnowIsSharedAcrossChatsAndAppearanceScopes() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-from-home"]
        app.launch()
        app.staticTexts["Branch preview"].firstMatch.tap()

        let snow = app.switches["Falling Snow"].firstMatch
        func openAppearance() {
            app.buttons["chat.header.profile"].tap()
            let appearance = app.buttons["Chat Appearance"]
            if !appearance.isHittable { app.swipeUp() }
            appearance.tap()
            XCTAssertTrue(app.buttons["This Chat"].isSelected)
            if !snow.isHittable { app.swipeUp() }
            XCTAssertTrue(snow.isHittable)
        }

        func toggleSnow() {
            snow.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }

        openAppearance()
        let original = try XCTUnwrap(snow.value as? String)
        let updated = original == "1" ? "0" : "1"
        toggleSnow()
        XCTAssertEqual(snow.value as? String, updated)
        app.buttons["Global"].tap()
        XCTAssertEqual(snow.value as? String, updated)
        attachScreenshot(app, name: "Falling Snow preview")

        for _ in 0..<2 { app.navigationBars.buttons["BackButton"].tap() }
        XCTAssertTrue(app.scrollViews["chat.messages"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Falling Snow in conversation")

        // A new character and conversation with a preexisting custom style.
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story"]
        app.launch()
        app.buttons["Open chat"].tap()
        openAppearance()
        XCTAssertEqual(snow.value as? String, updated)
        toggleSnow()
        app.buttons["This Bot"].tap()
        XCTAssertEqual(snow.value as? String, original)
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
