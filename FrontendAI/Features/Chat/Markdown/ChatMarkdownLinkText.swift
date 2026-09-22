import SwiftUI

/// TextKit keeps streaming text selectable and provides native per-link menus.
/// Unchanged text keeps its layout; opacity animations run in Core Animation.
struct ChatMarkdownLinkText: UIViewRepresentable {
    let text: AttributedString
    let reveal: ChatTextRevealState
    @Environment(\.openURL) private var openURL
    @Environment(\.chatMarkdownTextColor) private var textColor

    func makeUIView(context: Context) -> ChatMarkdownTextView {
        let view = ChatMarkdownTextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = false // Resolved from SwiftUI's Dynamic Type environment.
        view.dataDetectorTypes = []
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: ChatMarkdownTextView, context: Context) {
        context.coordinator.openURL = openURL
        view.updateReveal(reveal)
        let font = context.environment.font ?? .body
        let resolvedFont = font.resolve(in: context.environment.fontResolutionContext)
        let resolvedColor = textColor.resolve(in: context.environment)
        guard context.coordinator.lastText != text || context.coordinator.lastFont != resolvedFont
                || context.coordinator.lastColor != resolvedColor
                || context.coordinator.lastColorScheme != context.environment.colorScheme
                || context.coordinator.lastContrast != context.environment.colorSchemeContrast else { return }
        context.coordinator.lastText = text
        context.coordinator.lastFont = resolvedFont
        context.coordinator.lastColor = resolvedColor
        context.coordinator.lastColorScheme = context.environment.colorScheme
        context.coordinator.lastContrast = context.environment.colorSchemeContrast
        view.attributedText = ChatMarkdownLinkTextStyle.attributedText(
            text, environment: context.environment, textColor: textColor
        )
        view.linkTextAttributes = [.foregroundColor: UIColor.tintColor, .underlineStyle: NSUnderlineStyle.single.rawValue]
        view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChatMarkdownTextView, context: Context) -> CGSize? {
        // Horizontal code scrollers ask for an unconstrained width.
        let proposedWidth = proposal.width ?? .infinity
        let width = proposedWidth.isFinite && proposedWidth > 0
            ? proposedWidth : max(1, ceil(uiView.attributedText.size().width))
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    func makeCoordinator() -> ChatMarkdownLinkCoordinator {
        ChatMarkdownLinkCoordinator(openURL: openURL)
    }
}
