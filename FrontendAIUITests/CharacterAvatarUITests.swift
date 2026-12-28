import XCTest

@MainActor
final class CharacterAvatarUITests: XCTestCase {
    private func openProfile() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--character-profile-ui-testing", "--profile-avatars"]
        app.launch()
        let profile = app.buttons["chat.header.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 5))
        profile.tap()
        XCTAssertTrue(app.buttons["character.avatar"].waitForExistence(timeout: 5))
        return app
    }

    private func pullDown(_ avatar: XCUIElement) {
        let start = avatar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 175)),
                    withVelocity: .slow, thenHoldForDuration: 0.18)
    }

    // A flick on the photo can now scroll the entire profile offscreen.
    // End the drag at rest to test the collapsed header in place.
    private func collapsePhoto(_ carousel: XCUIElement, distance: CGFloat = 74) {
        let start = carousel.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.65))
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(carousel.waitForNonExistence(timeout: 3))
    }

    func testScrollingPastTheExpandedHeaderMovesOnlyByTheDragDistance() {
        let app = openProfile()
        let avatar = app.buttons["character.avatar"]
        let carousel = app.buttons["character.avatar.carousel"]
        let tokens = app.descendants(matching: .any)["character.token-usage"].firstMatch
        pullDown(avatar)
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        let initialY = tokens.frame.minY
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
        let distance: CGFloat = 172
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)

        XCTAssertTrue(carousel.waitForNonExistence(timeout: 3))
        // UIScrollView uses the first few points to recognize a pan.
        XCTAssertEqual(initialY - tokens.frame.minY, distance, accuracy: 22)
    }

    func testLightFlickOpensButShortSlowPullDoesNot() {
        let app = openProfile()
        let avatar = app.buttons["character.avatar"]
        let carousel = app.buttons["character.avatar.carousel"]
        let tokens = app.descendants(matching: .any)["character.token-usage"].firstMatch
        let compactY = tokens.frame.minY
        let start = avatar.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: 48))
        start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        XCTAssertFalse(carousel.exists)
        start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        XCTAssertEqual(carousel.frame.width, app.frame.width, accuracy: 2)
        let expandedY = tokens.frame.minY
        XCTAssertGreaterThan(expandedY, compactY + 28)
        collapsePhoto(carousel, distance: min(74, expandedY - compactY))
        XCTAssertEqual(tokens.frame.minY, compactY, accuracy: 3)

        // A very short swipe can finish before the scroll view moves at all.
        // Both the portrait and the list below it must reach the open state.
        let flick = start.withOffset(CGVector(dx: 0, dy: 29))
        start.press(forDuration: 0.04, thenDragTo: flick,
                    withVelocity: XCUIGestureVelocity(rawValue: 160), thenHoldForDuration: 0)
        XCTAssertFalse(carousel.exists)
        start.press(forDuration: 0.04, thenDragTo: flick,
                    withVelocity: XCUIGestureVelocity(rawValue: 690), thenHoldForDuration: 0)
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        XCTAssertEqual(tokens.frame.minY, expandedY, accuracy: 3)
    }

    func testSecondFlickOnOpenPhotoDoesNotTriggerFullScreenViewer() {
        let app = openProfile()
        app.buttons["character.avatar"].tap()
        let carousel = app.buttons["character.avatar.carousel"]
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))

        let start = carousel.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.57))
        start.press(forDuration: 0.035, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 44)),
                    withVelocity: XCUIGestureVelocity(rawValue: 830), thenHoldForDuration: 0)

        let close = app.buttons["character.avatar.close"]
        XCTAssertFalse(close.exists)
        XCTAssertTrue(carousel.exists)
        carousel.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3))
    }

    func testFastPullAcrossTheTopOpensPhotosEvenFromSettings() {
        let app = openProfile()
        let avatar = app.buttons["character.avatar"]
        let carousel = app.buttons["character.avatar.carousel"]
        let tokens = app.descendants(matching: .any)["character.token-usage"].firstMatch
        let compactY = tokens.frame.minY
        avatar.tap()
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        carousel.swipeUp()
        XCTAssertTrue(carousel.waitForNonExistence(timeout: 3))
        XCTAssertTrue(!tokens.exists || tokens.frame.minY < compactY - 30)

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.16))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.94))
        start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        XCTAssertEqual(carousel.frame.width, app.frame.width, accuracy: 2)
        XCTAssertGreaterThan(tokens.frame.minY, compactY)
    }

    func testViewingPreviousPhotoDoesNotReplaceCurrent() {
        let app = openProfile()
        let avatar = app.buttons["character.avatar"]
        let carousel = app.buttons["character.avatar.carousel"]
        pullDown(avatar)
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        carousel.swipeLeft()
        carousel.tap()
        XCTAssertTrue(app.navigationBars["2 of 3"].waitForExistence(timeout: 3))
        app.swipeRight()
        XCTAssertTrue(app.navigationBars["1 of 3"].waitForExistence(timeout: 3))
        app.buttons["character.avatar.close"].tap()
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        collapsePhoto(carousel)
        XCTAssertTrue(avatar.waitForExistence(timeout: 3))
        avatar.tap()
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        XCTAssertEqual(carousel.value as? String, "1 of 3")
        XCTAssertTrue(app.buttons["History"].isHittable)
    }

    func testPullToExpandSwipeRestoreAndDelete() {
        let app = openProfile()
        let avatar = app.buttons["character.avatar"]
        let carousel = app.buttons["character.avatar.carousel"]
        let addPhoto = app.buttons["character.avatar.add"]
        XCTAssertTrue(addPhoto.isHittable)
        capture(app, "Compact")
        pullDown(avatar)
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        capture(app, "Expanded")
        XCTAssertEqual(carousel.frame.width, app.frame.width, accuracy: 2)
        carousel.swipeLeft()
        XCTAssertEqual(carousel.value as? String, "2 of 3")
        capture(app, "Previous")
        carousel.tap()
        let restore = app.buttons["character.avatar.restore"]
        let remove = app.buttons["character.avatar.delete"]
        let close = app.buttons["character.avatar.close"]
        XCTAssertTrue(restore.waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["2 of 3"].exists)
        capture(app, "Viewer")
        restore.tap()
        XCTAssertTrue(app.navigationBars["1 of 3"].waitForExistence(timeout: 3))
        XCTAssertFalse(restore.exists)
        capture(app, "Restored")
        remove.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["1 of 3"].exists)
        remove.tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 3))
        close.tap()
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        capture(app, "AfterDeletion")
        collapsePhoto(carousel)
        XCTAssertTrue(avatar.waitForExistence(timeout: 3))
        capture(app, "Collapsed")

        avatar.tap()
        XCTAssertTrue(carousel.waitForExistence(timeout: 3))
        carousel.swipeLeft()
        carousel.tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 3))
        remove.tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.navigationBars["1 of 1"].waitForExistence(timeout: 3))
        remove.tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        XCTAssertFalse(carousel.exists)
        XCTAssertFalse(avatar.exists)
        XCTAssertTrue(addPhoto.isHittable)
        capture(app, "NoPhoto")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let photo = XCTAttachment(screenshot: app.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }
}
