import UIKit

/// One hit target per spoiler, clipped to its actual text fragments across wrapped lines.
final class ChatSpoilerDustButton: UIControl {
    var activate: ((CGPoint) -> Void)?
    private(set) var lines: [CGRect] = []
    private(set) var isRevealing = false
    private var color = UIColor.label
    private var animated = true
    private var bands: [ChatSpoilerDustBand] = []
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
        while bands.count > lines.count {
            bands.removeLast().layer.removeFromSuperlayer()
        }
        for (index, rect) in lines.enumerated() {
            if index == bands.count {
                let band = ChatSpoilerDustBand(phase: phaseOffset + Double(index) * 0.13)
                bands.append(band)
                layer.addSublayer(band.layer)
            }
            bands[index].layout(in: rect, color: color)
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
        for band in bands { band.setAnimating(animated && window != nil) }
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
        opening.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        mask.path = path(radius)
        mask.add(opening, forKey: "open")
    }
}
