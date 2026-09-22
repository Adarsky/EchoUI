import CoreGraphics
import Foundation
import Testing
@testable import FrontendAI

struct ThinkingEffortBlurTests {
    @Test
    func blurPreservesOriginalColorWithoutMaterialTint() throws {
        let context = try makeContext()
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 240))
        let input = try #require(context.makeImage())
        let output = try #require(ThinkingEffortBlurRenderer.render(input, scale: 1))
        let original = try rgba(input)
        let pixels = try rgba(output)
        for row in [0, 60, 120, 180, 239] {
            let offset = (row * 128 + 64) * 4
            // Compare in the bitmap's color space, rather than the CGColor's source space.
            for channel in 0..<4 {
                #expect(abs(Int(pixels[offset + channel]) - Int(original[offset + channel])) <= 2)
            }
        }
    }

    @Test
    func detailStaysSharpAtEdgesAndDefocusesTowardCenter() throws {
        let context = try makeContext()
        context.setShouldAntialias(false)
        for column in 0..<32 {
            context.setFillColor(CGColor(gray: column.isMultiple(of: 2) ? 1 : 0, alpha: 1))
            context.fill(CGRect(x: column * 4, y: 0, width: 4, height: 240))
        }
        let input = try #require(context.makeImage())
        let output = try #require(ThinkingEffortBlurRenderer.render(input, scale: 1))
        let pixels = try rgba(output)
        let edge = contrast(pixels, row: 0)
        #expect(edge > 240)
        #expect(contrast(pixels, row: 239) > 240)
        #expect(contrast(pixels, row: 120) < edge * 0.15)
    }

    private func makeContext() throws -> CGContext {
        try #require(CGContext(
            data: nil, width: 128, height: 240, bitsPerComponent: 8,
            bytesPerRow: 128 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
    }

    private func rgba(_ image: CGImage) throws -> [UInt8] {
        let context = try makeContext()
        context.draw(image, in: CGRect(x: 0, y: 0, width: 128, height: 240))
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: bytes, count: 128 * 240 * 4))
    }

    private func contrast(_ pixels: [UInt8], row: Int) -> Double {
        let values = (24..<104).map { Double(pixels[(row * 128 + $0) * 4]) }
        return (values.max() ?? 0) - (values.min() ?? 0)
    }
}
