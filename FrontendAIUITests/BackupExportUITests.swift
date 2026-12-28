import XCTest

final class BackupExportUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFullExportPasswordOptionsAndDatabaseOnlySelection() {
        let app = XCUIApplication()
        app.launchArguments = ["-openRouterBalancePingEnabled", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["Main Menu"].waitForExistence(timeout: 10))
        app.buttons["Main Menu"].tap()
        app.buttons["Settings"].tap()
        let settings = app.buttons["Local data backup"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let full = app.buttons["Export Full Backup"]
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        XCTAssertTrue(full.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        full.tap()
        let password = app.secureTextFields["Backup password"]
        let confirm = app.secureTextFields["Confirm password"]
        let submit = app.buttons["Export"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        XCTAssertTrue(confirm.exists)
        XCTAssertFalse(submit.isEnabled)
        password.tap()
        password.typeText("sample-12345")
        confirm.tap()
        confirm.typeText("sample-1234")
        XCTAssertFalse(submit.isEnabled)
        confirm.typeText("5")
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        app.buttons["Cancel"].tap()
        app.buttons["Export Active Store"].tap()
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        XCTAssertFalse(submit.isEnabled)
        let toggle = app.switches["Encrypt with Password"].firstMatch
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(password.waitForNonExistence(timeout: 3))
        XCTAssertTrue(submit.isEnabled)
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testLargeBackupPickerOpensCancelsAndCanBeReopened() {
        let app = XCUIApplication()
        app.launchArguments = ["--backup-export-ui-testing"]
        app.launch()

        let status = app.staticTexts["backup.status"]
        let ready = NSPredicate(format: "label == %@", "Backup Ready")
        expectation(for: ready, evaluatedWith: status)
        waitForExpectations(timeout: 45)
        let byteCountLabel = app.staticTexts["backup.bytes"].label
        let bytes = Int64(byteCountLabel)
        XCTAssertGreaterThan(bytes ?? 0, 110 * 1_024 * 1_024, "Unexpected backup byte count: \(byteCountLabel)")

        for attempt in 1...2 {
            app.buttons["Export Test Backup"].tap()
            let browser = app.otherElements["Browse View (Picker)"]
            XCTAssertTrue(browser.waitForExistence(timeout: 15), "The large-file exporter must present without freezing.")
            // Files can reopen inside a remembered folder. Cancel is on its
            // Browse root; use the provider's stable navigation identifier.
            let back = app.buttons["BackButton"]
            if back.exists { back.tap() }
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Отмена", "Отменить"])).firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(cancel.isHittable)
            cancel.tap()

            let canceled = NSPredicate(format: "label == %@", "Export Canceled")
            expectation(for: canceled, evaluatedWith: status)
            waitForExpectations(timeout: 5)
            app.buttons["Check Responsiveness"].tap()
            XCTAssertEqual(app.staticTexts["backup.interactions"].label, "Interactions: \(attempt)")
        }
        app.buttons["Finish Backup Test"].tap()
        XCTAssertEqual(status.label, "Test Backup Removed")
    }
}
