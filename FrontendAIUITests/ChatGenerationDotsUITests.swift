#if targetEnvironment(simulator)
import XCTest

@MainActor
final class ChatGenerationDotsUITests: XCTestCase {
    private enum Scenario { case wallpaper, streaming, stop }

    func testWallpaperDotsDisappearAfterTheLastChunk() async throws {
        try await checkGeneration(.wallpaper)
    }

    func testDotsKeepMovingWhenThinkingTurnsIntoText() async throws {
        try await checkGeneration(.streaming)
    }

    func testStoppingRemovesDotsFromTheSystemBackground() async throws {
        try await checkGeneration(.stop)
    }

    func testTransparentTextStaysClearWhileTheWaveMoves() async throws {
        try await checkReadingAreas(fullWidth: false)
    }

    func testFullWidthTextStaysClearOnWallpaperWithSnow() async throws {
        try await checkReadingAreas(fullWidth: true)
    }

    private func checkReadingAreas(fullWidth: Bool) async throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-pending-reply", "--generation-dots",
                               "--transparent-reply", "-chatSnowEnabled", fullWidth ? "YES" : "NO"]
        if fullWidth { app.launchArguments += ["--full-width-reply", "--generation-wallpaper"] }
        app.launch()
        let generate = app.buttons["Generate response"]
        XCTAssertTrue(generate.waitForExistence(timeout: 7))
        generate.tap()
        let chat = app.scrollViews["chat.messages"]
        let reply = chat.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "The river is clear.")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 6))
        let lines = [chat.staticTexts["Red lanterns line the bank."], chat.staticTexts["Follow the lanterns."],
                     chat.staticTexts["Is it safe to cross?"]]
        // Let the first chunk finish fading in. The next chunk can append
        // text, so only compare the unchanged beginning of the live reply.
        try await Task.sleep(for: .milliseconds(450))
        var prefix = reply.frame
        prefix.size.width = min(96, prefix.width)
        let frames = lines.map(\.frame) + [prefix]
        let first = try capture(app, "Reading")
        try await Task.sleep(for: .milliseconds(520))
        let second = try capture(app, "Reading later")
        XCTAssertTrue(app.buttons["Stop generating"].exists)
        let scale = CGFloat(first.width) / app.frame.width
        let strips = frames.map { $0.insetBy(dx: 1, dy: 1).applying(.init(scaleX: scale, y: scale)).integral }
        for area in strips {
            let a = try pixels(first, in: area)
            let b = try pixels(second, in: area)
            XCTAssertLessThan(difference(a, b), 0.001, "Moving background inside \(area)")
        }
        let outside = CGRect(x: 0, y: first.height / 6, width: first.width, height: first.height / 12)
        XCTAssertGreaterThan(try difference(pixels(first, in: outside), pixels(second, in: outside)), 0.001)
    }

    private func checkGeneration(_ scenario: Scenario) async throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--branching-chat-ui-testing", "--chat-pending-reply", "--generation-dots"]
        if scenario == .wallpaper { app.launchArguments.append("--generation-wallpaper") }
        app.launch()
        let generate = app.buttons["Generate response"]
        XCTAssertTrue(generate.waitForExistence(timeout: 6))
        let idle = try sample(app, "Before generation")
        generate.tap()
        let button = app.buttons["Stop generating"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        if scenario == .streaming {
            let reply = app.scrollViews["chat.messages"].descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "The river is clear.")).firstMatch
            XCTAssertTrue(reply.waitForExistence(timeout: 5))
            XCTAssertTrue(button.exists)
        }
        let first = try sample(app, "Generating")
        XCTAssertGreaterThan(difference(first, idle), 0.002)
        try await Task.sleep(for: .milliseconds(520))
        let second = try sample(app, "Next wave")
        XCTAssertGreaterThan(difference(first, second), 0.002)
        if scenario == .stop { button.tap() }
        XCTAssertTrue(button.waitForNonExistence(timeout: 10))
        try await Task.sleep(for: .milliseconds(1_050))
        let finished = try sample(app, "After dissolution")
        XCTAssertLessThan(difference(finished, idle), 0.001)
    }

    private func capture(_ app: XCUIApplication, _ name: String) throws -> CGImage {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return try XCTUnwrap(screenshot.image.cgImage)
    }

    // Sample a strip of wallpaper between the header and the first visible message.
    private func sample(_ app: XCUIApplication, _ name: String) throws -> [UInt8] {
        let image = try capture(app, name)
        let area = CGRect(x: 0, y: Double(image.height) * 0.17, width: Double(image.width),
                          height: Double(image.height) * 0.08).integral
        return try pixels(image, in: area)
    }

    private func pixels(_ image: CGImage, in area: CGRect) throws -> [UInt8] {
        let sample = try XCTUnwrap(image.cropping(to: area))
        let context = try XCTUnwrap(CGContext(data: nil, width: sample.width, height: sample.height,
            bitsPerComponent: 8, bytesPerRow: sample.width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(sample, in: CGRect(origin: .zero, size: area.size))
        let buffer = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: buffer, count: sample.width * sample.height))
    }

    private func difference(_ first: [UInt8], _ second: [UInt8]) -> Double {
        var changed = 0
        for (lhs, rhs) in zip(first, second) where abs(Int(lhs) - Int(rhs)) > 8 { changed += 1 }
        return Double(changed) / Double(first.count)
    }
}
#endif
