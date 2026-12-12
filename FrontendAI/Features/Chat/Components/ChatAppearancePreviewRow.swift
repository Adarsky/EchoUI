import SwiftUI

struct ChatAppearancePreviewRow: View {
    @StateObject private var message: ChatMessageModel
    @Environment(\.chatAppearance) private var appearance

    let availableWidth: CGFloat
    let botName: String

    init(text: String, isUser: Bool, availableWidth: CGFloat, botName: String = "Bot") {
        _message = StateObject(wrappedValue: ChatMessageModel(content: text, isUser: isUser))
        self.availableWidth = availableWidth
        self.botName = botName
    }

    var body: some View {
        let isUser = message.isUser
        let ratio = isUser ? appearance.clampedUserMessageBubbleWidthRatio : appearance.clampedBotMessageBubbleWidthRatio
        let alignment: Alignment = isUser && !appearance.usesFullWidthLayout(isUser: true) ? .trailing : .leading
        ChatMessageBubble(message: message)
            .font(.footnote)
            .frame(maxWidth: max(1, availableWidth * ratio), alignment: alignment)
            .frame(maxWidth: .infinity, alignment: alignment)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(isUser ? "You" : botName): \(message.content)")
    }
}
