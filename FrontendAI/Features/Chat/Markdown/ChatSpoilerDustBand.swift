import UIKit

/// A wrapped line repeats a small field of grains. Core Animation moves the
/// transparent textures independently, interpolating their positions between display refreshes.
final class ChatSpoilerDustBand {
    let layer = CALayer()
    private let copies = CAReplicatorLayer()
    private let tile = CALayer()
    private let groups: [CALayer]
    private let phase: CFTimeInterval
    private var isAnimating = false

    init(phase: CFTimeInterval) {
        self.phase = phase
        groups = Self.textures.map { texture in
            let group = CALayer()
            group.contents = texture
            return group
        }
        layer.mask = copies
        copies.instanceDelay = 0.073
        copies.addSublayer(tile)
        for group in groups { tile.addSublayer(group) }
    }

    func layout(in line: CGRect, color: UIColor) {
        layer.frame = line.insetBy(dx: 0, dy: line.height * 0.1)
        layer.backgroundColor = color.cgColor
        copies.frame = layer.bounds
        let tileWidth = layer.bounds.height * 3
        guard tileWidth > 0 else { return }
        copies.instanceCount = Int(ceil(line.width / tileWidth))
        copies.instanceTransform = CATransform3DMakeTranslation(tileWidth, 0, 0)
        tile.frame = CGRect(x: 0, y: 0, width: tileWidth, height: layer.bounds.height)
        for group in groups { group.frame = tile.bounds }
    }

    func setAnimating(_ enabled: Bool) {
        guard enabled != isAnimating else { return }
        isAnimating = enabled
        for (index, group) in groups.enumerated() {
            guard enabled else {
                group.removeAllAnimations()
                continue
            }
            let orbit = CGMutablePath()
            let turn = CGFloat(index) * .pi / CGFloat(groups.count)
            orbit.addEllipse(in: CGRect(x: -1.65, y: -0.85, width: 3.3, height: 1.7),
                             transform: CGAffineTransform(rotationAngle: turn))
            let drift = CAKeyframeAnimation(keyPath: "position")
            drift.path = orbit
            drift.isAdditive = true
            drift.calculationMode = .paced
            drift.duration = 0.84 + Double(index) * 0.09
            drift.repeatCount = .infinity
            drift.beginTime = 1
            drift.timeOffset = phase + Double(index) * 0.23
            group.add(drift, forKey: "drift")

            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 0.4
            twinkle.toValue = 1
            twinkle.autoreverses = true
            twinkle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            twinkle.duration = 0.46 + Double(index) * 0.07
            twinkle.repeatCount = .infinity
            twinkle.beginTime = 1
            twinkle.timeOffset = drift.timeOffset
            group.add(twinkle, forKey: "twinkle")
        }
    }

    private static let textures: [CGImage] = {
        let size = CGSize(width: 60, height: 20)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return (0..<5).compactMap { _ in
            renderer.image { context in
                for _ in 0..<40 {
                    let diameter = CGFloat.random(in: 0.36...1.18)
                    let x = CGFloat.random(in: 0..<size.width)
                    let y = CGFloat.random(in: 0..<size.height)
                    context.cgContext.setFillColor(gray: 1, alpha: CGFloat.random(in: 0.48...0.98))
                    context.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: diameter, height: diameter))
                }
            }.cgImage
        }
    }()
}
