import UIKit

/// TextKit lays out concealed and revealed text with the same fonts and line breaks.
final class ChatMarkdownParagraphView: UIView {
    let textView = ChatMarkdownTextView(frame: .zero, textContainer: nil)
    var onReveal: (Int) -> Void = { _ in }
    var onOpenLink: (URL) -> Void = { _ in }

    private let textHost = UIView()
    private lazy var glyphMask = CAShapeLayer()
    private var document = NSAttributedString(string: "")
    private var revealed: Set<Int> = []
    private var concealed: [(id: Int, range: NSRange)] = []
    private var dust: [Int: ChatSpoilerDustButton] = [:]
    private var dustColor = UIColor.label
    private var motionEnabled = true
    private var layoutDirty = true
    private var measuredSizes: [CGFloat: CGSize] = [:]

    func textSize(width: CGFloat?) -> CGSize {
        let key = width ?? .infinity
        if let size = measuredSizes[key] { return size }
        let constraint = key.isFinite && key > 0 ? key : max(1, ceil(textView.attributedText.size().width))
        let size = textView.sizeThatFits(CGSize(width: constraint, height: .greatestFiniteMagnitude))
        if measuredSizes.count >= 6 { measuredSizes.removeAll(keepingCapacity: true) }
        measuredSizes[key] = size
        return size
    }

    init() {
        super.init(frame: .zero)
        addSubview(textHost)
        textHost.addSubview(textView)
        textView.linkTextAttributes = [.foregroundColor: UIColor.tintColor, .underlineStyle: NSUnderlineStyle.single.rawValue]
    }

    required init?(coder: NSCoder) { nil }

    func setText(_ text: NSAttributedString, color: UIColor, revealed: Set<Int>) {
        document = text
        dustColor = color
        self.revealed = revealed
        applyConcealment()
    }

    func setRevealed(_ ids: Set<Int>) {
        guard revealed != ids else { return }
        let needsConcealment = !revealed.isSubset(of: ids)
        let revealsLocalText = concealed.contains { ids.contains($0.id) }
        revealed = ids
        if needsConcealment || revealsLocalText { applyConcealment() }
    }

    func setMotionEnabled(_ enabled: Bool) {
        guard motionEnabled != enabled else { return }
        motionEnabled = enabled
        for button in dust.values { button.setAnimated(enabled) }
    }

    private func applyConcealment() {
        measuredSizes.removeAll(keepingCapacity: true)
        concealed.removeAll(keepingCapacity: true)
        document.enumerateAttribute(.chatSpoilerID, in: NSRange(location: 0, length: document.length)) { value, range, _ in
            if let id = value as? Int, !revealed.contains(id) { concealed.append((id, range)) }
        }
        textView.concealedRanges = concealed.map(\.range)
        if concealed.isEmpty {
            textView.attributedText = document
        } else {
            let masked = NSMutableAttributedString(attributedString: document)
            for (_, range) in concealed {
                for key in [NSAttributedString.Key.link, .backgroundColor, .strikethroughStyle, .underlineStyle] {
                    masked.removeAttribute(key, range: range)
                }
                // An attachment has its own ink and can expose its original
                // source. Keep its metrics, but draw it only after reveal.
                document.enumerateAttribute(.attachment, in: range) { value, subrange, _ in
                    guard let original = value as? ChatMathAttachment else { return }
                    let placeholder = ChatMathAttachment()
                    placeholder.bounds = original.bounds
                    masked.addAttribute(.attachment, value: placeholder, range: subrange)
                    masked.removeAttribute(.chatMathSource, range: subrange)
                }
                masked.addAttribute(.foregroundColor, value: UIColor.clear, range: range)
            }
            textView.attributedText = masked
        }
        textView.accessibilityElementsHidden = !concealed.isEmpty
        textView.invalidateIntrinsicContentSize()
        layoutDirty = true
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard layoutDirty || textHost.frame != bounds else { return }
        layoutDirty = false
        textHost.frame = bounds
        textView.frame = textHost.bounds
        textView.layoutIfNeeded()
        if concealed.isEmpty && dust.isEmpty && textHost.layer.mask == nil {
            accessibilityElements = nil
            return
        }

        var lines: [Int: [CGRect]] = [:]
        for (id, range) in concealed { lines[id, default: []] += rects(for: range) }
        for (id, button) in dust where lines[id] == nil && !button.isRevealing {
            button.removeFromSuperview()
            dust.removeValue(forKey: id)
        }
        for (id, rects) in lines where !rects.isEmpty {
            let button = dust[id] ?? ChatSpoilerDustButton(id: id)
            if button.superview == nil {
                addSubview(button)
                dust[id] = button
                button.activate = { [weak self, weak button] point in
                    guard let self, let button else { return }
                    self.open(id, button: button, at: point)
                }
            }
            button.configure(lines: rects, color: dustColor, animated: motionEnabled)
        }
        // A foreground color alone cannot conceal multicolor emoji glyphs.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glyphMask.frame = bounds
        let visible = UIBezierPath(rect: bounds)
        for rects in lines.values {
            for rect in rects { visible.append(UIBezierPath(rect: rect)) }
        }
        glyphMask.fillRule = .evenOdd
        glyphMask.path = visible.cgPath
        textHost.layer.mask = concealed.isEmpty && glyphMask.mask == nil ? nil : glyphMask
        CATransaction.commit()
        updateAccessibility()
    }

