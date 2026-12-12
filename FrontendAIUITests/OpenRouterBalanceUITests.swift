import XCTest

final class OpenRouterBalanceUITests: XCTestCase {
    @MainActor
    func testBalanceDetailsExpandAndCollapse() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-openRouterBalancePingEnabled", "YES",
            "-selectedServerUUID", "none"
        ]
        app.launch()

        app.buttons["Main Menu"].tap()
        app.buttons["Settings"].tap()

        let disclosure = app.buttons["settings.balance.disclosure"]
        let headerCell = app.cells.containing(.button, identifier: "settings.balance.disclosure").firstMatch
        let details = app.descendants(matching: .any)["settings.balance.details"].firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
        XCTAssertTrue(headerCell.exists)
        XCTAssertFalse(details.exists)
        let initialHeader = disclosure.frame
        let initialCell = headerCell.frame

        disclosure.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(app.frame.intersects(details.frame))
        XCTAssertEqual(disclosure.frame.minY, initialHeader.minY, accuracy: 1)
        XCTAssertEqual(disclosure.frame.height, initialHeader.height, accuracy: 1)
        XCTAssertEqual(headerCell.frame.minY, initialCell.minY, accuracy: 1)
        XCTAssertEqual(headerCell.frame.height, initialCell.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(details.frame.minY, headerCell.frame.maxY - 1)

        disclosure.tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
        XCTAssertTrue(disclosure.isHittable)
        XCTAssertEqual(disclosure.frame.minY, initialHeader.minY, accuracy: 1)
        XCTAssertEqual(disclosure.frame.height, initialHeader.height, accuracy: 1)
    }
}
