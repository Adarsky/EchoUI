import SwiftUI

/// TextKit keeps streaming text selectable and provides native per-link menus.
/// Unchanged text keeps its layout; opacity animations run in Core Animation.
struct ChatMarkdownLinkText: UIViewRepresentable {
    let text: AttributedString
    let reveal: ChatTextRevealState
    @Environment(\.openURL) private var openURL
    @Environment(\.chatMarkdownTextColor) private var textColor
    @Environment(\.chatRevealedSpoilers) private var revealedSpoilers
    @Environment(\.chatRevealSpoiler) private var revealSpoiler
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    func makeUIView(context: Context) -> ChatMarkdownParagraphView {
        let paragraph = ChatMarkdownParagraphView()
        let view = paragraph.textView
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
        return paragraph
    }

    func updateUIView(_ paragraph: ChatMarkdownParagraphView, context: Context) {
        let view = paragraph.textView
        context.coordinator.openURL = openURL
        context.coordinator.clipboard = context.environment.chatClipboard
        view.didCopy = context.environment.chatClipboard.didCopy
        view.updateReveal(reveal)
        let font = context.environment.font ?? .body
        let resolvedFont = font.resolve(in: context.environment.fontResolutionContext)
        let resolvedColor = textColor.resolve(in: context.environment)
        paragraph.onReveal = revealSpoiler
        paragraph.onOpenLink = { url in openURL(url) }
        paragraph.setMotionEnabled(!reduceMotion && scenePhase == .active)
        if context.coordinator.lastText != text || context.coordinator.lastFont != resolvedFont
            || context.coordinator.lastColor != resolvedColor
            || context.coordinator.lastColorScheme != context.environment.colorScheme
            || context.coordinator.lastContrast != context.environment.colorSchemeContrast {
            context.coordinator.lastText = text
            context.coordinator.lastFont = resolvedFont
            context.coordinator.lastColor = resolvedColor
            context.coordinator.lastColorScheme = context.environment.colorScheme
            context.coordinator.lastContrast = context.environment.colorSchemeContrast
            let attributed = ChatMarkdownLinkTextStyle.attributedText(text, environment: context.environment, textColor: textColor)
            paragraph.setText(attributed, color: UIColor(cgColor: resolvedColor.cgColor), revealed: revealedSpoilers)
        } else {
            paragraph.setRevealed(revealedSpoilers)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChatMarkdownParagraphView, context: Context) -> CGSize? {
        // Horizontal code scrollers ask for an unconstrained width.
        let proposedWidth = proposal.width ?? .infinity
        let width = proposedWidth.isFinite && proposedWidth > 0
            ? proposedWidth : max(1, ceil(uiView.textView.attributedText.size().width))
        return uiView.textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    func makeCoordinator() -> ChatMarkdownLinkCoordinator {
        ChatMarkdownLinkCoordinator(openURL: openURL)
    }
}
