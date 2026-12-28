import SwiftUI

/// Keep reveal history above the rendering choice: completing a link must not refade its paragraph.
struct ChatMarkdownInlineText: View {
    let text: AttributedString
    @Environment(\.chatMarkdownTextColor) private var textColor
    @Environment(\.chatUsesSavedMath) private var saved
    @Environment(\.chatMarkdownFades) private var fades
    @State private var reveal = ChatTextRevealState()
    @State private var keepsNativeLayout = false

    var body: some View {
        Group {
            if saved, !keepsNativeLayout, let equation = standaloneEquation {
                // In saved tables a cell often contains just one equation.
                // Reuse the image and copy action instead of mounting a text view.
                ChatMathDisplayView(expression: equation, expands: false)
                    .chatEmbeddedText()
            } else if text.runs.contains(where: { $0[ChatMathAttribute.self] != nil }) {
                ChatMathParagraph(text: text, reveal: reveal)
                    .chatEmbeddedText()
            } else if fades || keepsNativeLayout || text.runs.contains(where: { $0.link != nil || $0[ChatSpoilerAttribute.self] != nil }) {
                ChatMarkdownLinkText(text: text, reveal: reveal).equatable()
                    .chatEmbeddedText()
            } else {
                Text(ChatMarkdownInlineStyle.applyingEmphasisColor(to: text, textColor: textColor))
            }
        }
        .opacity(fades && reveal.text.isEmpty && !text.characters.isEmpty ? 0 : 1)
        .onAppear(perform: update)
        .onChange(of: text) { _, _ in update() }
        .onChange(of: fades) { _, _ in update() }
    }

    private var standaloneEquation: ChatMathExpression? {
        guard let run = text.runs.first, let expression = run[ChatMathAttribute.self],
              run.link == nil, run[ChatSpoilerAttribute.self] == nil,
              run.inlinePresentationIntent == nil, text.characters.count == 1 else { return nil }
        return expression
    }

    private func update() {
        // Saved paragraphs have no pending reveal. Populating their state on
        // every lazy mount would invalidate the entire paragraph a second time.
        guard fades || keepsNativeLayout else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // Keep the same metrics and selection when generation finishes.
        if fades { keepsNativeLayout = true }
        reveal.update(String(text.characters), enabled: fades, now: now)
    }
}
