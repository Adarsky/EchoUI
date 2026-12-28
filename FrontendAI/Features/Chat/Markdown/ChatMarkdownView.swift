import SwiftUI

struct ChatMarkdownView: View {
    let blocks: [ChatMarkdownBlock]
    var fadesStreamingText = false
    var textColor: Color = .primary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A transport flush can contain hundreds of lines. Only animate the tail,
        // avoiding offscreen TextKit masks and layers for the entire backlog.
        let fadeStart = blocks.suffix(3).first?.id ?? 0
        VStack(alignment: .leading, spacing: 24) {
            ForEach(blocks) { block in
                ChatMarkdownBlockView(block: block)
                    .equatable()
                    .environment(\.chatMarkdownFades, fadesStreamingText && !reduceMotion && block.id >= fadeStart)
            }
        }
        .modifier(ChatMarkdownDocumentStyle(textColor: textColor, fadesStreamingText: fadesStreamingText))
    }
}
