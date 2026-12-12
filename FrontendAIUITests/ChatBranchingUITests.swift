import XCTest

final class ChatBranchingUITests: XCTestCase {
    @MainActor
    func testCreatingBranchShowsDividerAndOpensOriginalChat() {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing"]
        app.launch()
        let reply = app.staticTexts["The road splits here."]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["chat.branch-origin"].exists)
        reply.press(forDuration: 1)
        app.buttons["Branch to New Chat"].tap()

        let divider = app.buttons["chat.branch-origin"]
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        XCTAssertTrue(divider.isHittable)
        XCTAssertFalse(app.staticTexts["Only in the original chat."].exists)
        XCTAssertTrue(divider.label.hasPrefix("Branched on "))
        attachScreenshot(app, name: "New branch divider")
        divider.tap()
        XCTAssertTrue(app.staticTexts["Open the original chat?"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Only in the original chat."].exists)
        attachScreenshot(app, name: "Open original chat confirmation")
        app.buttons["Open Chat"].tap()
        XCTAssertTrue(app.staticTexts["Only in the original chat."].waitForExistence(timeout: 5))
        XCTAssertTrue(divider.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testReopenedBranchPlacesDividerBeforeContinuation() {
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-existing-branch"]
        app.launch()
        let divider = app.buttons["chat.branch-origin"]
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        let fork = app.staticTexts["The road splits here."]
        let continuation = app.staticTexts["Only in this branch."]
        XCTAssertTrue(fork.exists)
        XCTAssertTrue(continuation.exists)
        XCTAssertLessThan(fork.frame.maxY, divider.frame.minY)
        XCTAssertLessThan(divider.frame.maxY, continuation.frame.minY)
        let originalFrame = divider.frame
        attachScreenshot(app, name: "Reopened branch with continuation")
        divider.tap()
        let openChat = app.buttons["Open Chat"]
        XCTAssertTrue(openChat.waitForExistence(timeout: 5))
        let question = app.staticTexts["Open the original chat?"]
        let contentFrame = question.frame.union(openChat.frame)
        XCTAssertTrue(contentFrame.contains(CGPoint(x: originalFrame.midX, y: originalFrame.midY)))
        XCTAssertFalse(divider.exists, "The open menu should replace its source button. \(app.debugDescription)")
        XCTAssertFalse(app.buttons["Cancel"].exists)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        XCTAssertTrue(openChat.waitForNonExistence(timeout: 5))
        XCTAssertTrue(continuation.isHittable)
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        XCTAssertEqual(divider.frame.midY, originalFrame.midY, accuracy: 1)
        XCTAssertFalse(app.staticTexts["Only in the original chat."].exists)
        divider.tap()
        openChat.tap()
        XCTAssertTrue(app.staticTexts["Only in the original chat."].waitForExistence(timeout: 5))
        XCTAssertFalse(continuation.exists)
    }

    @MainActor
    func testStreamingAfterDeletingMessagesFromAnOldBranchKeepsTheChatAligned() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-old-branch"]
        app.launch()

        let scroll = app.scrollViews["chat.messages"]
        let fork = scroll.staticTexts["The road splits here."]
        XCTAssertTrue(fork.waitForExistence(timeout: 5))
        let divider = scroll.buttons["chat.branch-origin"]
        if !divider.isHittable { scroll.swipeUp() }
        XCTAssertTrue(divider.isHittable)
        let originalReplyX = fork.frame.minX
        deleteMessage(fork, in: app)
        deleteMessage(scroll.staticTexts["Should we turn back?"], in: app)

        let composer = app.descendants(matching: .any).matching(identifier: "chat.composer").firstMatch
        XCTAssertTrue(composer.exists)
        let composerFrame = composer.frame
        let viewportFrame = scroll.frame
        app.buttons["Regenerate response"].tap()
        XCTAssertTrue(app.buttons["chat.thinking"].waitForExistence(timeout: 5))
        XCTAssertEqual(scroll.frame.minX, viewportFrame.minX, accuracy: 1)
        XCTAssertEqual(scroll.frame.minY, viewportFrame.minY, accuracy: 1)
        XCTAssertEqual(composer.frame.minY, composerFrame.minY, accuracy: 1)

        var previousReplyTop: CGFloat?
        for text in ["The river is clear.", "The river is clear. Go."] {
            let reply = scroll.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", text)).firstMatch
            XCTAssertTrue(reply.waitForExistence(timeout: 5))
            XCTAssertTrue(reply.isHittable)
            if let previousReplyTop {
                XCTAssertEqual(reply.frame.minY, previousReplyTop, accuracy: 2)
            }
            previousReplyTop = reply.frame.minY
            XCTAssertEqual(reply.frame.minX, originalReplyX, accuracy: 1)
            XCTAssertEqual(scroll.frame.minX, viewportFrame.minX, accuracy: 1)
            XCTAssertEqual(scroll.frame.minY, viewportFrame.minY, accuracy: 1)
            XCTAssertEqual(composer.frame.minY, composerFrame.minY, accuracy: 1)
        }
        XCTAssertTrue(app.buttons["Stop generating"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func deleteMessage(_ message: XCUIElement, in app: XCUIApplication,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(message.isHittable, file: file, line: line)
        message.press(forDuration: 1)
        app.collectionViews.buttons["Delete"].tap()
        let confirm = app.buttons["chat.delete.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), file: file, line: line)
        confirm.tap()
        XCTAssertTrue(message.waitForNonExistence(timeout: 5), file: file, line: line)
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
