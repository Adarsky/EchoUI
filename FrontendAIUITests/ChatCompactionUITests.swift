import XCTest

@MainActor
final class ChatCompactionUITests: XCTestCase {
    private func open(_ options: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--stories-ui-testing", "--long-story", "--compact-ui"] + options
        app.launch()
        let bot = app.staticTexts["Mira"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 8))
        bot.tap()
        XCTAssertTrue(app.buttons["chat.header.profile"].waitForExistence(timeout: 6))
        return app
    }

    private func send(_ text: String, in app: XCUIApplication) {
        let field = app.descendants(matching: .any)["chat.input"].firstMatch
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 4))
        field.tap()
        field.typeText(text)
        app.buttons["Send message"].tap()
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertReply(_ text: String, in app: XCUIApplication) {
        let reply = app.scrollViews["chat.messages"].descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", text)).firstMatch
        XCTAssertTrue(reply.wait(for: \.isHittable, toEqual: true, timeout: 8))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    func testSeparateModelOriginalPinAndReset() {
        let app = open()
        send("/compact Keep the warning", in: app)
        let model = app.buttons["compact.model"]
        XCTAssertTrue(model.waitForExistence(timeout: 5))
        capture("Compact settings", app)
        model.tap()
        let summaryModel = app.buttons["character.model.Text only"]
        XCTAssertTrue(summaryModel.waitForExistence(timeout: 5))
        summaryModel.tap()
        let compact = app.buttons["compact.now"]
        XCTAssertTrue(compact.waitForExistence(timeout: 4))
        reveal(compact, in: app)
        compact.tap()
        let summary = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "[Text only]")).firstMatch
        XCTAssertTrue(compact.waitForNonExistence(timeout: 6))
        reveal(summary, in: app)
        XCTAssertFalse(app.staticTexts["Hidden draft"].exists)
        let originals = app.buttons["compact.originals"]
        reveal(originals, in: app)
        capture("Compact summary", app)
        originals.tap()
        let pin = app.buttons["compact.pin.2"]
        XCTAssertTrue(pin.waitForExistence(timeout: 4))
        pin.tap()
        XCTAssertTrue(pin.label.hasPrefix("Unpin"))
        capture("Original messages", app)
        app.navigationBars["Original messages"].buttons["BackButton"].tap()
        app.buttons["Done"].firstMatch.tap()
        send("Continue", in: app)
        assertReply("Original quote recalled · Studio Vision", in: app)
        send("/compact", in: app)
        let reset = app.buttons["compact.reset"]
        XCTAssertTrue(model.waitForExistence(timeout: 4))
        reveal(reset, in: app)
        reset.tap()
        app.alerts.buttons["Reset"].tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 3))
        app.buttons["Done"].firstMatch.tap()
        send("Continue", in: app)
        assertReply("Full conversation · Studio Vision", in: app)
    }

    func testAutomaticCompactionFromProfile() {
        let app = open(["--small-context"])
        app.buttons["chat.header.profile"].tap()
        let entry = app.buttons["character.compact"]
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 4))
        reveal(entry, in: app)
        entry.tap()
        let toggle = app.switches["compact.automatic"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        send("Continue", in: app)
        assertReply("Summary applied · Studio Vision", in: app)
    }

    func testCancelledCompactionDoesNotReplaceTheContext() {
        let app = open(["--slow-compact"])
        send("/compact", in: app)
        let compact = app.buttons["compact.now"]
        XCTAssertTrue(compact.waitForExistence(timeout: 5))
        reveal(compact, in: app)
        compact.tap()
        XCTAssertTrue(compact.wait(for: \.label, toEqual: "Cancel compaction", timeout: 3))
        compact.tap()
        XCTAssertTrue(compact.wait(for: \.label, toEqual: "Compact now", timeout: 3))
        app.buttons["Done"].firstMatch.tap()
        send("Continue", in: app)
        assertReply("Full conversation · Studio Vision", in: app)
    }

    func testRebuildRestoresOmittedTextAndAnExplicitReferenceRecallsItOnce() {
        let app = open()
        send("/compact", in: app)
        let compact = app.buttons["compact.now"]
        XCTAssertTrue(compact.waitForExistence(timeout: 5))
        reveal(compact, in: app)
        compact.tap()
        XCTAssertTrue(app.switches["compact.rebuild"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["Done"].firstMatch.tap()
        send("/compact Recheck warning", in: app)
        XCTAssertTrue(compact.waitForExistence(timeout: 4))
        reveal(compact, in: app)
        compact.tap()
        let rebuilt = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Rebuilt from the first warning")).firstMatch
        XCTAssertTrue(compact.waitForNonExistence(timeout: 5))
        reveal(rebuilt, in: app)
        app.buttons["Done"].firstMatch.tap()
        send("Repeat #2", in: app)
        assertReply("Original quote recalled · Studio Vision", in: app)
        send("Continue", in: app)
        assertReply("Summary applied · Studio Vision", in: app)
    }

    func testProviderFailureLeavesTheFullStoryInUse() {
        let app = open(["--compact-error"])
        send("/compact", in: app)
        let compact = app.buttons["compact.now"]
        XCTAssertTrue(compact.waitForExistence(timeout: 5))
        reveal(compact, in: app)
        compact.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["OK"].tap()
        XCTAssertFalse(app.buttons["compact.reset"].exists)
        app.buttons["Done"].firstMatch.tap()
        send("Continue", in: app)
        assertReply("Full conversation · Studio Vision", in: app)
    }
}
