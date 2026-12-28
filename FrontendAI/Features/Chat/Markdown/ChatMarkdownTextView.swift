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
        guard !concealedRanges.contains(where: { NSIntersectionRange(selectedRange, $0).length > 0 }) else { return }
        let hadSelection = selectedRange.length > 0
        if hadSelection, let source = selectionWithMathSource() {
            UIPasteboard.general.string = source
        } else {
            super.copy(sender)
        }
        if hadSelection { didCopy() }
    }

    func selectionWithMathSource() -> String? {
        guard !concealedRanges.contains(where: { NSIntersectionRange(selectedRange, $0).length > 0 }),
              let text = attributedText, NSMaxRange(selectedRange) <= text.length else { return nil }
        let selection = text.attributedSubstring(from: selectedRange)
        guard selection.string.contains("\u{fffc}") else { return nil }
        return selection.chatTextWithMathSource
    }

    func updateReveal(_ state: ChatTextRevealState) {
        guard reveal.spans != state.spans || reveal.text != state.text else { return }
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

extension NSAttributedString {
    var chatTextWithMathSource: String {
        guard string.contains("\u{fffc}") else { return string }
        let result = NSMutableString(string: string)
        enumerateAttribute(.chatMathSource, in: NSRange(location: 0, length: length), options: .reverse) { value, range, _ in
            if let source = value as? String {
                result.replaceCharacters(in: range, with: String(repeating: "$\(source)$", count: range.length))
            }
        }
        return result as String
    }
}
