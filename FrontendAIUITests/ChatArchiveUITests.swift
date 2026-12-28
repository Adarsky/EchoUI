import XCTest

final class ChatArchiveUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testDeliberatePullRevealsArchiveAndUpwardSwipeHidesIt() {
        let app = launchHome()
        let list = app.collectionViews.firstMatch
        let archiveRow = control("home.archive.row", in: app)
        XCTAssertFalse(archiveRow.exists)

        drag(in: list, from: 0.34, to: 0.37)
        XCTAssertFalse(archiveRow.exists)

        drag(in: list, from: 0.34, to: 0.70)
        XCTAssertTrue(archiveRow.waitForExistence(timeout: 5))
        XCTAssertTrue(archiveRow.isHittable)

        drag(in: list, from: 0.66, to: 0.32)
        XCTAssertTrue(archiveRow.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testFastSwipeHidesArchiveAndAllowsAnotherPullOnShortList() {
        let app = launchHome()
        let list = app.collectionViews.firstMatch
        let archiveRow = control("home.archive.row", in: app)
        drag(in: list, from: 0.34, to: 0.70)
        XCTAssertTrue(archiveRow.waitForExistence(timeout: 5))

        list.swipeUp(velocity: .fast)
        XCTAssertTrue(archiveRow.waitForNonExistence(timeout: 5))

        drag(in: list, from: 0.34, to: 0.70)
        XCTAssertTrue(archiveRow.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func testReturningToTopOfLongListKeepsArchiveHidden() {
        let app = launchHome(longList: true)
        let list = app.collectionViews.firstMatch
        let folder = app.buttons["Projects"].firstMatch
        let archiveRow = control("home.archive.row", in: app)
        drag(in: list, from: 0.34, to: 0.70)
        XCTAssertTrue(archiveRow.waitForExistence(timeout: 5))
        XCTAssertTrue(folder.isHittable)

        drag(in: list, from: 0.72, to: 0.32)
        XCTAssertFalse(folder.exists && folder.isHittable)

        drag(in: list, from: 0.28, to: 0.90)
        XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(archiveRow.exists)
    }

    @MainActor
    func testArchiveRowOpensTheArchivedChatList() {
        let app = launchHome()
        XCTAssertFalse(app.staticTexts["Previous project"].exists)
        XCTAssertFalse(app.staticTexts["Old conversation"].exists)

        drag(in: app.collectionViews.firstMatch, from: 0.34, to: 0.70)
        let archiveRow = control("home.archive.row", in: app)
        XCTAssertTrue(archiveRow.waitForExistence(timeout: 5))
        XCTAssertEqual(archiveRow.label, "Archive")
        XCTAssertEqual(
            archiveRow.value as? String,
            "Old conversation, Previous project, Reading club, Release checklist, Weekend ideas, Yearly review"
        )
        capture("Revealed Archive Row", in: app)
        archiveRow.tap()

        XCTAssertTrue(control("home.archive.list", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Previous project"].isHittable)
        XCTAssertTrue(app.staticTexts["Old conversation"].isHittable)
        let activeChat = app.staticTexts["Project planner"]
        XCTAssertFalse(activeChat.exists && activeChat.isHittable)
        capture("Archived Chats", in: app)

        app.staticTexts["Previous project"].tap()
        XCTAssertTrue(app.buttons["chat.header.profile"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testArchivingAndRestoringChatPreservesItsFolderMembership() {
        let app = launchHome()
        let folder = app.buttons["Projects"].firstMatch
        let chat = app.staticTexts["Project planner"].firstMatch
        folder.tap()
        XCTAssertTrue(folder.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(chat.isHittable)
        XCTAssertFalse(app.staticTexts["Previous project"].exists)

        chat.press(forDuration: 0.8)
        let archive = control("chat.archive.action", in: app)
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        archive.tap()
        XCTAssertTrue(chat.waitForNonExistence(timeout: 5))

        app.buttons["Main Menu"].tap()
        let openArchive = control("home.archive.open", in: app)
        XCTAssertTrue(openArchive.waitForExistence(timeout: 5))
        openArchive.tap()
        XCTAssertTrue(control("home.archive.list", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(chat.wait(for: \.isHittable, toEqual: true, timeout: 5))

        chat.press(forDuration: 0.8)
        let restore = control("chat.archive.restore", in: app)
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        XCTAssertTrue(chat.waitForNonExistence(timeout: 5))

        app.navigationBars["Archived Chats"].buttons.firstMatch.tap()
        XCTAssertTrue(folder.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(chat.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    private func launchHome(longList: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--chat-archive-ui-testing"]
        if longList { app.launchArguments.append("--chat-archive-long-list") }
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["Project planner"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func control(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func drag(in list: XCUIElement, from startY: CGFloat, to endY: CGFloat) {
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
