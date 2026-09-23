import SwiftUI

struct ChatAppearancePreviewRow: View {
    @StateObject private var message: ChatMessageModel

    let availableWidth: CGFloat
    let botName: String

    init(text: String, isUser: Bool, availableWidth: CGFloat, botName: String = "Bot") {
        _message = StateObject(wrappedValue: ChatMessageModel(content: text, isUser: isUser))
        self.availableWidth = availableWidth
        self.botName = botName
    }

    var body: some View {
        MessageRow(
            msg: message,
            availableWidth: availableWidth,
            botName: botName,
            regenerate: { _ in },
            switchVariant: { _, _ in },
            onDelete: { _ in }
        )
        .allowsHitTesting(false)
    }
}
