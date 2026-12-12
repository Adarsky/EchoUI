import XCTest

final class ChatThemeLibraryUITests: XCTestCase {
    @MainActor
    func testSaveTwoThemesAndEditAnAssignedTheme() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        app.buttons["Open chat"].tap()
        app.buttons["chat.header.profile"].tap()
        let appearance = app.buttons["Chat Appearance"]
        if !appearance.isHittable { app.swipeUp() }
        appearance.tap()
        app.buttons["This Bot"].tap()

        let carousel = app.scrollViews["appearance.themeCarousel"]
        let save = app.buttons["appearance.newTheme"]
        let token = UUID().uuidString.prefix(4)
        let first = "Vesper \(token)"
        let second = "Daybreak \(token)"

        // Start from an existing palette when the library already has one.
        let swatches = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'appearance.theme.'"))
        if let swatch = swatches.allElementsBoundByIndex.first(where: { $0.isHittable }) { swatch.tap() }
        for _ in 0..<12 where !save.isHittable { carousel.swipeLeft() }
        XCTAssertTrue(save.isHittable)
        save.tap()
        saveNewTheme(first, in: app)
        let firstSwatch = swatches.matching(NSPredicate(format: "label == %@", first)).firstMatch
        XCTAssertTrue(firstSwatch.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue((firstSwatch.value as? String)?.contains("Branch preview") == true)
        attach(app, name: "Chat Appearance")

        app.buttons["appearance.chatThemes"].tap()
        let create = app.buttons["themeLibrary.newTheme"]
        create.tap()
        saveNewTheme(second, in: app)
        let library = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'themeLibrary.edit.'"))
        let original = library.matching(NSPredicate(format: "label == %@", first)).firstMatch
        let additional = library.matching(NSPredicate(format: "label == %@", second)).firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        XCTAssertTrue(additional.isSelected)
        additional.tap()
        let messages = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Your messages")).firstMatch
        messages.tap()
        let width = app.sliders["Width"]
        let previousWidth = width.value as? String
        width.adjust(toNormalizedSliderPosition: 0.18)
        let editedWidth = try XCTUnwrap(width.value as? String)
        XCTAssertNotEqual(previousWidth, editedWidth)
        app.navigationBars["Your Messages"].buttons["BackButton"].tap()
        let name = app.textFields["themeEditor.name"]
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        name.typeText(" II")
        app.buttons["themeEditor.save"].tap()
        let renamed = library.matching(NSPredicate(format: "label == %@", second + " II")).firstMatch
        XCTAssertTrue(renamed.waitForExistence(timeout: 5))
        XCTAssertTrue(renamed.isSelected)
        renamed.tap()
        messages.tap()
        XCTAssertEqual(width.value as? String, editedWidth)
        app.navigationBars["Your Messages"].buttons["BackButton"].tap()
        app.navigationBars["Edit Theme"].buttons["Cancel"].tap()
        attach(app, name: "Chat Themes")

        app.navigationBars["Chat Themes"].buttons.element(boundBy: 0).tap()
        let updated = swatches.matching(NSPredicate(format: "label == %@", second + " II")).firstMatch
        XCTAssertTrue(updated.wait(for: \.isSelected, toEqual: true, timeout: 5))
        for _ in 0..<12 where !save.isHittable { carousel.swipeLeft() }
        for _ in 0..<12 where !firstSwatch.isHittable { carousel.swipeRight() }
        firstSwatch.tap()
        XCTAssertTrue(firstSwatch.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(updated.isSelected)

        app.buttons["appearance.chatThemes"].tap()
        for theme in [original, renamed] {
            theme.tap()
            let delete = app.buttons["Delete Theme"]
            if !delete.isHittable {
                app.navigationBars["Edit Theme"].buttons["More"].tap()
            }
            delete.tap()
            app.alerts.buttons["Delete Theme"].tap()
            XCTAssertTrue(theme.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    private func saveNewTheme(_ title: String, in app: XCUIApplication) {
        let name = app.textFields["themeEditor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["themeEditor.save"].isEnabled)
        name.tap()
        name.typeText(title)
        app.buttons["themeEditor.save"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
