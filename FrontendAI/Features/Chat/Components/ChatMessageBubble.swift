import SwiftUI

/// The real row and the temporary send overlay use exactly the same text layout.
struct ChatMessageBubble: View {
    @ObservedObject var message: ChatMessageModel
    var showsBackground = true
    @Environment(\.chatAppearance) private var appearance

    var body: some View {
        ChatMarkdownView(
            blocks: message.markdownBlocks,
            fadesStreamingText: message.isStreaming && appearance.messageTextFadeInEnabled,
            textColor: textColor
        )
        .environment(\.chatRevealedSpoilers, message.revealedSpoilers)
        .environment(\.chatRevealSpoiler, message.revealSpoiler)
        .padding(12)
        .background {
            if showsBackground {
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

    private var textColor: Color {
        message.isUser && !isTransparent ? .white : .primary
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
