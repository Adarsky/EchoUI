import SwiftUI

/// A read-only inline paragraph can draw the TextKit layout directly. Attach
/// a selectable text view to that same container only when it is touched.
struct ChatSavedMathView: UIViewRepresentable, Equatable {
    let text: AttributedString
    @Environment(\.chatMarkdownTextColor) private var color

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.text == rhs.text }

    func makeUIView(context: Context) -> Paragraph { Paragraph() }

    func updateUIView(_ paragraph: Paragraph, context: Context) {
        paragraph.didCopy = context.environment.chatClipboard.didCopy
        let richText = ChatMarkdownLinkTextStyle.attributedText(text, environment: context.environment, textColor: color)
        paragraph.setText(richText)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Paragraph, context: Context) -> CGSize? {
        uiView.measure(proposal.width)
    }

    final class Paragraph: UIView {
        private let storage = NSTextStorage()
        private var measured: [CGFloat: CGSize] = [:]
        private let layout = NSLayoutManager()
        private let container = NSTextContainer()
        private(set) var selection: ChatMarkdownTextView?
        var didCopy: @MainActor () -> Void = {} {
            didSet { selection?.didCopy = didCopy }
        }

        init() {
            super.init(frame: .zero)
            isOpaque = false
            isAccessibilityElement = true
            accessibilityTraits = .staticText
            container.lineFragmentPadding = 0
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
        }

        required init?(coder: NSCoder) { nil }

        func setText(_ text: NSAttributedString) {
            measured.removeAll(keepingCapacity: true)
            storage.setAttributedString(text)
            accessibilityLabel = text.chatTextWithMathSource
            invalidateIntrinsicContentSize()
            setNeedsDisplay()
        }

        private func prepare(width: CGFloat) {
            if container.size.width != width {
                container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
            }
            layout.ensureLayout(for: container)
        }

        func measure(_ width: CGFloat?) -> CGSize {
            let limit = width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? .greatestFiniteMagnitude
            if let cached = measured[limit] { return cached }
            prepare(width: limit)
            let rect = layout.usedRect(for: container)
            // Speculative SwiftUI proposals must not disturb an active selection.
            if selection != nil { prepare(width: bounds.width) }
            let size = CGSize(width: min(limit, ceil(rect.maxX)), height: ceil(rect.maxY))
            if measured.count >= 6 { measured.removeAll(keepingCapacity: true) }
            measured[limit] = size
            return size
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            prepare(width: bounds.width)
            if let selection { selection.frame = bounds }
            else { setNeedsDisplay() }
        }

        override func draw(_ rect: CGRect) {
            guard selection == nil else { return }
            prepare(width: bounds.width)
            let glyphs = layout.glyphRange(forBoundingRect: rect, in: container)
            layout.drawBackground(forGlyphRange: glyphs, at: .zero)
            layout.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let target = super.hitTest(point, with: event)
            guard target === self, event?.type == .touches, selection == nil else { return target }
            activateSelection()
            return super.hitTest(point, with: event)
        }

        func activateSelection() {
            guard selection == nil else { return }
            prepare(width: bounds.width)
            let view = ChatMarkdownTextView(frame: bounds, textContainer: container)
            view.isEditable = false
            view.isSelectable = true
            view.isScrollEnabled = false
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
            view.dataDetectorTypes = []
            view.backgroundColor = .clear
            view.didCopy = didCopy
            selection = view
            addSubview(view)
            isAccessibilityElement = false
            setNeedsDisplay()
        }
    }
}
