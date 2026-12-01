import UIKit

/// One hit target per spoiler, clipped to its actual text fragments across wrapped lines.
final class ChatSpoilerDustButton: UIControl {
    var activate: ((CGPoint) -> Void)?
    private(set) var lines: [CGRect] = []
    private(set) var isRevealing = false
    private var color = UIColor.label
    private var animated = true
    private var tiles: [CALayer] = []
    private let phaseOffset: CFTimeInterval

    init(id: Int) {
        phaseOffset = Double(id % 19) / 19
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = "Hidden spoiler"
        accessibilityHint = "Reveals the hidden text"
        accessibilityIdentifier = "chat.spoiler.\(id)"
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { nil }

    func configure(lines rects: [CGRect], color: UIColor, animated: Bool) {
        let frame = rects.reduce(CGRect.null) { $0.union($1) }
        self.frame = frame
        let local = rects.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        guard lines != local || !self.color.isEqual(color) else { setAnimated(animated); return }
        lines = local
        self.color = color
        self.animated = animated
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        tiles.removeAll(keepingCapacity: true)
        for (index, rect) in lines.enumerated() {
            let band = CALayer()
            band.frame = rect.insetBy(dx: 0, dy: rect.height * 0.1)
            band.backgroundColor = color.cgColor
            let tileWidth = band.bounds.height * 3
            guard tileWidth > 0 else { continue }
            let repeatMask = CAReplicatorLayer()
            repeatMask.frame = band.bounds
            repeatMask.instanceCount = Int(ceil(band.bounds.width / tileWidth))
            repeatMask.instanceDelay = 0.073
            repeatMask.instanceTransform = CATransform3DMakeTranslation(tileWidth, 0, 0)
            let tile = CALayer()
            tile.frame = CGRect(x: 0, y: 0, width: tileWidth, height: band.bounds.height)
            tile.contents = Self.grains[index % Self.grains.count]
            tiles.append(tile)
            repeatMask.addSublayer(tile)
            band.mask = repeatMask
            layer.addSublayer(band)
        }
        updateAnimation()
        CATransaction.commit()
    }

    func setAnimated(_ enabled: Bool) {
        guard animated != enabled else { return }
        animated = enabled
        updateAnimation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAnimation()
    }

    private func updateAnimation() {
        for (index, tile) in tiles.enumerated() {
            tile.removeAnimation(forKey: "grains")
            guard animated, window != nil else { continue }
            let motion = CAKeyframeAnimation(keyPath: "contents")
            motion.values = Self.grains
            motion.calculationMode = .discrete
            motion.duration = 0.9
            motion.beginTime = 1
            motion.timeOffset = phaseOffset + Double(index) * 0.13
            motion.repeatCount = .infinity
            tile.add(motion, forKey: "grains")
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        !isRevealing && lines.contains { $0.contains(point) }
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        guard let point = touch?.location(in: self), self.point(inside: point, with: event) else { return }
        activate?(point)
    }

    override func accessibilityActivate() -> Bool {
        guard !isRevealing, let line = lines.first else { return false }
        activate?(CGPoint(x: line.midX, y: line.midY))
        return true
    }

    override var accessibilityActivationPoint: CGPoint {
        get {
            guard let line = lines.max(by: { $0.width < $1.width }) else { return super.accessibilityActivationPoint }
            let screen = UIAccessibility.convertToScreenCoordinates(line, in: self)
            return CGPoint(x: screen.midX, y: screen.midY)
        }
        set { super.accessibilityActivationPoint = newValue }
    }

    func maximumRadius(from point: CGPoint) -> CGFloat {
        hypot(max(point.x, bounds.width - point.x), max(point.y, bounds.height - point.y)) + 2
    }

    func animateOpening(at point: CGPoint, radius: CGFloat) {
        isRevealing = true
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.fillRule = .evenOdd
        layer.mask = mask
        Self.animateCircle(mask, center: point, radius: radius, inverseIn: bounds)
    }

    static func animateCircle(_ mask: CAShapeLayer, center: CGPoint, radius: CGFloat, inverseIn bounds: CGRect? = nil) {
        func path(_ r: CGFloat) -> CGPath {
            let path = bounds.map { UIBezierPath(rect: $0) } ?? UIBezierPath()
            path.append(UIBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)))
            return path.cgPath
        }
        let opening = CABasicAnimation(keyPath: "path")
        opening.fromValue = path(0.01)
        opening.toValue = path(radius)
        opening.duration = 0.32
        opening.timingFunction = CAMediaTimingFunction(name: .easeOut)
        mask.path = path(radius)
        mask.add(opening, forKey: "open")
    }

    // All spoilers reuse a small alpha tile. Only Core Animation runs while the dust is moving.
    private static let grains: [CGImage] = {
        let size = CGSize(width: 60, height: 20)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let particles = (0..<200).map { _ in
            (x: CGFloat.random(in: 0..<size.width), y: CGFloat.random(in: 0..<size.height),
             radius: CGFloat.random(in: 0.18...0.59), phase: CGFloat.random(in: 0...2 * .pi))
        }
        return (0..<18).compactMap { frame in
            renderer.image { context in
                let angle = CGFloat(frame) * 2 * .pi / 18
                for grain in particles {
                    let phase = angle + grain.phase
                    let x = grain.x + 1.65 * cos(phase)
                    let y = grain.y + 1.15 * sin(phase * 2)
                    context.cgContext.setFillColor(gray: 1, alpha: 0.53 + 0.4 * sin(phase))
                    context.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: 2 * grain.radius, height: 2 * grain.radius))
                }
            }.cgImage
        }
    }()
}
