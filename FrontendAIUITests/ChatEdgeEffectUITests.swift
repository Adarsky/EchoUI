import XCTest

final class ChatEdgeEffectUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testHistoryScrollsBeneathHeaderAndComposerWithAndWithoutKeyboard() {
        assertHistoryUnderlapsBars()
    }

    @MainActor
    func testMultilineComposerKeepsHistoryUnderlappingWithAndWithoutKeyboard() {
        assertHistoryUnderlapsBars(flags: ["--chat-long-draft"])
    }

    @MainActor
    private func assertHistoryUnderlapsBars(flags: [String] = [],
                                          file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-long-history"] + flags
        app.launch()

        let scroll = app.scrollViews["chat.messages"]
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        let header = app.navigationBars["Streaming preview"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(input.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(header.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), file: file, line: line)

        // Leave content on both sides of the viewport so the screenshots expose
        // the native edge treatment, rather than the empty ends of the history.
        scroll.swipeDown()
        scroll.swipeDown()
        XCTAssertTrue(app.buttons["chat.scroll-to-bottom"].waitForExistence(timeout: 5), file: file, line: line)
        attach(app, "History beneath header and composer - keyboard closed")
        assertUnderlap(scroll: scroll, header: header, composer: composer, file: file, line: line)
        assertHistoryReachesScreenBottom(scroll: scroll, app: app, file: file, line: line)

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(input.waitForExistence(timeout: 5), file: file, line: line)
        assertHistoryReachesScreenBottom(scroll: scroll, app: app, file: file, line: line)
        attach(app, "History reaches screen bottom in landscape")
        XCUIDevice.shared.orientation = .portrait
        assertHistoryReachesScreenBottom(scroll: scroll, app: app, file: file, line: line)

        let viewportBeforeFocus = scroll.frame
        guard let visibleMessage = scroll.staticTexts.allElementsBoundByIndex.first(where: {
            $0.label.hasPrefix("History message ") && $0.frame.minY > header.frame.maxY + 20 &&
                $0.frame.maxY < viewportBeforeFocus.midY && $0.isHittable
        }) else {
            return XCTFail("Expected a history message above the keyboard area", file: file, line: line)
        }
        let message = scroll.staticTexts[visibleMessage.label]
        let messageBeforeFocus = message.frame
        let idleInputWidth = input.frame.width
        input.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), file: file, line: line)
        attach(app, "History beneath header and composer - keyboard open")
        assertUnderlap(scroll: scroll, header: header, composer: composer, file: file, line: line)
        XCTAssertEqual(scroll.frame.minX, viewportBeforeFocus.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(scroll.frame.minY, viewportBeforeFocus.minY, accuracy: 1, file: file, line: line)
        XCTAssertEqual(scroll.frame.width, viewportBeforeFocus.width, accuracy: 1, file: file, line: line)
        XCTAssertTrue(message.isHittable, file: file, line: line)
        XCTAssertEqual(message.frame.minX, messageBeforeFocus.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(message.frame.minY, messageBeforeFocus.minY, accuracy: 3,
                       "Focusing the input must keep the reading position", file: file, line: line)
        XCTAssertTrue(input.isHittable, file: file, line: line)
        XCTAssertGreaterThanOrEqual(input.frame.width - idleInputWidth, 20,
                                     "Focusing the input must expand it to the focused horizontal margins", file: file, line: line)
        XCTAssertLessThanOrEqual(composer.frame.maxY, keyboard.frame.minY + 1,
                                 "The composer must remain above the keyboard", file: file, line: line)
        // The accessibility keyboard frame can omit its predictive text bar.
        XCTAssertLessThanOrEqual(keyboard.frame.minY - composer.frame.maxY, 64,
                                 "Restoring the edge effect must not add a second keyboard inset", file: file, line: line)

        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        // Start to the side of the centered "Scroll to latest" button.
        let dragX = viewportBeforeFocus.maxX - 30
        let start = origin.withOffset(CGVector(dx: dragX, dy: composer.frame.minY - 60))
        let end = origin.withOffset(CGVector(dx: dragX, dy: window.frame.maxY - 16))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5), file: file, line: line)
        XCTAssertEqual(input.frame.width, idleInputWidth, accuracy: 1,
                       "Dismissing the keyboard restores the compact composer", file: file, line: line)
        XCTAssertTrue(input.isHittable, file: file, line: line)
    }

    @MainActor
    private func assertHistoryReachesScreenBottom(scroll: XCUIElement, app: XCUIApplication,
                                                 file: StaticString, line: UInt) {
        XCTAssertEqual(scroll.frame.maxY, app.windows.firstMatch.frame.maxY, accuracy: 1,
                       "History must extend behind the home indicator instead of clipping at the safe area", file: file, line: line)
    }

    @MainActor
    private func assertUnderlap(scroll: XCUIElement, header: XCUIElement, composer: XCUIElement,
                                file: StaticString, line: UInt) {
        let viewport = scroll.frame
        XCTAssertLessThan(viewport.minY, header.frame.maxY - 1,
                          "History must extend beneath the header for its scroll edge effect", file: file, line: line)
        XCTAssertGreaterThanOrEqual(viewport.maxY, composer.frame.maxY - 1,
                                    "History must extend beneath the composer instead of ending above it", file: file, line: line)
        XCTAssertLessThan(header.frame.maxY, composer.frame.minY,
                          "The bars must leave room for readable history", file: file, line: line)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
