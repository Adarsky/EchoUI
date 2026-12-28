import SwiftUI

/// TextKit keeps streaming text selectable and provides native per-link menus.
/// Unchanged text keeps its layout; opacity animations run in Core Animation.
struct ChatMarkdownLinkText: UIViewRepresentable, Equatable {
    let text: AttributedString
    let reveal: ChatTextRevealState
    @Environment(\.openURL) private var openURL
    @Environment(\.chatMarkdownTextColor) private var textColor
    @Environment(\.chatRevealedSpoilers) private var revealedSpoilers
    @Environment(\.chatRevealSpoiler) private var revealSpoiler
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text == rhs.text && lhs.reveal.spans == rhs.reveal.spans && lhs.reveal.text == rhs.reveal.text
    }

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
        // An unsupported equation expands to literal TeX instead of one attachment.
        // Reveal ranges are in UTF-16 and must never be applied to a different string.
        view.updateReveal(view.attributedText.length == reveal.text.utf16.count ? reveal : ChatTextRevealState())
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChatMarkdownParagraphView, context: Context) -> CGSize? {
        // Horizontal code scrollers ask for an unconstrained width.
        uiView.textSize(width: proposal.width)
    }

    func makeCoordinator() -> ChatMarkdownLinkCoordinator {
        ChatMarkdownLinkCoordinator(openURL: openURL)
    }
}
