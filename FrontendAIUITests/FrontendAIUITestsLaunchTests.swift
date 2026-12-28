import XCTest

final class FrontendAIUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunch() {
        // The last launch configuration can leave subsequent chat tests in landscape.
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.navigationBars["Echo UI"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Main Menu"].isHittable)
        attach(app.screenshot(), named: "Home after launch")
    }

    @MainActor
    func testLoadingScreen() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--loading-screen-ui-testing"]
        app.launch()

        let logo = app.images["launch.logo"]
        XCTAssertTrue(logo.waitForExistence(timeout: 5))
        XCTAssertEqual(logo.label, "Echo UI")
        XCTAssertEqual(logo.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertEqual(logo.frame.midY, app.frame.midY, accuracy: 1)
        let screen = XCUIScreen.main.screenshot()
        attach(screen, named: "Loading screen")
        try assertLogoColors(in: screen, frame: logo.frame, window: app.frame)
    }

    @MainActor
    private func assertLogoColors(in screenshot: XCUIScreenshot, frame: CGRect, window: CGRect) throws {
        let image = try XCTUnwrap(screenshot.image.cgImage)
        // The raw screenshot can stay portrait in landscape. A centered square is invariant to rotation.
        let scale = CGFloat(min(image.width, image.height)) / min(window.width, window.height)
        let side = frame.width * scale * 4 / 3
        let region = CGRect(x: (CGFloat(image.width) - side) / 2, y: (CGFloat(image.height) - side) / 2,
                            width: side, height: side)
        let crop = try XCTUnwrap(image.cropping(to: region))
        let context = try XCTUnwrap(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
                                               bytesPerRow: 32, space: CGColorSpaceCreateDeviceGray(),
                                               bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        let pixels = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
        let background = Int(pixels[0])
        let dark = background < 20
        XCTAssertTrue(dark || background > 235, "Background gray level: \(background)")
        let levels = UnsafeBufferPointer(start: pixels, count: 32 * 32)
        XCTAssertTrue(levels.contains { dark ? $0 > 200 : $0 < 55 }, "Missing contrasting mark in \(region)")
        // The icon spans pixels 4 through 27 of the expanded crop.
        for y in [5, 26] {
            for x in [5, 26] {
                XCTAssertLessThanOrEqual(abs(Int(pixels[y * 32 + x]) - background), 4)
            }
        }
    }

    @MainActor
    private func attach(_ screen: XCUIScreenshot, named name: String) {
        let attachment = XCTAttachment(screenshot: screen)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
