import XCTest
import Vision

final class FolderPagingUITests: XCTestCase {
    @MainActor
    func testScrollingTheChatListCollapsesTheSystemNavigationTitle() throws {
        let app = launchHome()
        let list = app.collectionViews.firstMatch
        let travelChat = app.staticTexts["Travel assistant"]
        let bar = app.navigationBars["Echo UI"]
        XCTAssertTrue(travelChat.waitForExistence(timeout: 5))
        XCTAssertTrue(travelChat.isHittable)
        let largeTitleHeight = bar.frame.height

        list.swipeUp()
        XCTAssertFalse(travelChat.exists && travelChat.isHittable)
        XCTAssertLessThan(bar.frame.height, largeTitleHeight)

        // UIKit can expose an offscreen large title in the accessibility tree.
        let image = try XCTUnwrap(bar.screenshot().image.cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let titles = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        XCTAssertTrue(titles.contains { $0.localizedCaseInsensitiveContains("Echo UI") }, "Visible title: \(titles)")

        list.swipeDown()
        XCTAssertTrue(app.buttons["All"].isSelected && travelChat.isHittable)
        XCTAssertEqual(bar.frame.height, largeTitleHeight, accuracy: 1)
    }

    @MainActor
    func testHorizontalSwipesOnEmptySpaceAndAChatKeepTheFolderSelected() {
        let app = launchHome()
        let work = app.buttons["Work"]
        let workChat = app.staticTexts["Work assistant"]
        let travelChat = app.staticTexts["Travel assistant"]
        work.tap()
        XCTAssertTrue(work.wait(for: \.isSelected, toEqual: true, timeout: 3))

        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.70))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.70))
        for (start, end) in [(right, left), (left, right)] {
            start.press(forDuration: 0.05, thenDragTo: end)
            XCTAssertTrue(work.isSelected && workChat.isHittable)
            XCTAssertFalse(travelChat.exists && travelChat.isHittable)
        }

        workChat.swipeRight()
        XCTAssertTrue(app.buttons["Pin"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(work.isSelected)
    }

    @MainActor
    func testFolderButtonsFilterTheChatList() {
        let app = launchHome()
        let workChat = app.staticTexts["Work assistant"]
        let travelChat = app.staticTexts["Travel assistant"]
        func button(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
        }

        button("Travel").tap()
        XCTAssertTrue(button("Travel").wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertTrue(travelChat.isHittable)
        XCTAssertFalse(workChat.exists && workChat.isHittable)

        for name in ["Work", "Travel", "Work"] {
            button(name).tap()
        }
        XCTAssertTrue(button("Work").wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertTrue(workChat.isHittable)
        XCTAssertFalse(travelChat.exists && travelChat.isHittable)

        button("All").tap()
        XCTAssertTrue(button("All").wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertTrue(workChat.isHittable && travelChat.isHittable)
    }

    @MainActor
    private func launchHome() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--folder-paging-ui-testing"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        return app
    }
}
