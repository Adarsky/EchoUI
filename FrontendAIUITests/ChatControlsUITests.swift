import UIKit
import XCTest

@MainActor
final class ChatControlsUITests: XCTestCase {
    private func launch(_ flags: [String]) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--stories-ui-testing"] + flags
        app.launch()
        return app
    }

    private func open(_ name: String, flags: [String] = []) -> XCUIApplication {
        let app = launch(flags)
        let bot = app.staticTexts[name].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 7))
        bot.tap()
        XCTAssertTrue(app.buttons["chat.attach"].waitForExistence(timeout: 7))
        return app
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // On the plain dark fixture the gap between the plus and the text field
    // should be uniform. A second glass button draws a bright arc here.
    private func checkPlusBackground(_ button: XCUIElement) throws {
        let image = try XCTUnwrap(button.screenshot().image.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: 44, height: 44, bitsPerComponent: 8,
                                             bytesPerRow: 44, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 44, height: 44))
        let pixels = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
        let gap = (15..<29).flatMap { y in (35..<44).map { x in Int(pixels[y * 44 + x]) } }
        XCTAssertLessThan(try XCTUnwrap(gap.max()) - XCTUnwrap(gap.min()), 12)
    }

    func testAttachmentMenuReturnsToEmptyFocusedComposer() throws {
        let app = open("Swift Mentor")
        let field = app.descendants(matching: .any)["chat.input"].firstMatch
        let plus = app.buttons["chat.attach"]
        XCTAssertTrue(plus.wait(for: \.isHittable, toEqual: true, timeout: 5))
        try checkPlusBackground(plus)
        capture("Idle plus", in: app)
        let idleFrame = plus.frame
        let photos = app.buttons["Photos"]
        plus.tap()
        XCTAssertTrue(photos.wait(for: \.isHittable, toEqual: true, timeout: 3))
        let idleMenu = app.descendants(matching: .any)["chat.attach.menu"].firstMatch
        XCTAssertTrue(idleMenu.frame.contains(CGPoint(x: idleFrame.midX, y: idleFrame.midY)))
        XCTAssertEqual(idleMenu.frame.minX, idleFrame.midX - 32, accuracy: 2)
        capture("Menu without keyboard", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.25)).tap()
        XCTAssertTrue(photos.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertTrue(plus.isHittable, app.debugDescription)
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        let focusedFrame = plus.frame
        try checkPlusBackground(plus)
        capture("Focused plus", in: app)
        plus.press(forDuration: 0.24)
        XCTAssertTrue(photos.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertEqual(app.descendants(matching: .any)["chat.attach.menu"].firstMatch.frame.minX, 12, accuracy: 2)
        capture("Attachment menu", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.25)).tap()
        XCTAssertTrue(photos.waitForNonExistence(timeout: 3))
        XCTAssertTrue(keyboard.exists)
        XCTAssertTrue(plus.isHittable, app.debugDescription)
        XCTAssertEqual(plus.frame.minX, focusedFrame.minX, accuracy: 1)
        XCTAssertEqual(plus.frame.minY, focusedFrame.minY, accuracy: 1)
        capture("Back in composer", in: app)
    }

    func testMenuUsesLargeRowsAndPreservesFocusedDraft() {
        let app = open("Yuki", flags: ["--light-preview"])
        let field = app.descendants(matching: .any)["chat.input"].firstMatch
        field.tap()
        field.typeText("Still here")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let plus = app.buttons["chat.attach"]
        let anchor = plus.frame
        XCTAssertGreaterThanOrEqual(anchor.width, 44)
        XCTAssertGreaterThanOrEqual(anchor.height, 44)
        plus.tap()
        let camera = app.buttons["Camera"], photos = app.buttons["Photos"], files = app.buttons["Files"]
        XCTAssertTrue(photos.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(files.isHittable)
        XCTAssertEqual(camera.isEnabled, UIImagePickerController.isSourceTypeAvailable(.camera))
        XCTAssertGreaterThanOrEqual(photos.frame.height, 55)
        XCTAssertGreaterThanOrEqual(photos.frame.width, 240)
        XCTAssertEqual(camera.frame.height, photos.frame.height, accuracy: 1)
        XCTAssertEqual(files.frame.height, photos.frame.height, accuracy: 1)
        XCTAssertLessThanOrEqual(camera.frame.maxY, photos.frame.minY + 1)
        XCTAssertLessThanOrEqual(photos.frame.maxY, files.frame.minY + 1)
        XCTAssertLessThanOrEqual(files.frame.maxY, app.keyboards.firstMatch.frame.minY)
        capture("Menu with keyboard", in: app)
        XCTAssertLessThanOrEqual(files.frame.maxY, anchor.maxY)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width - 22, dy: photos.frame.midY)).tap()
        XCTAssertTrue(photos.waitForNonExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "Still here")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
    }

    func testFilesPickerOpensAndCancelsWithoutLosingDraft() {
        let app = open("Swift Mentor")
        let field = app.descendants(matching: .any)["chat.input"].firstMatch
        field.tap()
        field.typeText("Still here")
        for _ in 0..<2 {
            let plus = app.buttons["chat.attach"]
            XCTAssertTrue(plus.wait(for: \.isHittable, toEqual: true, timeout: 5))
            plus.tap()
            let files = app.buttons["Files"]
            XCTAssertTrue(files.wait(for: \.isHittable, toEqual: true, timeout: 3))
            files.tap()
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Отмена", "Отменить"])).firstMatch
            XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 8))
            cancel.tap()
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Still here")
        }
    }

    func testChoosingAPhotoKeepsTheDraftAndReadingPosition() {
        let app = launch(["--middle-story"])
        let bookmark = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'moment.open.'")).firstMatch
        XCTAssertTrue(bookmark.waitForExistence(timeout: 7))
        bookmark.tap()
        let line = app.staticTexts["Later, near the cliffs, we counted the ships. Entry 63"]
        XCTAssertTrue(line.wait(for: \.isHittable, toEqual: true, timeout: 7))
        let field = app.descendants(matching: .any)["chat.input"].firstMatch
        let top = line.frame.minY
        field.tap()
        field.typeText("Still here")
        XCTAssertEqual(line.frame.minY, top, accuracy: 3)
        app.buttons["chat.attach"].tap()
        XCTAssertTrue(app.buttons["Photos"].waitForExistence(timeout: 3))
        capture("Menu while reading", in: app)
        app.buttons["Photos"].tap()
        selectPhoto(at: 0, in: app)
        confirmPhotoSelection(in: app)
        let remove = app.buttons["chat.attachment.remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Still here")
        XCTAssertEqual(line.frame.minY, top, accuracy: 3)
        let keyboard = app.keyboards.firstMatch
        if !keyboard.exists { field.tap() }
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        let preview = app.buttons["chat.attachment.preview"]
        XCTAssertTrue(preview.isHittable)
        capture("Focused photo draft", in: app)
        preview.tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 4))
        app.buttons["media.close"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.isHittable && remove.isHittable)
        XCTAssertEqual(field.value as? String, "Still here")
        XCTAssertEqual(line.frame.minY, top, accuracy: 3)
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 3))
        XCTAssertEqual(line.frame.minY, top, accuracy: 3)
    }

    func testLandscapePhotoCanBeViewedAndRemovedAboveKeyboard() {
        let app = open("Yuki", flags: ["--landscape-chat"])
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        app.buttons["chat.attach"].tap()
        let picker = app.buttons["Photos"]
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        picker.tap()
        selectPhoto(at: 0, in: app)
        confirmPhotoSelection(in: app)
        let preview = app.buttons["chat.attachment.preview"]
        let remove = app.buttons["chat.attachment.remove"]
        XCTAssertTrue(preview.waitForExistence(timeout: 7))
        app.descendants(matching: .any)["chat.input"].firstMatch.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.isHittable && remove.isHittable)
        XCTAssertGreaterThanOrEqual(preview.frame.width, 72)
        XCTAssertLessThanOrEqual(preview.frame.maxY, keyboard.frame.minY)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Landscape photo draft"
        shot.lifetime = .keepAlways
        add(shot)
        let plus = app.buttons["chat.attach"]
        XCTAssertLessThanOrEqual(plus.frame.maxY, keyboard.frame.minY + 1)
        XCTAssertTrue(plus.isHittable && app.buttons["Send message"].isHittable)
        preview.tap()
        let close = app.buttons["media.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        close.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertTrue(remove.isHittable)
        remove.tap()
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3))
    }

    func testLandscapeMenuAboveKeyboard() {
        let app = open("Yuki", flags: ["--landscape-chat"])
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        let field = app.descendants(matching: .any)["chat.input"].firstMatch
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        app.buttons["chat.attach"].tap()
        let photos = app.buttons["Photos"], files = app.buttons["Files"]
        XCTAssertTrue(photos.waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Landscape menu"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(photos.isHittable && files.isHittable)
        XCTAssertGreaterThanOrEqual(photos.frame.height, 44)
        XCTAssertLessThanOrEqual(files.frame.maxY, keyboard.frame.minY)
    }

    func testNewChatToastCanBeSwipedAway() {
        let app = open("Swift Mentor")
        let plus = app.buttons["chat.attach"]
        let initialPosition = plus.frame
        app.buttons["New Chat"].tap()
        let toast = app.staticTexts["New chat started"]
        XCTAssertTrue(toast.waitForExistence(timeout: 2), app.debugDescription)
        XCTAssertLessThan(toast.frame.maxY, app.frame.height * 0.35)
        XCTAssertEqual(plus.frame.minY, initialPosition.minY, accuracy: 1)
        capture("New chat toast", in: app)
        toast.swipeUp()
        XCTAssertTrue(toast.waitForNonExistence(timeout: 1))
        XCTAssertTrue(plus.isHittable)
    }

    func testRapidEventsStackExpandAndDismissIndividually() {
        let app = open("Swift Mentor")
        let greeting = app.staticTexts["What are we building today?"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 5))
        greeting.press(forDuration: 0.8)
        app.buttons["Bookmark"].tap()
        app.buttons["New Chat"].tap()
        let toggle = app.buttons["chat.toasts.toggle"]
        XCTAssertTrue(toggle.exists || toggle.waitForExistence(timeout: 2), app.debugDescription)
        XCTAssertEqual(toggle.value as? String, "2")
        capture("Stacked toasts", in: app)
        toggle.tap()
        let first = app.staticTexts["New chat started"], second = app.staticTexts["Message bookmarked"]
        XCTAssertTrue(second.waitForExistence(timeout: 2), app.debugDescription)
        XCTAssertLessThan(first.frame.maxY, second.frame.minY)
        capture("Expanded toasts", in: app)
        first.swipeUp()
        XCTAssertTrue(first.waitForNonExistence(timeout: 1))
        XCTAssertTrue(second.exists)
        XCTAssertFalse(toggle.exists)
        XCTAssertTrue(second.waitForNonExistence(timeout: 5))
    }

    func testLargeTextStackYieldsToMenuAndKeepsBothEvents() {
        let app = open("Swift Mentor", flags: [
            "--light-preview", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"
        ])
        let newChat = app.buttons["New Chat"]
        newChat.tap()
        newChat.tap()
        let cards = app.staticTexts.matching(NSPredicate(format: "label == 'New chat started'"))
        cards.firstMatch.tap()
        XCTAssertTrue(cards.element(boundBy: 1).waitForExistence(timeout: 2), app.debugDescription)
        let first = cards.element(boundBy: 0), second = cards.element(boundBy: 1)
        capture("Large text toasts", in: app)
        XCTAssertFalse(first.frame.intersects(second.frame))
        app.buttons["chat.attach"].tap()
        XCTAssertTrue(app.buttons["Photos"].waitForExistence(timeout: 3))
        capture("Large text menu", in: app)
        XCTAssertFalse(first.isHittable || second.isHittable)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).tap()
        XCTAssertTrue(second.waitForExistence(timeout: 3))
        app.buttons.matching(identifier: "chat.toasts.dismiss").element(boundBy: 1).tap()
        XCTAssertTrue(second.waitForNonExistence(timeout: 1))
        XCTAssertTrue(first.exists)
    }
}
