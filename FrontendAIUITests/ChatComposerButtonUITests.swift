import XCTest

final class ChatComposerButtonUITests: XCTestCase {
    @MainActor
    func testSendAndStopKeepTheOriginalCompactShape() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--streaming-chat-ui-testing", "--chat-controls-ui-testing", "-AppleInterfaceStyle", "Dark"]
        app.launch()

        let send = app.buttons["Send message"]
        let stop = app.buttons["Stop generating"]
        let initial = try checkButton(send, in: app, name: "Compact send button")
        // The six-point inset is part of the tap target on both sides.
        send.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        app.buttons["streaming.reply"].tap()
        let generating = try checkButton(stop, in: app, name: "Compact stop button")
        XCTAssertEqual(generating.midX, initial.midX, accuracy: 1)
        XCTAssertEqual(generating.midY, initial.midY, accuracy: 1)
        stop.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(send.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    private func checkButton(_ button: XCUIElement, in app: XCUIApplication, name: String) throws -> CGRect {
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let frame = button.frame
        let screen = app.screenshot()
        let attachment = XCTAttachment(screenshot: screen)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(frame.width, 52, accuracy: 0.5)
        XCTAssertEqual(frame.height, 44, accuracy: 0.5)

        // The old compact style has two 16 pt end caps, 8 pt apart.
        // Check the fill on either side of the edge, excluding the symbol.
        let image = try XCTUnwrap(screen.image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let crop = try XCTUnwrap(image.cropping(to: frame.applying(CGAffineTransform(scaleX: scale, y: scale))))
        let context = try XCTUnwrap(CGContext(data: nil, width: 52, height: 44, bitsPerComponent: 8,
                                             bytesPerRow: 52, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: 52, height: 44))
        let pixels = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
        func brightFraction(in radii: ClosedRange<Double>) -> Double {
            var bright = 0, count = 0
            for y in 0..<44 {
                for x in 0..<52 {
                    let dx = max(0, abs(Double(x) - 25.5) - 4)
                    guard radii.contains(hypot(dx, Double(y) - 21.5)) else { continue }
                    if pixels[y * context.bytesPerRow + x] > 145 { bright += 1 }
                    count += 1
                }
            }
            return Double(bright) / Double(count)
        }
        XCTAssertGreaterThan(brightFraction(in: 13...14), 0.9, "\(name) should fill the 40 × 32 pt shape")
        XCTAssertLessThan(brightFraction(in: 18...20), 0.08, "\(name) should keep its outer inset")
        return frame
    }
}
