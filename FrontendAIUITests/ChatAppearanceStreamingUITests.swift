import XCTest

final class ChatAppearanceStreamingUITests: XCTestCase {
    @MainActor
    func testCompactPreviewAndChunkTimeSheet() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-openRouterBalancePingEnabled", "NO", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["Main Menu"].tap()
        app.buttons["Settings"].tap()
        XCTAssertFalse(app.buttons["Token Speed"].exists)
        app.buttons["Chat Appearance"].tap()

        let preview = app.descendants(matching: .any)["appearance.preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertLessThan(preview.frame.height, app.frame.height / 3)
        for action in ["Previous response", "Next response", "Regenerate response"] {
            XCTAssertFalse(preview.buttons[action].exists)
        }

        let chunkTime = app.buttons["appearance.chunkTime"]
        for _ in 0..<6 where !chunkTime.isHittable { app.swipeUp() }
        chunkTime.tap()
        let bar = app.navigationBars["Chunk Time"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        if app.frame.width < 600 {
            XCTAssertGreaterThan(bar.frame.minY, app.frame.height / 3)
        }

        let header = app.descendants(matching: .any)["appearance.chunkTime.header"].firstMatch
        let slider = app.sliders["Chunk time"]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        let reset = bar.buttons["Reset"]
        if reset.isEnabled { reset.tap() }
        XCTAssertEqual(Int(header.label.filter(\.isNumber)), 33)
        slider.adjust(toNormalizedSliderPosition: 0.65)
        XCTAssertTrue(header.label.hasPrefix("Chunk time:"))
        let newValue = try XCTUnwrap(Int(header.label.filter(\.isNumber)))
        XCTAssertNotEqual(newValue, 33)
        bar.buttons["Done"].tap()
        chunkTime.tap()
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertEqual(Int(header.label.filter(\.isNumber)), newValue)
        let example = app.descendants(matching: .any)["appearance.chunkTime.preview"].firstMatch
        let completed = NSPredicate(format: "value ENDSWITH %@", "morning light.")
        let reply = expectation(for: completed, evaluatedWith: example)
        wait(for: [reply], timeout: 8)
        XCTAssertTrue(app.frame.contains(example.frame))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Chunk time sheet"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        reset.tap()
        XCTAssertEqual(Int(header.label.filter(\.isNumber)), 33)
        bar.buttons["Done"].tap()
    }
}
