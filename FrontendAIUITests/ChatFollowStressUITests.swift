import XCTest

final class ChatFollowStressUITests: XCTestCase {
    // Override the test host only, leaving saved chat preferences untouched.
    private var width: String { ProcessInfo.processInfo.environment["CHAT_TEST_WIDTH"] ?? "82" }

    @MainActor
    private func makeApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CHAT_TEST_WIDTH"] = width
        return app
    }

    @MainActor
    private func textLimit(in chat: XCUIElement) throws -> Double {
        // The row has two 8 pt side insets. Only bubbles add 12 pt per side.
        let rowWidth = Double(chat.frame.width) - 16
        return width == "full" ? rowWidth : rowWidth * (try XCTUnwrap(Double(width))) / 100 - 24
    }

    @MainActor
    func testSlowFiveTokensPerSecond() async throws {
        try await check("slow", tokens: 20, stepLimit: 18)
    }

    @MainActor
    func testMediumSixtyTokensPerSecond() async throws {
        try await check("medium", tokens: 240, stepLimit: 30)
    }

    @MainActor
    func testFastThreeThousandTokensPerSecond() async throws {
        try await check("fast", tokens: 12_000, stepLimit: 240)
    }

    @MainActor
    func testVariableThreeToThreeThousandTokensPerSecond() async throws {
        try await check("variable", tokens: 3_075, stepLimit: 240)
    }

    @MainActor
    func testDraggingDuringActiveFollowPreservesThePresentedPosition() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        // XCTest can defer contact until an animation has settled. Verify the
        // position on every attempt, including a touch between two batches.
        for interval in [400, 125, 33] {
            let stats = try await interruptStream(batchMilliseconds: interval)
            if stats.handoffLag > 35 { return }
        }
        XCTFail("No drag interrupted an active follow animation")
    }

    @MainActor
    private func interruptStream(batchMilliseconds: Int) async throws -> Metrics {
        let app = makeApp()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-long-history", "--autoplay-streaming"]
        app.launchEnvironment["CHAT_FOLLOW_STRESS"] = "interrupt"
        app.launchEnvironment["CHAT_GESTURE_BATCH_MS"] = String(batchMilliseconds)
        app.launch()
        let scroll = app.scrollViews["chat.messages"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        try await Task.sleep(for: .seconds(1))
        scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.40)).tap()
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(app.buttons["chat.scroll-to-bottom"].exists)
        let stats = try interruptAndMeasure(app, scroll: scroll, profile: "interrupt")
        XCTAssertGreaterThan(stats.tokens, 100)
        XCTAssertGreaterThan(stats.movingFrames, 8)
        XCTAssertGreaterThan(stats.afterTap, 300, "Following must resume after an ordinary tap")
        XCTAssertGreaterThanOrEqual(stats.handoffFrames, 3)
        XCTAssertGreaterThanOrEqual(stats.contactChecks, 3)
        // The last display sample can precede touch-down by more than a frame.
        // Keep that full interval in the report and check the actual handoff.
        XCTAssertLessThanOrEqual(stats.contactJump, 20, "Dragging jumped ahead to the pending scroll destination")
        attach(XCTAttachment(screenshot: app.screenshot()), "Reading after interruption")
        return stats
    }

    @MainActor
    func testOversizedMathScrollsWithoutMovingChat() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = makeApp()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-wide-math-preview", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        let chat = app.scrollViews["chat.messages"]
        XCTAssertTrue(chat.waitForExistence(timeout: 5))
        let limit = try textLimit(in: chat)
        let labels = ["Add the components of the vector.", "Here is the full expression.", "All 24 terms are included."]
        let anchors = labels.map { chat.staticTexts[$0] }
        for label in anchors { XCTAssertTrue(label.isHittable) }
        let frames = anchors.map(\.frame)
        attach(XCTAttachment(screenshot: app.screenshot()), "Wide formulas · start")
        for id in ["chat.math.inline", "chat.math.display"] {
            let formula = chat.descendants(matching: .any).matching(identifier: id + "-scroll").firstMatch
            let image = chat.descendants(matching: .any).matching(identifier: id + "-image").firstMatch
            XCTAssertTrue(formula.waitForExistence(timeout: 3), "Missing \(id) scroll view")
            XCTAssertTrue(image.waitForExistence(timeout: 3), "Missing \(id) image")
            XCTAssertTrue(formula.isHittable)
            XCTAssertEqual(Double(formula.frame.width), limit, accuracy: 1, "Scroll area for \(width)")
            XCTAssertGreaterThanOrEqual(formula.frame.minX, chat.frame.minX)
            XCTAssertLessThanOrEqual(formula.frame.maxX, chat.frame.maxX)
            let initial = image.frame
            XCTAssertGreaterThan(initial.maxX, formula.frame.maxX + 10, "The formula must overflow before scrolling")
            for _ in 0..<3 {
                formula.swipeLeft(velocity: .fast)
                if image.frame.maxX <= formula.frame.maxX + 2 { break }
            }
            XCTAssertLessThan(image.frame.minX, initial.minX - 10)
            XCTAssertEqual(image.frame.maxX, formula.frame.maxX, accuracy: 2, "Could not reach the final term of \(id)")
            for (label, frame) in zip(anchors, frames) {
                XCTAssertEqual(label.frame.minX, frame.minX, accuracy: 1)
                XCTAssertEqual(label.frame.minY, frame.minY, accuracy: 1)
            }
        }
        attach(XCTAttachment(screenshot: app.screenshot()), "Wide formulas · last terms")
    }

    private struct Metrics: Decodable {
        let textWidth: Double
        let tokens, batches, frames, movingFrames, lineChecks, readingChecks, visibleMath, handoffFrames: Int
        let handoffLag, afterTap: Double
        let contactChecks, viewportAnimations: Int
        let peakLag: Double
        let contactJump: Double
        let travel, reverse, stepAt60Hz, relativeShift, horizontalShift, bottomGap, readingDrift, readingGrowth: Double
    }

    @MainActor
    private func check(_ profile: String, tokens: Int, stepLimit: Double) async throws {
        XCUIDevice.shared.orientation = .portrait
        let app = makeApp()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-long-history", "-AppleInterfaceStyle", "Dark"]
        app.launchEnvironment["CHAT_FOLLOW_STRESS"] = profile
        app.launch()
        let scroll = app.scrollViews["chat.messages"]
        let status = app.buttons["streaming.send"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        // Avoid accessibility snapshots of a large document during the timed stream.
        let firstQuery = ContinuousClock.now + .seconds(5)
        app.buttons["Send message"].tap()
        try await Task.sleep(until: firstQuery, clock: .continuous)
        guard status.wait(for: \.label, toEqual: "Drag", timeout: 14) else {
            return XCTFail("Did not reach the end of the measured stream. \(status.label)")
        }
        attach(XCTAttachment(screenshot: app.screenshot()), "\(profile) · streaming math")
        XCTAssertFalse(app.buttons["chat.scroll-to-bottom"].exists)

        let stats = try interruptAndMeasure(app, scroll: scroll, profile: profile)
        // A short answer can be narrower than the limit. The wide formula
        // fixture checks the exact width with content guaranteed to overflow.
        let expected = try textLimit(in: scroll)
        XCTAssertGreaterThan(stats.textWidth, 0)
        XCTAssertLessThanOrEqual(stats.textWidth, expected + 1, "Text exceeded the available width for \(width)")
        XCTAssertEqual(stats.tokens, tokens)
        XCTAssertGreaterThanOrEqual(stats.batches, 15)
        XCTAssertGreaterThan(stats.frames, 40)
        XCTAssertGreaterThan(stats.lineChecks, 150)
        XCTAssertGreaterThan(stats.movingFrames, 8)
        XCTAssertGreaterThan(stats.travel, 50)
        XCTAssertGreaterThanOrEqual(stats.visibleMath, 1)
        XCTAssertLessThanOrEqual(stats.bottomGap, 3)
        XCTAssertLessThanOrEqual(stats.reverse, 1.5, "Text moved back down while following")
        XCTAssertLessThanOrEqual(stats.stepAt60Hz, stepLimit, "A single frame moved too far at this rate")
        XCTAssertLessThanOrEqual(stats.relativeShift, 1.5, "Visible lines moved relative to one another")
        XCTAssertLessThanOrEqual(stats.horizontalShift, 1, "Text shifted sideways")
    }

    @MainActor
    private func interruptAndMeasure(_ app: XCUIApplication, scroll: XCUIElement, profile: String) throws -> Metrics {
        // A real finger drag must interrupt following even as new paragraphs keep arriving.
        let status = app.buttons["streaming.send"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.30))
        let end = start.withOffset(CGVector(dx: 0, dy: 210))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["chat.scroll-to-bottom"].waitForExistence(timeout: 3))
        XCTAssertTrue(status.wait(for: \.isEnabled, toEqual: true, timeout: 6))
        XCTAssertTrue(app.buttons["chat.scroll-to-bottom"].exists)
        let result = status.label
        attach(XCTAttachment(string: result), "\(width) · \(profile) · motion metrics")
        print("Chat follow \(width) \(profile) \(result)")
        let stats = try JSONDecoder().decode(Metrics.self, from: Data(result.utf8))
        XCTAssertEqual(stats.viewportAnimations, 0, "Following displaced the scroll edge effects")
        XCTAssertGreaterThan(stats.peakLag, 1, "The message layer must actually animate")
        XCTAssertGreaterThan(stats.readingChecks, 50)
        XCTAssertGreaterThan(stats.readingGrowth, 100)
        XCTAssertLessThanOrEqual(stats.readingDrift, 2, "New output pulled the reader away from the selected position")
        return stats
    }

    private func attach(_ attachment: XCTAttachment, _ name: String) {
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
