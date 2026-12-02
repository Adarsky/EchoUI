import XCTest

final class SettingsCustomizationUITests: XCTestCase {
    @MainActor
    func testHomeStatusStylesAndSavedSelection() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-openRouterBalancePingEnabled", "NO"]
        app.launch()

        func openSettings() {
            app.buttons["Main Menu"].tap()
            app.buttons["Settings"].tap()
            XCTAssertTrue(app.buttons["Chat Appearance"].waitForExistence(timeout: 5))
        }

        openSettings()
        XCTAssertFalse(app.buttons["App Icon"].exists)
        XCTAssertFalse(app.switches["chat.markdown-instructions"].exists)
        attach(app, name: "Settings customization")
        let statusSettings = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Home API Status")).firstMatch
        statusSettings.tap()

        let styles = ["coloredDot", "monochromeDot", "statusSymbols", "textOnly", "hidden"].map {
            app.buttons["settings.apiStatus.\($0)"]
        }
        for style in styles {
            XCTAssertTrue(style.exists)
            let example = style.identifier == "settings.apiStatus.hidden" ? "No subtitle" : "Local API • Online"
            XCTAssertTrue(style.label.contains(example), style.label)
        }
        let original = try XCTUnwrap(styles.first(where: { $0.isSelected }))
        let symbol = app.buttons["settings.apiStatus.statusSymbols"]
        let next = symbol.isSelected ? app.buttons["settings.apiStatus.coloredDot"] : symbol
        next.tap()
        XCTAssertTrue(next.isSelected)
        attach(app, name: "Home API status styles")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Echo UI"].waitForExistence(timeout: 5))
        attach(app, name: "Home with selected API status")
        openSettings()
        statusSettings.tap()
        XCTAssertTrue(next.isSelected)
        original.tap()
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
