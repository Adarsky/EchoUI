import UIKit

/// Link hit testing stays native while Core Animation fades only the fresh glyph rectangles.
final class ChatMarkdownTextView: UITextView {
    var didCopy: @MainActor () -> Void = {}
    var concealedRanges: [NSRange] = []
    private var reveal = ChatTextRevealState()
    private var needsRevealLayout = false
    private var maskBounds = CGRect.zero
    private var maskGeneration = 0

    override func copy(_ sender: Any?) {
        let hadSelection = selectedRange.length > 0
        super.copy(sender)
        if hadSelection { didCopy() }
    }

    func updateReveal(_ state: ChatTextRevealState) {
        reveal = state
        needsRevealLayout = true
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard needsRevealLayout || maskBounds != bounds else { return }
        needsRevealLayout = false
        maskBounds = bounds
        rebuildRevealMask()
    }

    private func rebuildRevealMask() {
        maskGeneration += 1
        let generation = maskGeneration
        let now = ProcessInfo.processInfo.systemUptime
        let active = reveal.spans.filter { $0.start + ChatTextRevealState.duration > now }
        guard !active.isEmpty, bounds.width > 0, bounds.height > 0 else {
            layer.mask = nil
            return
        }

        let mask = CALayer()
        mask.frame = bounds
        let stablePath = UIBezierPath(rect: bounds)
        let stable = CAShapeLayer()
        stable.fillRule = .evenOdd
        stable.fillColor = UIColor.white.cgColor
        mask.addSublayer(stable)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.maskGeneration == generation else { return }
            // Remove the temporary compositing mask as soon as the tail settles.
            self.layer.mask = nil
        }
        for span in active {
            let range = NSRange(span.range)
            guard let from = position(from: beginningOfDocument, offset: range.location),
                  let to = position(from: from, offset: range.length),
                  let selection = textRange(from: from, to: to) else { continue }
            let path = UIBezierPath()
            for selectionRect in selectionRects(for: selection) where !selectionRect.rect.isEmpty {
                let rect = selectionRect.rect
                path.append(UIBezierPath(rect: rect))
                stablePath.append(UIBezierPath(rect: rect))
            }
            let part = CAShapeLayer()
            part.path = path.cgPath
            part.fillColor = UIColor.white.cgColor
            mask.addSublayer(part)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = ChatTextRevealState.opacity(at: now, start: span.start)
            fade.toValue = 1
            fade.duration = max(0, span.start + ChatTextRevealState.duration - max(now, span.start))
            fade.beginTime = CACurrentMediaTime() + max(0, span.start - now)
            fade.fillMode = .backwards
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            part.add(fade, forKey: "streaming-fade")
        }
        stable.path = stablePath.cgPath
        layer.mask = mask
        CATransaction.commit()
    }
}
