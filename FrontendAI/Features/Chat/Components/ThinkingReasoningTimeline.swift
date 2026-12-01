import SwiftUI

struct ThinkingReasoningTimeline: View {
    let blocks: [ChatMarkdownBlock]
    let isStreaming: Bool
    let fadesStreamingText: Bool
    @State private var countAtPresentation: Int

    init(blocks: [ChatMarkdownBlock], isStreaming: Bool, fadesStreamingText: Bool) {
        self.blocks = blocks
        self.isStreaming = isStreaming
        self.fadesStreamingText = fadesStreamingText
        // A newly presented sheet starts with all existing steps already visible.
        _countAtPresentation = State(initialValue: blocks.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if blocks.isEmpty {
                Text("No reasoning available yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(blocks.enumerated(), id: \.element.id) { index, block in
                ThinkingReasoningStep(
                    block: block,
                    isFirst: index == 0,
                    isLast: index == blocks.count - 1,
                    isStreaming: isStreaming,
                    isNew: index >= countAtPresentation
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(ChatMarkdownDocumentStyle(fadesStreamingText: isStreaming && fadesStreamingText))
    }
}
