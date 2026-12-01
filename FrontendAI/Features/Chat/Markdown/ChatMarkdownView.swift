import SwiftUI

struct ChatMarkdownView: View {
    let blocks: [ChatMarkdownBlock]
    var fadesStreamingText = false
    var textColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                ChatMarkdownBlockView(block: block)
                    .equatable()
            }
        }
        .modifier(ChatMarkdownDocumentStyle(textColor: textColor, fadesStreamingText: fadesStreamingText))
    }
}
