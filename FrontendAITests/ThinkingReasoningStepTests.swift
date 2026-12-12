import SwiftUI
import Testing
@testable import FrontendAI

@MainActor
struct ThinkingReasoningStepTests {
    @Test(arguments: [false, true], [false, true])
    func connectorsOnlyOccupyTheSpaceBetweenMarkers(isFirst: Bool, isLast: Bool) throws {
        let block = try #require(ChatMarkdownParser.parse("A reasoning step that wraps across several lines.").first)
        let step = ThinkingReasoningStep(
            block: block, isFirst: isFirst, isLast: isLast, isStreaming: false, isNew: false
        )
        .frame(width: 160)
        .dynamicTypeSize(.large)
        .environment(\.displayScale, 2)

        let renderer = ImageRenderer(content: step)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        try #require(image.width > 7 && image.height > 32)
        let mask = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width, space: nil, bitmapInfo: .init(alpha: .alphaOnly)
        ))
        mask.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(mask.data?.assumingMemoryBound(to: UInt8.self))
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            pixels[y * mask.bytesPerRow + x]
        }

        // At 2x, the 7 pt marker is centered at (7, 20) pixels.
        #expect(alpha(7, 20) > 0)
        #expect(alpha(7, 20) == alpha(4, 20))
        #expect((alpha(7, 2) > 0) == !isFirst)
        #expect((alpha(7, 32) > 0) == !isLast)
        if isLast {
            #expect((32..<image.height).allSatisfy { alpha(7, $0) == 0 })
        }
    }
}
