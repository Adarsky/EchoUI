import UIKit

enum ChatGenerationPalette {
    /// Build a small map of local hues once, from the image the chat already displays.
    /// Draw in source orientation and restore the image orientation on the result.
    @concurrent
    static func make(from wallpaper: UIImage, tint: Double) async -> UIImage? {
        guard let source = wallpaper.cgImage, !Task.isCancelled else { return nil }
        let scale = 32 / Double(max(source.width, source.height))
        let width = max(1, Int((Double(source.width) * scale).rounded()))
        let height = max(1, Int((Double(source.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: width * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                         CGBitmapInfo.byteOrder32Big.rawValue),
              let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        bitmap.interpolationQuality = .high
        bitmap.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard !Task.isCancelled else { return nil }
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let rgb = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let ink = color(for: rgb, tint: tint)
            for channel in 0..<3 {
                pixels[i + channel] = UInt8((ink[channel] * 255).rounded())
            }
            pixels[i + 3] = 255
        }
        guard let map = bitmap.makeImage() else { return nil }
        return UIImage(cgImage: map, scale: 1, orientation: wallpaper.imageOrientation)
    }

    /// Lift colors over shadows, darken them over highlights and preserve the
    /// wallpaper's hue. A gray wallpaper produces neutral dots.
    static func color(for rgb: SIMD3<Double>, tint: Double) -> SIMD3<Double> {
        let weights = SIMD3(0.213, 0.715, 0.072)
        let luma = (rgb * weights).sum() * (1 - tint)
        let range = max(0.001, rgb.max() - rgb.min())
        let light = 0.98 - (rgb.max() - rgb) * min(3.0, 0.58 / range)
        let dark = 0.06 + (rgb - rgb.min()) * min(2.0, 0.38 / range)
        // Pick the more legible shade. Mixing the two can erase the pattern
        // completely on a flat midtone. The canvas interpolates between samples.
        return (light * weights).sum() - luma >= luma - (dark * weights).sum() ? light : dark
    }
}
