import SwiftUI

/// Keep reveal history above the rendering choice: completing a link must not refade its paragraph.
struct ChatMarkdownInlineText: View {
    let text: AttributedString
    @Environment(\.chatMarkdownTextColor) private var textColor
    @Environment(\.chatMarkdownFades) private var fades
    @State private var reveal = ChatTextRevealState()
    @State private var keepsNativeLayout = false

    var body: some View {
        Group {
            if fades || keepsNativeLayout || text.runs.contains(where: { $0.link != nil || $0[ChatSpoilerAttribute.self] != nil }) {
                ChatMarkdownLinkText(text: text, reveal: reveal)
            } else {
                Text(ChatMarkdownInlineStyle.applyingEmphasisColor(to: text, textColor: textColor))
            }
        }
        .opacity(fades && reveal.text.isEmpty && !text.characters.isEmpty ? 0 : 1)
        .onAppear(perform: update)
        .onChange(of: text) { _, _ in update() }
        .onChange(of: fades) { _, _ in update() }
    }

    private func update() {
        let now = ProcessInfo.processInfo.systemUptime
        // Keep the same metrics and selection when generation finishes.
        if fades { keepsNativeLayout = true }
        reveal.update(String(text.characters), enabled: fades, now: now)
    }
}
