import SwiftUI

struct ChatMarkdownInlineView: View {
    let parts: [ChatMarkdownInline]
    @Environment(\.chatRevealedSpoilers) private var revealedSpoilers

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(parts) { part in
                if let math = part.displayMath {
                    if let id = part.spoilerID, !revealedSpoilers.contains(id) {
                        ChatMarkdownInlineText(text: placeholder("Hidden formula", spoilerID: id))
                    } else {
                        ChatMathDisplayView(expression: math)
                            .chatEmbeddedText()
                    }
                } else if let url = part.imageURL {
                    if let id = part.spoilerID, !revealedSpoilers.contains(id) {
                        ChatMarkdownInlineText(text: placeholder("Hidden image", spoilerID: id))
                    } else {
                        ChatMarkdownImageView(url: url, alternative: String(part.text.characters))
                    }
                } else {
                    ChatMarkdownInlineText(text: part.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func placeholder(_ label: String, spoilerID: Int) -> AttributedString {
        var placeholder = AttributedString(label)
        placeholder[ChatSpoilerAttribute.self] = spoilerID
        return placeholder
    }
}
