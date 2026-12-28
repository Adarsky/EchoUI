import SwiftUI

struct ChatHeaderBar: ToolbarContent {
    let bot: Bot
    let isGenerating: Bool
    @Binding var showCharacterProfile: Bool
    var maxWidth: CGFloat = 220

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            profileButton
                .padding(.leading, 4)
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private var profileButton: some View {
        let photo = bot.avatarData.flatMap { UIImage(data: $0) }
        return Button { showCharacterProfile = true } label: {
            HStack(spacing: 8) {
                avatar(photo: photo)
                    .modifier(ChatAvatarGlass(isGenerating: isGenerating, hasPhoto: photo != nil))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityHidden(true)

                ChatHeaderName(name: bot.name, isGenerating: isGenerating)
            }
            // A leading toolbar item can otherwise compress the name down to zero width.
            .frame(maxWidth: maxWidth, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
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
    let bot = Bot(
        name: "Assistant",
        avatarSystemName: "circle.circle.fill",
        iconColor: .blue,
        subtitle: "Ready to help",
        date: "Today",
        isPinned: false,
        greeting: "Hi!",
        avatarData: UIImage(resource: .appIconPreview).pngData()
    )
    NavigationStack {
        Color.clear
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ChatHeaderBar(bot: bot, isGenerating: true, showCharacterProfile: .constant(false))
            }
    }
}
