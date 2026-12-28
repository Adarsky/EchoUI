import XCTest

final class ChatHeaderAvatarUITests: XCTestCase {
    @MainActor
    func testProfileSitsNextToTheBackButton() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story", "--chat-header-avatar"]
        app.launch()
        app.buttons["Open chat"].tap()

        let profile = app.buttons["chat.header.profile"]
        let back = app.navigationBars.buttons["BackButton"]
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(back.isHittable)
        attachScreenshot(app, name: "Chat header beside Back")
        XCTAssertGreaterThan(profile.frame.width, 100, "Allow room for both the avatar and name")
        let gap = profile.frame.minX - back.frame.maxX
        XCTAssertEqual(gap, 20, accuracy: 1)
        let newChat = app.buttons["New Chat"]
        XCTAssertTrue(newChat.isHittable)
        XCTAssertLessThan(profile.frame.maxX, newChat.frame.minX)
        profile.tap()
        XCTAssertTrue(app.buttons["character.avatar"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].tap()
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 5))
        back.tap()
        XCTAssertTrue(app.buttons["Open chat"].waitForExistence(timeout: 5))
    }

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
