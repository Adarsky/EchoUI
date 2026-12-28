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
    func testHistoryRendersMarkdownAndOpensFormattedConversation() {
        let app = launchProfile(arguments: ["--history-markdown"])
        app.buttons["History"].tap()
        let row = app.buttons.containing(.staticText, identifier: "Plan a weekend in Rome").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.staticTexts["Luna: Start at the Pantheon, then walk to Piazza Navona."].exists)
        attachScreenshot(app, name: "Formatted conversation history")
        row.tap()
        XCTAssertTrue(app.buttons["chat.header.profile"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["History"].exists)
    }

    @MainActor
    func testCurrentAPIShowsServerModelAndThinkingEffort() {
        let app = launchProfile(arguments: ["--profile-openrouter"])
        app.swipeUp()
        let model = app.buttons["character.api-model"]
        let effort = app.buttons["character.thinking-effort-picker"]
        attachScreenshot(app, name: "Current API with OpenRouter")
        XCTAssertTrue(app.staticTexts["openrouter.ai"].exists)
        XCTAssertTrue(model.label.contains("deepseek/deepseek-v4-pro-0813"))
        XCTAssertTrue(effort.label.contains("Thinking Effort"))
        XCTAssertTrue(effort.label.contains("Medium"))
        XCTAssertTrue(effort.isHittable)
        XCTAssertFalse(app.switches["chat.markdown-instructions"].exists)
        model.tap()
        XCTAssertTrue(app.navigationBars["Character Model"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCharacterModelsRefreshAndReplaceTheSavedSnapshot() {
        let app = launchProfile(arguments: ["--profile-openrouter"])
        app.swipeUp()
        let model = app.buttons["character.api-model"]
        model.tap()

        let first = app.buttons["character.model.sample/release-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["character.model.sample/old-snapshot"].exists)
        app.buttons["character.model.refresh"].tap()
        let next = app.buttons["character.model.sample/release-2"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(first.exists)
        attachScreenshot(app, name: "Refreshed model catalog")
        next.tap()
        XCTAssertTrue(model.waitForExistence(timeout: 5))
        XCTAssertTrue(model.label.contains("sample/release-2"))
        XCTAssertTrue(app.buttons["character.thinking-effort-picker"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testServerEditorFiltersEffortsAfterSelectingModel() {
        let app = XCUIApplication()
        app.launchArguments = ["--character-profile-ui-testing", "--profile-server-editor"]
        app.launch()
        let models = app.buttons["api.model"]
        let efforts = app.buttons["api.thinking-effort"]
        XCTAssertTrue(models.waitForExistence(timeout: 5))
        models.tap()
        app.buttons["Limited"].tap()
        XCTAssertTrue(efforts.waitForExistence(timeout: 5))
        efforts.tap()
        XCTAssertTrue(app.buttons["High"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Low"].exists)
        XCTAssertFalse(app.buttons["Medium"].exists)
        XCTAssertFalse(app.buttons["Max"].exists)
        app.buttons["High"].tap()
        models.tap()
        app.buttons["Fixed"].tap()
        XCTAssertTrue(efforts.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testEffortSliderFollowsModelCapabilities() {
        let app = launchProfile(arguments: ["--profile-openrouter"])
        let usage = app.descendants(matching: .any).matching(identifier: "character.token-usage").firstMatch
        XCTAssertTrue(usage.waitForExistence(timeout: 5))
        XCTAssertTrue((usage.value as? String)?.contains("32") == true)
        attachScreenshot(app, name: "Character context usage")
        app.swipeUp()
        app.buttons["character.thinking-effort-picker"].tap()
        let slider = app.descendants(matching: .any).matching(identifier: "character.thinking-effort").firstMatch
        XCTAssertTrue(slider.isHittable)
        XCTAssertEqual(slider.value as? String, "Medium")
        attachScreenshot(app, name: "Thinking effort on first open")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertEqual(slider.value as? String, "High")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        XCTAssertEqual(slider.value as? String, "Default")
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
        XCTAssertEqual(slider.value as? String, "Default")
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
        XCTAssertEqual(slider.value as? String, "Default")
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
