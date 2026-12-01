import SwiftUI

struct ChatMarkdownInlineView: View {
    let parts: [ChatMarkdownInline]
    @Environment(\.chatRevealedSpoilers) private var revealedSpoilers

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(parts) { part in
                if let url = part.imageURL {
                    if let id = part.spoilerID, !revealedSpoilers.contains(id) {
                        ChatMarkdownInlineText(text: imagePlaceholder(spoilerID: id))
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

    private func imagePlaceholder(spoilerID: Int) -> AttributedString {
        var placeholder = AttributedString("Hidden image")
        placeholder[ChatSpoilerAttribute.self] = spoilerID
        return placeholder
    }
}
