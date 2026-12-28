import XCTest

final class MarkdownUITests: XCTestCase {
    @MainActor
    func testSavedInlineMathActivatesSelectionWithoutMovingTable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-header-avatar", "--chat-table-math-preview",
                               "-AppleInterfaceStyle", "Dark"]
        app.launchEnvironment["CHAT_TEST_WIDTH"] = "full"
        app.launch()
        let caption = renderedText(#"The discriminant $\Delta = b^2 - 4ac$ tells us about the nature of the roots:"#, in: app)
        XCTAssertTrue(caption.waitForExistence(timeout: 5))
        let labels = ["Condition", "Two distinct real roots", "One repeated real root", "Two complex conjugate roots"]
            .map { renderedText($0, in: app) }
        let frames = labels.map(\.frame)
        let chat = app.scrollViews["chat.messages"]
        let previousCount = chat.textViews.count
        attachScreenshot(app, name: "Quadratic formula and table")
        caption.tap()
        XCTAssertGreaterThan(chat.textViews.count, previousCount)
        for (label, frame) in zip(labels, frames) {
            XCTAssertTrue(label.isHittable)
            XCTAssertEqual(label.frame.minY, frame.minY, accuracy: 0.5)
            XCTAssertEqual(label.frame.minX, frame.minX, accuracy: 0.5)
        }
        attachScreenshot(app, name: "Selectable quadratic formula")
    }

    @MainActor
    func testMathFitsInChatAndKeepsAccessibleSource() {
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-math-preview"]
        app.launch()
        let series = app.images[#"\sum_{k=1}^{n} k = \frac{n(n+1)}{2}"#]
        XCTAssertTrue(series.waitForExistence(timeout: 5))
        XCTAssertTrue(series.isHittable)
        XCTAssertTrue(app.images[#"\int_0^1 x\,dx = \frac{1}{2}"#].exists)
        XCTAssertFalse(app.scrollViews["chat.math.display-scroll"].exists)
        attachScreenshot(app, name: "Inline and display equations")
    }

    @MainActor
    func testListItemsUseMessageWidthAndStartBesideTheirMarkers() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--markdown-ui-testing", "--markdown-lists-ui-testing"]
        app.launch()

        let paragraph = renderedText("Their path led through a valley where apple trees grew beside the river and green moss covered the stones.", in: app)
        let bullet = renderedText("The Sunken Orchard, where apple trees grew upside down and the echoes of laughter had turned to moss.", in: app)
        let numbered = renderedText("The Bridge of Unkept Oaths, a stone arch that crumbled behind them with every step.", in: app)
        let marker = renderedText("3.", in: app)
        for element in [paragraph, bullet, numbered, marker] {
            XCTAssertTrue(element.waitForExistence(timeout: 5))
        }

        for item in [bullet, numbered] {
            let availableWidth = paragraph.frame.maxX - item.frame.minX
            XCTAssertGreaterThan(item.frame.width, availableWidth * 0.85)
        }
        XCTAssertEqual(numbered.frame.minY, marker.frame.minY, accuracy: 3)
        attachScreenshot(app, name: "Multiline Markdown lists")
    }

    @MainActor
    func testOpenItalicIsFormattedBeforeClosingMarkerArrives() {
        let app = XCUIApplication()
        app.launchArguments = ["--markdown-ui-testing"]
        app.launch()
        app.buttons["markdown.open-italic"].tap()
        XCTAssertTrue(renderedText("Italic before closing", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(renderedText("*Italic before closing", in: app).exists)
        attachScreenshot(app, name: "Italic while delimiter is still open")
    }

    @MainActor
    func testSendAndStreamingFinishInProductionChat() {
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing"]
        app.launch()
        app.buttons["streaming.send"].tap()
        XCTAssertTrue(renderedText("Live Markdown", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(renderedText("All done.", in: app).waitForExistence(timeout: 15))
        // The final text arrives before streaming completes and the controls settle.
        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.links["the site"].exists)
        XCTAssertTrue(app.links["the site"].isHittable)
        app.links["the site"].tap()
        XCTAssertTrue(app.alerts["Open external link?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        attachScreenshot(app, name: "Completed animated Markdown reply")
    }

    @MainActor
    func testFormattedBlocksAppearBeforeStreamFinishes() {
        let app = XCUIApplication()
        app.launchArguments = ["--markdown-ui-testing"]
        app.launch()
        XCTAssertTrue(renderedText("Live Markdown", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(renderedText("Formatted while streaming", in: app).exists)
        XCTAssertFalse(renderedText("# Live Markdown", in: app).exists)
        app.buttons["markdown.append"].tap()
        XCTAssertTrue(renderedText("Blocks", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(renderedText("Completed task", in: app).exists)
        attachScreenshot(app, name: "Streaming Markdown blocks")
        app.swipeUp()
        XCTAssertTrue(app.buttons["markdown.copy-code"].waitForExistence(timeout: 5))
        XCTAssertTrue(renderedText("Ready", in: app).exists)
        attachScreenshot(app, name: "Markdown table and code")
    }

    @MainActor
    private func renderedText(_ text: String, in app: XCUIApplication) -> XCUIElement {
        // Static text and selectable native text expose their content through different attributes.
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR value == %@", text, text)).firstMatch
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