    private func rects(for range: NSRange) -> [CGRect] {
        guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length),
              let textRange = textView.textRange(from: start, to: end) else { return [] }
        return textView.selectionRects(for: textRange).map { $0.rect.intersection(bounds) }.filter { !$0.isEmpty }
    }

    private func open(_ id: Int, button: ChatSpoilerDustButton, at point: CGPoint) {
        guard !button.isRevealing else { return }
        if motionEnabled {
            // The inverse masks share a clock and origin: text replaces grains at the advancing edge.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let mask = CALayer()
            mask.frame = bounds
            let base = CAShapeLayer()
            base.frame = mask.bounds
            let path = UIBezierPath(rect: bounds)
            for rect in button.lines { path.append(UIBezierPath(rect: button.convert(rect, to: self))) }
            base.path = path.cgPath
            base.fillRule = .evenOdd
            base.fillColor = UIColor.white.cgColor
            mask.addSublayer(base)
            let circle = CAShapeLayer()
            circle.frame = mask.bounds
            mask.addSublayer(circle)
            glyphMask.mask = mask
            textHost.layer.mask = glyphMask
            CATransaction.setCompletionBlock { [weak self, weak button] in
                guard let self, let button else { return }
                if self.glyphMask.mask === mask {
                    self.glyphMask.mask = nil
                    if self.concealed.isEmpty { self.textHost.layer.mask = nil }
                }
                if self.dust[id] === button {
                    self.dust.removeValue(forKey: id)
                    button.removeFromSuperview()
                }
            }
            let radius = button.maximumRadius(from: point)
            button.animateOpening(at: point, radius: radius)
            ChatSpoilerDustButton.animateCircle(circle, center: button.convert(point, to: self), radius: radius)
            // Make the glyphs available behind the aperture in this transaction;
            // waiting for SwiftUI's next update skips the first part of the reveal.
            setRevealed(revealed.union([id]))
            layoutIfNeeded()
            CATransaction.commit()
        }
        onReveal(id)
    }

    private func updateAccessibility() {
        guard !concealed.isEmpty else { accessibilityElements = nil; return }
        var elements: [Any] = []
        func appendVisible(_ range: NSRange) {
            guard range.length > 0 else { return }
            document.enumerateAttribute(.link, in: range) { value, subrange, _ in
                let label = document.attributedSubstring(from: subrange).chatTextWithMathSource
                guard !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                let element = LinkElement(accessibilityContainer: self)
                element.accessibilityLabel = label
                element.accessibilityTraits = .staticText
                if let url = value as? URL {
                    element.accessibilityTraits = .link
                    element.activate = { [weak self] in self?.onOpenLink(url) }
                }
                element.accessibilityFrameInContainerSpace = rects(for: subrange).reduce(.null) { $0.union($1) }
                elements.append(element)
            }
        }
        var cursor = 0
        var added: Set<Int> = []
        for (id, range) in concealed {
            appendVisible(NSRange(location: cursor, length: range.location - cursor))
            if let button = dust[id], added.insert(id).inserted { elements.append(button) }
            cursor = NSMaxRange(range)
        }
        appendVisible(NSRange(location: cursor, length: document.length - cursor))
        accessibilityElements = elements
    }

    private final class LinkElement: UIAccessibilityElement {
        var activate: (() -> Void)?
        override func accessibilityActivate() -> Bool {
            guard let activate else { return super.accessibilityActivate() }
            activate()
            return true
        }
    }
}
