import SwiftUI

/// The real row and the temporary send overlay use exactly the same text layout.
struct ChatMessageBubble: View {
    static let contentInset: CGFloat = 12

    @ObservedObject var message: ChatMessageModel
    @State private var displayedStream = false
    var showsBackground = true
    var documents: [ChatMediaReference] = []
    @Environment(\.chatAppearance) private var appearance

    var body: some View {
        let fullWidth = appearance.usesFullWidthLayout(isUser: message.isUser)
        let textColor: Color = message.isUser && !fullWidth && !isTransparent ? .white : .primary
        VStack(alignment: .leading, spacing: 8) {
            if !documents.isEmpty {
                MessageDocuments(files: documents).chatEmbeddedText()
            }
            if documents.isEmpty || !message.content.isEmpty {
                ChatMarkdownView(
                    blocks: message.markdownBlocks,
                    fadesStreamingText: message.isStreaming && appearance.messageTextFadeInEnabled,
                    textColor: textColor
                )
            }
        }
        .modifier(ChatReadingText(enabled: isTransparent || fullWidth))
        // Preserve the live paragraph and its line breaks on the final packet.
        .environment(\.chatUsesSavedMath, !message.isStreaming && !displayedStream)
        .onChange(of: message.isStreaming, initial: true) { _, streaming in
            if streaming { displayedStream = true }
        }
        .environment(\.chatRevealedSpoilers, message.revealedSpoilers)
        .environment(\.chatRevealSpoiler, message.revealSpoiler)
        .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
        .padding(fullWidth ? .vertical : .all, Self.contentInset)
        .background {
            if showsBackground && !fullWidth {
                shape.fill(fillColor)
                if !isTransparent {
                    ChatMaterialBackground(material: appearance.messageMaterial, shape: shape)
                }
            }
        }
        .foregroundStyle(textColor)
    }

    private var isTransparent: Bool {
        message.isUser ? appearance.userBubbleTransparent : appearance.botBubbleTransparent
    }

    private var fillColor: Color {
        guard !isTransparent else { return .clear }
        return ChatAppearanceColor.makeColor(
            red: message.isUser ? appearance.userBubbleRed : appearance.botBubbleRed,
            green: message.isUser ? appearance.userBubbleGreen : appearance.botBubbleGreen,
            blue: message.isUser ? appearance.userBubbleBlue : appearance.botBubbleBlue,
            opacity: message.isUser ? appearance.userBubbleOpacity : appearance.botBubbleOpacity
        )
    }

    private var shape: RoundedRectangle {
        .init(cornerRadius: CGFloat(message.isUser ? appearance.clampedUserMessageBubbleCornerRadius
                                   : appearance.clampedBotMessageBubbleCornerRadius), style: .continuous)
    }
}
