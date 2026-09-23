import XCTest

final class CharacterEditorUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCreateRemainsAccessibleWhileEditingAndRequiresPhoto() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Main Menu"].tap()
        app.buttons["New Character"].tap()

        let navigationBar = app.navigationBars["New Character"]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 3))
        let createButton = navigationBar.buttons["Create"]
        XCTAssertTrue(createButton.exists)
        XCTAssertFalse(createButton.isEnabled)
        attachScreenshot(app, name: "New Character")

        let nameField = app.textFields["Name"]
        nameField.tap()
        nameField.typeText("Luna")
        app.buttons["Done"].tap()
        app.swipeUp()

        app.buttons["Expand Description"].tap()
        let expandedEditor = app.textViews.firstMatch
        XCTAssertTrue(expandedEditor.waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(identifier: "Done").count, 1)
        expandedEditor.tap()
        expandedEditor.typeText("A thoughtful creative partner.")
        app.navigationBars["Description"].buttons["Done"].tap()

        XCTAssertTrue(app.staticTexts["Add a photo to create this character."].waitForExistence(timeout: 3))
        XCTAssertFalse(createButton.isEnabled)
        XCTAssertTrue(createButton.isHittable)
        attachScreenshot(app, name: "Character Requires Photo")

        app.buttons["Expand Description"].tap()
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "A thoughtful creative partner.")
    }

    @MainActor
    func testLongDescriptionEditsWithoutDuplicateDoneButton() {
        let app = XCUIApplication()
        app.launchArguments = ["--character-editor-ui-testing"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Edit Character"].waitForExistence(timeout: 3))
        app.buttons["Edit Description"].tap()

        let expandedEditor = app.textViews.firstMatch
        XCTAssertTrue(expandedEditor.waitForExistence(timeout: 3))
        XCTAssertEqual(expandedEditor.value as? String, String(repeating: "A thoughtful creative partner.\n", count: 650) + "End of description.")
        XCTAssertEqual(app.buttons.matching(identifier: "Done").count, 1)

        expandedEditor.tap()
        expandedEditor.typeText("Added detail.")
        app.navigationBars["Description"].buttons["Done"].tap()

        XCTAssertTrue(app.navigationBars["Edit Character"].buttons["Save"].isEnabled)
        app.buttons["Edit Description"].tap()
        XCTAssertTrue((app.textViews.firstMatch.value as? String)?.contains("Added detail.") == true)
    }

    @MainActor
    func testBottomOfLongDescriptionStaysEditableAboveKeyboard() {
        let app = XCUIApplication()
        app.launchArguments = ["--character-editor-ui-testing"]
        app.launch()
        app.buttons["Edit Description"].tap()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        let originalText = editor.value as? String ?? ""
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.15)).tap()
        for _ in 0..<25 {
            editor.swipeUp(velocity: .fast)
        }
        attachScreenshot(app, name: "Description at bottom before editing")
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.97)).tap()
        editor.typeText("_BOTTOM\nNew final line.")

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY)
        attachScreenshot(app, name: "Description final line with keyboard")
        XCTAssertEqual(editor.value as? String, originalText + "_BOTTOM\nNew final line.")
        XCTAssertEqual(app.buttons.matching(identifier: "Done").count, 1)

        app.navigationBars["Description"].buttons["Done"].tap()
        app.buttons["Edit Description"].tap()
        XCTAssertEqual(editor.value as? String, originalText + "_BOTTOM\nNew final line.")
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
