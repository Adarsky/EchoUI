import SwiftUI

struct ChatHeaderBar: View {
    let bot: Bot
    let isGenerating: Bool
    @Binding var showCharacterProfile: Bool

    var body: some View {
        Button { showCharacterProfile = true } label: {
            HStack(spacing: 4) {
                avatar
                    .modifier(ChatAvatarGlass(isGenerating: isGenerating))
                    .frame(width: 48, height: 44)
                    .accessibilityHidden(true)

                Text(bot.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bot.name)
        .accessibilityValue("Generating response", isEnabled: isGenerating)
        .accessibilityIdentifier("chat.header.profile")
    }

    @ViewBuilder private var avatar: some View {
        if let data = bot.avatarData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 32, height: 32)
                .clipShape(.circle)
        } else {
            Image(systemName: bot.avatarSystemName)
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)
                .foregroundStyle(.primary)
        }
    }
}

#Preview("Generating") {
    ChatHeaderBar(
        bot: Bot(
            name: "Assistant",
            avatarSystemName: "circle.circle.fill",
            iconColor: .blue,
            subtitle: "Ready to help",
            date: "Today",
            isPinned: false,
            greeting: "Hi!",
            avatarData: nil
        ),
        isGenerating: true,
        showCharacterProfile: .constant(false)
    )
}
