import XCTest

final class PersonasUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testForkOpensEditorAndAppearsUnderItsParent() {
        let app = XCUIApplication()
        app.launchArguments = ["--personas-ui-testing"]
        app.launch()

        app.buttons["Main Menu"].tap()
        app.buttons["Personas"].tap()
        XCTAssertTrue(app.navigationBars["Your Personas"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Your Personas")

        app.buttons["Fork Writer"].tap()
        XCTAssertTrue(app.navigationBars["Fork Persona"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Fork Persona editor")
        let prompt = app.textViews["persona.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue((prompt.value as? String)?.contains("Write clearly and concisely.") == true)
        prompt.tap()
        prompt.typeText(" Add useful examples.")
        app.buttons["Create Fork"].tap()

        XCTAssertTrue(app.navigationBars["Your Personas"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Writer Fork"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Expanded persona branch")
        app.buttons["Collapse 1 fork"].tap()
        XCTAssertFalse(app.buttons["Writer Fork"].exists)
        let expand = app.buttons["Expand 1 fork"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        expand.tap()
        XCTAssertTrue(app.buttons["Writer Fork"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Writer"].exists)
    }

    @MainActor
    func testEditUsesFullPageAndBackDiscardsDraft() {
        let app = XCUIApplication()
        app.launchArguments = ["--personas-ui-testing"]
        app.launch()

        app.buttons["Main Menu"].tap()
        app.buttons["Personas"].tap()
        app.buttons["More options for Writer"].tap()
        app.buttons["Edit"].tap()

        XCTAssertTrue(app.navigationBars["Edit Persona"].waitForExistence(timeout: 5))
        let prompt = app.textViews["persona.prompt"]
        XCTAssertEqual(prompt.value as? String, "Write clearly and concisely.")
        prompt.tap()
        prompt.typeText(" Unsaved draft")
        app.navigationBars["Edit Persona"].buttons.firstMatch.tap()

        XCTAssertTrue(app.navigationBars["Your Personas"].waitForExistence(timeout: 5))
        app.buttons["More options for Writer"].tap()
        app.buttons["Edit"].tap()
        XCTAssertEqual(app.textViews["persona.prompt"].value as? String, "Write clearly and concisely.")
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
