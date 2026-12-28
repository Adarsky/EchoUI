import XCTest

@MainActor
final class ChatFormatMenuUITests: XCTestCase {
    func testFormatTogglesOnTypedTextNextToAttachments() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--stories-ui-testing", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        let bot = app.staticTexts["Yuki"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 7))
        bot.tap()
        XCTAssertTrue(app.buttons["chat.attach"].waitForExistence(timeout: 5))
        let input = app.descendants(matching: .any)["chat.input"].firstMatch
        input.tap()
        input.typeText("Test")
        let word = input.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 25, dy: 10))
        word.doubleTap()
        choose("Bold", in: app)
        XCTAssertEqual(input.value as? String, "**Test**")
        word.doubleTap()
        choose("Bold", in: app)
        XCTAssertEqual(input.value as? String, "Test")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        input.typeText("New")
        XCTAssertEqual(input.value as? String, "New", "Typing should replace the still-selected word")
    }

    func testSpoilerFromSelectionHidesOnlyTheSelectedWordAfterSending() {
        let app = launch()
        let input = app.descendants(matching: .any)["chat.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        input.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 18, dy: 10)).doubleTap()
        choose("Spoiler", in: app)
        XCTAssertEqual(input.value as? String, "<spoiler>Show</spoiler> me streaming Markdown.")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        app.buttons["Send message"].tap()
        let spoiler = app.buttons["chat.spoiler.0"]
        XCTAssertTrue(spoiler.waitForExistence(timeout: 5))
        spoiler.tap()
        XCTAssertTrue(spoiler.waitForNonExistence(timeout: 5))
    }

    func testExpandedEditorFormatsTheSameDraft() {
        let app = launch(["--chat-long-draft"])
        let expand = app.buttons["Expand editor"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        expand.tap()
        let editor = app.textViews["expanded-editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let original = editor.value as? String ?? ""
        editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 34, dy: 26)).doubleTap()
        choose("Bold", in: app)
        let updated = original.replacingOccurrences(of: "Tell", with: "**Tell**")
        XCTAssertEqual(editor.value as? String, updated)
        app.buttons["Done"].tap()
        let input = app.descendants(matching: .any)["chat.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, updated)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    }

    private func launch(_ flags: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing",
                               "--chat-disable-send-animation", "-AppleInterfaceStyle", "Dark"] + flags
        app.launch()
        return app
    }

    private func choose(_ title: String, in app: XCUIApplication) {
        let format = app.descendants(matching: .any)["Format"].firstMatch
        XCTAssertTrue(format.wait(for: \.isHittable, toEqual: true, timeout: 4), app.debugDescription)
        capture("Selection")
        format.tap()
        let action = app.descendants(matching: .any)[title].firstMatch
        XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 4), app.debugDescription)
        capture("Format")
        action.tap()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
