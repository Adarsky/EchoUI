import XCTest

final class MarkdownSpoilerUITests: XCTestCase {
    @MainActor
    func testSpoilersHideStreamingTextAndRevealIndependently() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--markdown-ui-testing", "--markdown-spoilers-ui-testing"]
        app.launch()

        let spoilers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.spoiler.'"))
        let lantern = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "blue lantern", "blue lantern")
        ).firstMatch
        XCTAssertTrue(spoilers.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(lantern.exists)
        app.buttons["markdown.append"].tap()
        XCTAssertEqual(spoilers.count, 2)
        XCTAssertFalse(lantern.exists)
        XCTAssertFalse(app.links["the star chart"].exists)

        spoilers.element(boundBy: 0).tap()
        XCTAssertTrue(lantern.waitForExistence(timeout: 5))
        XCTAssertEqual(spoilers.count, 1)
        XCTAssertFalse(app.links["the star chart"].exists)

        spoilers.firstMatch.tap()
        let link = app.links["the star chart"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        // TextKit's accessibility frame spans both lines when the link wraps.
        link.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1))
            .withOffset(CGVector(dx: 5, dy: -7)).tap()
        XCTAssertTrue(app.alerts["Open external link?"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRevealedOpenSpoilerStaysRevealedWhenTheRestArrives() {
        let app = XCUIApplication()
        app.launchArguments = ["--markdown-ui-testing", "--markdown-spoilers-ui-testing"]
        app.launch()
        let spoilers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.spoiler.'"))
        XCTAssertTrue(spoilers.firstMatch.waitForExistence(timeout: 5))
        spoilers.firstMatch.tap()
        app.buttons["markdown.append"].tap()

        let fullClue = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "lantern above the gate", "lantern above the gate")
        ).firstMatch
        XCTAssertTrue(fullClue.waitForExistence(timeout: 5))
        XCTAssertEqual(spoilers.count, 1)
    }
}
