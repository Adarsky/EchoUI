import XCTest

final class BackupExportUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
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
