import SwiftUI
import Testing
@testable import FrontendAI

@MainActor
struct ChatAvatarFeatherTests {
    @Test
    func featherChangesOnlyPixelsOutsideThePhoto() throws {
        let photo = HStack(spacing: 0) {
            Color.white
            Color.orange
        }
        .frame(width: ChatAvatarGlass.photoDiameter, height: ChatAvatarGlass.photoDiameter)
        .clipShape(.circle)
        .frame(width: 44, height: 44)

        let original = try grayscalePixels(photo)
        let feathered = try grayscalePixels(photo.background {
            ChatAvatarFeather(shape: .init(progress: 0.5)) { photo }
        })
        #expect(original.count == feathered.count)
        // Against black, every nonzero sample belongs to the photo, including its antialiased edge.
        let pairs = zip(original, feathered)
        #expect(original.contains { $0 > 0 })
        #expect(pairs.allSatisfy { before, after in before == 0 || before == after })
        #expect(pairs.contains { before, after in before == 0 && after > 0 })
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
