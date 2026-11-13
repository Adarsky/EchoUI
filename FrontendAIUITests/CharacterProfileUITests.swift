import XCTest

final class CharacterProfileUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testHistoryPushesFromProfileAndSelectionReturnsToChat() {
        let app = launchProfile()
        app.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["character.persona-picker"].isHittable)
        attachScreenshot(app, name: "Minimal conversation history")
        app.navigationBars["History"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["character.persona-picker"].waitForExistence(timeout: 5))

        app.buttons["History"].tap()
        app.buttons.containing(.staticText, identifier: "Luna: An earlier conversation.").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["An earlier conversation."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["History"].exists)
        XCTAssertFalse(app.buttons["character.persona-picker"].exists)
        app.buttons["Luna"].tap()
        app.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testEffortSliderSavesAcrossProfileVisits() {
        let app = launchProfile()
        let slider = app.descendants(matching: .any).matching(identifier: "character.thinking-effort").firstMatch
        let picker = app.buttons["character.thinking-effort-picker"]
        app.swipeUp()
        XCTAssertFalse(slider.exists)
        picker.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(slider.value as? String, "Medium")
        attachScreenshot(app, name: "Glassy thinking effort - Medium")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Medium"))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Luna"].tap()
        app.swipeUp()
        XCTAssertFalse(slider.exists)
        picker.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "Medium")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
        XCTAssertEqual(slider.value as? String, "Max")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        XCTAssertEqual(slider.value as? String, "Instant")
    }

    @MainActor
    func testEffortSliderDragPerformance() {
        let app = launchProfile()
        app.swipeUp()
        app.buttons["character.thinking-effort-picker"].tap()
        let slider = app.descendants(matching: .any).matching(identifier: "character.thinking-effort").firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        let left = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        let right = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTCPUMetric(application: app), XCTClockMetric()], options: options) {
            for _ in 0..<3 {
                left.press(forDuration: 0.05, thenDragTo: right, withVelocity: .slow, thenHoldForDuration: 0.05)
                right.press(forDuration: 0.05, thenDragTo: left, withVelocity: .slow, thenHoldForDuration: 0.05)
            }
        }
        XCTAssertEqual(slider.value as? String, "Instant")
    }

    @MainActor
    func testEffortChangesSaveOnlyWhenSliderCloses() {
        let app = launchProfile(arguments: ["--count-profile-saves"])
        app.swipeUp()
        let saveCount = app.staticTexts["character.settings-save-count"]
        let initialCount = Int(saveCount.label)!
        app.buttons["character.thinking-effort-picker"].tap()
        let slider = app.descendants(matching: .any).matching(identifier: "character.thinking-effort").firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(slider.value as? String, "Medium")
        XCTAssertEqual(Int(saveCount.label), initialCount)
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
            .press(forDuration: 0.05,
                   thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.05)
        XCTAssertEqual(slider.value as? String, "Max")
        XCTAssertEqual(Int(saveCount.label), initialCount)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertEqual(Int(saveCount.label), initialCount + 1)
    }

    @MainActor
    func testPersonaPopoverSelectsOverridesAndGlobal() {
        let app = launchProfile()
        let picker = app.buttons["character.persona-picker"]
        picker.tap()
        XCTAssertTrue(app.buttons["character.persona-global"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Persona menu with avatars")
        app.buttons.containing(.staticText, identifier: "Robin").firstMatch.tap()
        XCTAssertTrue(picker.label.contains("Robin"))
        picker.tap()
        app.buttons["character.persona-none"].tap()
        XCTAssertTrue(picker.label.contains("No Persona"))
        picker.tap()
        app.buttons["character.persona-global"].tap()
        XCTAssertTrue(picker.label.contains("Alex"))
        XCTAssertTrue(picker.label.contains("Using global persona"))
    }

    @MainActor
    private func launchProfile(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--character-profile-ui-testing"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["Luna"].waitForExistence(timeout: 5))
        app.buttons["Luna"].tap()
        XCTAssertTrue(app.buttons["character.persona-picker"].waitForExistence(timeout: 5))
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
