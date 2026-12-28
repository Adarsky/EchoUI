import XCTest

final class ChatThemeWallpaperUITests: XCTestCase {
    @MainActor
    func testThemeWallpaperCanBePickedReplacedAndRemoved() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test selects the sample images in the simulator photo library.")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-reopened-story", "-chatWallpaperPath", ""]
        app.launch()
        app.buttons["Open chat"].tap()
        app.buttons["chat.header.profile"].tap()
        let appearance = app.buttons["Chat Appearance"]
        if !appearance.isHittable { app.swipeUp() }
        appearance.tap()
        app.buttons["This Bot"].tap()
        let row = app.buttons["themeEditor.wallpaper"]
        let chunkTime = app.buttons["appearance.chunkTime"]
        for _ in 0..<4 where !chunkTime.isHittable { app.swipeUp() }
        XCTAssertTrue(chunkTime.isHittable)
        XCTAssertFalse(row.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ==[c] 'Wallpaper'")).firstMatch.exists)
        let chatThemes = app.buttons["appearance.chatThemes"]
        for _ in 0..<4 where !chatThemes.isHittable { app.swipeDown() }
        chatThemes.tap()
        app.buttons["themeLibrary.newTheme"].tap()

        let title = "Wallpaper \(UUID().uuidString.prefix(6))"
        let name = app.textFields["themeEditor.name"]
        let theme = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'themeLibrary.edit.' AND label == %@", title)).firstMatch
        let editor = app.navigationBars["Edit Wallpaper"]
        let choosePhoto = app.buttons["wallpaperEditor.choosePhoto"]
        let canvas = app.descendants(matching: .any)["wallpaperEditor.canvas"].firstMatch
        let useWallpaper = editor.buttons["Use Wallpaper"]
        let options = app.buttons["wallpaperEditor.options"]
        let save = app.buttons["themeEditor.save"]

        func revealRow(_ state: String) {
            for _ in 0..<4 where !row.isHittable || row.frame.maxY > app.frame.maxY - 30 {
                app.swipeUp()
            }
            XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
            let matches = NSPredicate(format: "label == 'Wallpaper' AND value == %@", state)
            let reachedState = expectation(for: matches, evaluatedWith: row)
            wait(for: [reachedState], timeout: 5)
            XCTAssertTrue(row.isHittable)
            XCTAssertLessThan(row.frame.height, 70)
        }

        func chooseInitialPhoto() {
            row.tap()
            XCTAssertTrue(editor.buttons["BackButton"].waitForExistence(timeout: 5))
            XCTAssertTrue(choosePhoto.waitForExistence(timeout: 5))
            choosePhoto.tap()
            selectPhoto(at: 0, in: app)
            XCTAssertTrue(canvas.waitForExistence(timeout: 10), app.debugDescription)
        }

        func attach(_ title: String) {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = title
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        func reopenTheme() {
            XCTAssertTrue(theme.waitForExistence(timeout: 5))
            theme.tap()
            XCTAssertTrue(name.waitForExistence(timeout: 5))
        }

        func removeWallpaper() {
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            options.tap()
            app.buttons["Remove Wallpaper"].tap()
            XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        }

        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(title + "\n")
        revealRow("None")
        let emptyRowHeight = row.frame.height
        attach("Wallpaper row before choosing a photo")
        chooseInitialPhoto()
        editor.buttons["BackButton"].tap()
        revealRow("None")
        chooseInitialPhoto()
        useWallpaper.tap()
        revealRow("Custom")
        save.tap()

        reopenTheme()
        revealRow("Custom")
        XCTAssertEqual(row.frame.height, emptyRowHeight, accuracy: 1)
        attach("Theme with compact wallpaper row")
        row.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let initialWallpaper = canvas.screenshot().pngRepresentation
        attach("Edit Wallpaper with saved photo")
        options.tap()
        app.buttons["Choose Another Photo"].tap()
        selectPhoto(at: 1, in: app)
        XCTAssertTrue(useWallpaper.wait(for: \.isHittable, toEqual: true, timeout: 10))
        useWallpaper.tap()
        save.tap()

        reopenTheme()
        revealRow("Custom")
        row.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertNotEqual(initialWallpaper, canvas.screenshot().pngRepresentation, "The saved canvas should now show the second photo.")
        removeWallpaper()
        app.navigationBars["Edit Theme"].buttons["Cancel"].tap()

        reopenTheme()
        revealRow("Custom")
        row.tap()
        removeWallpaper()
        save.tap()

        reopenTheme()
        revealRow("None")
        let delete = app.buttons["themeEditor.delete"]
        for _ in 0..<4 where !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.isHittable)
        delete.tap()
        app.alerts.buttons["Delete Theme"].tap()
        XCTAssertTrue(theme.waitForNonExistence(timeout: 5))
    }
}
