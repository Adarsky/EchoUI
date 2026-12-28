import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct ImageCropTests {
    @Test func rotatedWallpapersFillThePreviewAtBothDragLimits() {
        let target = ImageCrop.Target.wallpaper
        let canvas = target.previewSize(in: CGSize(width: 320, height: 480))
        #expect(abs(canvas.width / canvas.height - 9.0 / 16.0) < 0.0001)
        for size in [CGSize(width: 90, height: 160), CGSize(width: 160, height: 90)] {
            var crop = ImageCrop(image: image(size), target: target)
            for _ in 0..<4 {
                crop.rotateLeft()
                for delta: CGFloat in [-100_000, 100_000] {
                    let moved = crop.adjusted(translation: CGSize(width: delta, height: delta), magnification: 1)
                    let rotated = !moved.quarterTurns.isMultiple(of: 2)
                    let width = rotated ? moved.drawSize.height : moved.drawSize.width
                    let height = rotated ? moved.drawSize.width : moved.drawSize.height
                    #expect(width - 2 * abs(moved.offset.width) >= target.outputSize.width - 0.001)
                    #expect(height - 2 * abs(moved.offset.height) >= target.outputSize.height - 0.001)
                }
            }
        }
    }

    @Test func savedImagesAreUprightAndHaveTheExpectedPixelDimensions() throws {
        let source = try #require(image(CGSize(width: 91, height: 43)).cgImage)
        let rotated = UIImage(cgImage: source, scale: 2, orientation: .rightMirrored)
        for target in [ImageCrop.Target.avatar, .wallpaper] {
            var crop = ImageCrop(image: rotated, target: target)
            #expect(crop.image.imageOrientation == .up)
            crop.rotateLeft()
            crop.mirror()
            let result = crop.renderedImage()
            #expect(result.imageOrientation == .up)
            #expect(result.scale == 1)
            #expect(result.size == (target == .avatar ? CGSize(width: 1024, height: 1024) : CGSize(width: 1440, height: 2560)))
        }
    }

    private func image(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
