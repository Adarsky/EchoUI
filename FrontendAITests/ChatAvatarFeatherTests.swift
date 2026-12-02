import SwiftUI
import Testing
@testable import FrontendAI

@MainActor
struct ChatAvatarFeatherTests {
    @Test(arguments: [CGFloat(26), 34, 42, 52])
    func featherChangesOnlyPixelsOutsideThePhoto(diameter: CGFloat) throws {
        let canvas = ChatAvatarGlass.canvasDiameter(for: diameter)
        let photo = HStack(spacing: 0) {
            Color.white
            Color.orange
        }
        .frame(width: diameter, height: diameter)
        .clipShape(.circle)
        .frame(width: canvas, height: canvas)

        let original = try grayscalePixels(photo)
        let feathered = try grayscalePixels(photo.background {
            ChatAvatarFeather(shape: .init(progress: 0.5), photoDiameter: diameter) { photo }
        })
        #expect(original.count == feathered.count)
        // Against black, every nonzero sample belongs to the photo, including its antialiased edge.
        let pairs = zip(original, feathered)
        #expect(original.contains { $0 > 0 })
        #expect(pairs.allSatisfy { before, after in before == 0 || before == after })
        #expect(pairs.contains { before, after in before == 0 && after > 0 })
    }

    @Test(arguments: [0.0, 0.25, 0.5, 0.75])
    func glassContourScalesWithTheAvatar(phase: Double) {
        let shape = ChatAvatarGlassShape(progress: phase)
        let reference = shape.path(in: CGRect(x: 0, y: 0, width: 44, height: 44))
        for diameter: CGFloat in [26, 42, 52] {
            let side = ChatAvatarGlass.canvasDiameter(for: diameter)
            let actual = shape.path(in: CGRect(x: 0, y: 0, width: side, height: side)).boundingRect
            let scale = diameter / 34
            let expected = reference.boundingRect.applying(CGAffineTransform(scaleX: scale, y: scale))
            for (lhs, rhs) in [(actual.minX, expected.minX), (actual.maxX, expected.maxX),
                               (actual.minY, expected.minY), (actual.maxY, expected.maxY)] {
                #expect(abs(lhs - rhs) < 0.001)
            }
        }
    }

    private func grayscalePixels(_ view: some View) throws -> [UInt8] {
        let renderer = ImageRenderer(content: view.background(.black).environment(\.displayScale, 3))
        renderer.scale = 3
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: bytes, count: image.width * image.height))
    }
}
