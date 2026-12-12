import SwiftUI

struct ChatHeaderBar: View {
    let bot: Bot
    let isGenerating: Bool
    @Binding var showCharacterProfile: Bool

    var body: some View {
        let photo = bot.avatarData.flatMap { UIImage(data: $0) }
        Button { showCharacterProfile = true } label: {
            HStack(spacing: 4) {
                avatar(photo: photo)
                    .modifier(ChatAvatarGlass(isGenerating: isGenerating, hasPhoto: photo != nil))
                    .frame(width: max(44, ChatAvatarGlass.canvasDiameter(for: ChatAvatarGlass.photoDiameter) + 4),
                           height: max(44, ChatAvatarGlass.photoDiameter))
                    .accessibilityHidden(true)

                ChatHeaderName(name: bot.name, isGenerating: isGenerating)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bot.name)
        .accessibilityValue("Generating response", isEnabled: isGenerating)
        .accessibilityIdentifier("chat.header.profile")
    }

    @ViewBuilder private func avatar(photo: UIImage?) -> some View {
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: ChatAvatarGlass.photoDiameter, height: ChatAvatarGlass.photoDiameter)
                .clipShape(.circle)
        } else {
            Image(systemName: bot.avatarSystemName)
                .resizable()
                .scaledToFit()
                .padding(4)
                .frame(width: ChatAvatarGlass.photoDiameter, height: ChatAvatarGlass.photoDiameter)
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
            avatarData: UIImage(resource: .appIconPreview).pngData()
        ),
        isGenerating: true,
        showCharacterProfile: .constant(false)
    )
}
