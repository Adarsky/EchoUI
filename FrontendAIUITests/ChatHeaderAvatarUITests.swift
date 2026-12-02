import XCTest

final class ChatHeaderAvatarUITests: XCTestCase {
    @MainActor
    func testHeaderReflectsGenerationUntilStopped() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing", "--chat-header-avatar"]
        app.launch()

        let profileButtons = app.buttons.matching(identifier: "chat.header.profile")
        let avatar = profileButtons.firstMatch
        let generatingAvatar = profileButtons.matching(
            NSPredicate(format: "value == %@", "Generating response")
        ).firstMatch
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertEqual(avatar.label, "Bot")
        // The short profile label should hug its content inside the principal toolbar item.
        XCTAssertLessThan(avatar.frame.width, app.frame.width / 2)
        XCTAssertFalse(generatingAvatar.exists)
        let idleValue = avatar.value as? String
        attachScreenshot(app, name: "Chat header before generation")

        app.buttons["streaming.send"].tap()
        XCTAssertTrue(generatingAvatar.waitForExistence(timeout: 5))
        XCTAssertLessThan(generatingAvatar.frame.width, app.frame.width / 2)
        attachScreenshot(app, name: "Chat header during generation")

        app.buttons["Stop generating"].tap()
        XCTAssertTrue(generatingAvatar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(avatar.isHittable)
        XCTAssertEqual(avatar.value as? String, idleValue)
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
