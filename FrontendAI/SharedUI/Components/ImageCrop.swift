import UIKit

/// Keep all geometry in output pixels. The preview and exported image share one transform.
struct ImageCrop {
    enum Target {
        case avatar, wallpaper

        var outputSize: CGSize {
            switch self {
            case .avatar: CGSize(width: 1024, height: 1024)
            case .wallpaper: CGSize(width: 1440, height: 2560)
            }
        }

        func previewSize(in available: CGSize) -> CGSize {
            switch self {
            case .avatar:
                let side = max(220, min(available.width - 40, available.height * 0.6))
                return CGSize(width: side, height: side)
            case .wallpaper:
                let aspect = outputSize.width / outputSize.height
                let width = min(max(220, available.width - 40), 360)
                let height = min(width / aspect, max(300, available.height * 0.56))
                return CGSize(width: height * aspect, height: height)
            }
        }
    }

    let target: Target
    let image: UIImage
    private(set) var quarterTurns = 0
    private(set) var isMirrored = false
    private(set) var offset: CGSize = .zero
    private var zoom: CGFloat = 1

    init(image: UIImage, target: Target) {
        self.image = image.normalizedForEditing()
        self.target = target
    }

    private func oriented(_ size: CGSize) -> CGSize {
        quarterTurns.isMultiple(of: 2) ? size : CGSize(width: size.height, height: size.width)
    }

    /// Scale to fill the rotated output before applying the user's zoom.
    var drawSize: CGSize {
        let frame = oriented(target.outputSize)
        let size = image.size
        guard size.width > 0, size.height > 0 else { return frame }
        let scale = max(frame.width / size.width, frame.height / size.height) * zoom
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    private mutating func setOffset(x: CGFloat, y: CGFloat) {
        let extent = oriented(drawSize)
        let maxX = max(0, (extent.width - target.outputSize.width) / 2)
        let maxY = max(0, (extent.height - target.outputSize.height) / 2)
        offset = CGSize(width: min(max(x, -maxX), maxX), height: min(max(y, -maxY), maxY))
    }

    func adjusted(translation: CGSize, magnification: CGFloat) -> Self {
        var result = self
        result.zoom = min(max(zoom * magnification, 1), 6)
        result.setOffset(x: offset.width + translation.width, y: offset.height + translation.height)
        return result
    }

    mutating func rotateLeft() {
        let previousWidth = drawSize.width
        quarterTurns = (quarterTurns + 3) % 4
        let ratio = drawSize.width / previousWidth
        setOffset(x: offset.height * ratio, y: -offset.width * ratio)
    }

    mutating func mirror() {
        // Reflect in screen space, including after a quarter turn.
        quarterTurns = (4 - quarterTurns) % 4
        isMirrored.toggle()
        offset.width.negate()
    }

    func renderedImage() -> UIImage {
        let output = target.outputSize
        let size = drawSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: output, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: output.width / 2 + offset.width, y: output.height / 2 + offset.height)
            cg.rotate(by: CGFloat(quarterTurns) * (.pi / 2))
            cg.scaleBy(x: isMirrored ? -1 : 1, y: 1)
            image.draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }
}

extension UIImage {
    func normalizedForEditing() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
