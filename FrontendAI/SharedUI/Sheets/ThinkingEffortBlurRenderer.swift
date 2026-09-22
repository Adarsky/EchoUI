import CoreImage
import CoreImage.CIFilterBuiltins

/// Changes blur radius, not the opacity of a tinted material: sharp at both
/// edges, increasingly defocused toward the control, with original colors intact.
enum ThinkingEffortBlurRenderer {
    nonisolated private static let context = CIContext(options: [.cacheIntermediates: false])

    nonisolated static func render(_ input: CGImage, scale: CGFloat) -> CGImage? {
        let image = CIImage(cgImage: input)
        let extent = image.extent
        let lowerRamp = CIFilter.smoothLinearGradient()
        lowerRamp.point0 = CGPoint(x: 0, y: 0)
        lowerRamp.point1 = CGPoint(x: 0, y: extent.height * 0.5)
        lowerRamp.color0 = .black
        lowerRamp.color1 = .white
        let upperRamp = CIFilter.smoothLinearGradient()
        upperRamp.point0 = CGPoint(x: 0, y: extent.height)
        upperRamp.point1 = CGPoint(x: 0, y: extent.height * 0.5)
        upperRamp.color0 = .black
        upperRamp.color1 = .white
        let mask = CIFilter.minimumCompositing()
        mask.inputImage = lowerRamp.outputImage
        mask.backgroundImage = upperRamp.outputImage
        let blur = CIFilter.maskedVariableBlur()
        blur.inputImage = image.clampedToExtent()
        blur.mask = mask.outputImage?.cropped(to: extent)
        blur.radius = Float(6 * scale)
        guard let result = blur.outputImage else { return nil }
        return context.createCGImage(result, from: extent, format: .RGBA8, colorSpace: input.colorSpace)
    }
}
