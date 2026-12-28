import XCTest

final class PersonasUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testForkOpensEditorAndAppearsUnderItsParent() {
        let app = launchPersonas()
        attachScreenshot(app, name: "Your Personas")

        app.buttons["Fork Writer"].tap()
        XCTAssertTrue(app.navigationBars["Fork Persona"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Fork Persona editor")
        let prompt = app.textViews["persona.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue((prompt.value as? String)?.contains("Write clearly and concisely.") == true)
        prompt.tap()
        prompt.typeText("Give useful examples. ")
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
        let app = launchPersonas()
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
    func testCreateSelectClearAndDeletePersona() {
        let app = launchPersonas()
        app.buttons["New Persona"].tap()
        let field = app.textFields["persona.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Tutor")
        let prompt = app.textViews["persona.prompt"]
        prompt.tap()
        prompt.typeText("Ask one question at a time.")
        app.buttons["Create"].tap()
        let tutor = app.buttons["Tutor"]
        XCTAssertTrue(tutor.waitForExistence(timeout: 5))
        tutor.tap()
        XCTAssertEqual(tutor.value as? String, "Active")
        let header = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Tutor", "Default for chats")
        ).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 3))
        attachScreenshot(app, name: "Default persona")
        app.buttons["No persona"].tap()
        XCTAssertEqual(tutor.value as? String, "Inactive")
        tutor.tap()
        app.buttons["More options for Tutor"].tap()
        app.buttons["Delete"].tap()
        app.buttons["Delete Persona"].tap()
        XCTAssertTrue(tutor.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["No persona"].value as? String, "Active")
    }

    @MainActor
    func testAddingAndRemovingAPersonaPhotoPersists() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test uses the simulator’s stock photo library.")
        #endif
        let app = launchPersonas()
        func editWriter() {
            app.buttons["More options for Writer"].tap()
            app.buttons["Edit"].tap()
            XCTAssertTrue(app.navigationBars["Edit Persona"].waitForExistence(timeout: 5))
        }
        editWriter()
        let choosePhoto = app.buttons["Choose persona photo"]
        choosePhoto.tap()
        selectPhoto(at: 0, in: app)
        let canvas = app.descendants(matching: .any)["avatarEditor.canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        app.buttons["Rotate Left"].tap()
        app.buttons["Mirror"].tap()
        app.buttons["Use Photo"].tap()
        let remove = app.buttons["Remove Photo"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        editWriter()
        remove.tap()
        app.buttons["Save"].tap()
        editWriter()
        XCTAssertTrue(choosePhoto.waitForExistence(timeout: 5))
    }

    @MainActor
    private func launchPersonas() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--personas-ui-testing"]
        app.launch()

        app.buttons["Main Menu"].tap()
        app.buttons["Personas"].tap()
        XCTAssertTrue(app.navigationBars["Your Personas"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
