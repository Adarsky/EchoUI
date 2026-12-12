import SwiftUI

struct ChatThemeMiniature: View {
    let appearance: ChatAppearanceSnapshot
    @State private var wallpaper: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1.05, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let inset = width * 0.1
                    let messageWidth = width - 2 * inset

                    ZStack(alignment: .top) {
                        backdrop(size: proxy.size)
                        VStack(spacing: width * 0.05) {
                            miniatureMessage(isUser: true, availableWidth: messageWidth)
                            miniatureMessage(isUser: false, availableWidth: messageWidth)
                        }
                        .padding(.horizontal, inset)
                        .padding(.top, width * 0.115)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .task(id: appearance.wallpaperPath) {
                wallpaper = nil
                guard !appearance.wallpaperPath.isEmpty else { return }
                let image = await Self.thumbnail(from: appearance.wallpaperPath)
                guard !Task.isCancelled else { return }
                wallpaper = image
            }
    }

    @ViewBuilder
    private func backdrop(size: CGSize) -> some View {
        if let wallpaper {
            Image(uiImage: wallpaper)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: appearance.wallpaperBlurEnabled ? appearance.clampedWallpaperBlurRadius * size.width / 390 : 0)
                .clipped()
                .overlay(.black.opacity(appearance.clampedWallpaperTintOpacity))
        } else {
            // A wallpaper-free swatch takes its two inks from the conversation.
            let outgoing = ChatAppearanceColor.makeColor(
                red: appearance.userBubbleRed, green: appearance.userBubbleGreen,
                blue: appearance.userBubbleBlue, opacity: 1
            )
            let incoming = ChatAppearanceColor.makeColor(
                red: appearance.botBubbleRed, green: appearance.botBubbleGreen,
                blue: appearance.botBubbleBlue, opacity: 1
            )
            ZStack {
                Color(.secondarySystemGroupedBackground)
                LinearGradient(colors: [outgoing.opacity(0.50), outgoing.opacity(0.12), incoming.opacity(0.32)],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                Canvas { context, canvas in
                    let center = CGPoint(x: canvas.width * 1.15, y: canvas.height * 1.18)
                    for scale in [0.42, 0.57, 0.72] {
                        let radius = canvas.width * scale
                        let bounds = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                        context.stroke(Path(ellipseIn: bounds), with: .color(incoming.opacity(0.31)), lineWidth: 0.8)
                    }
                }
            }
        }
    }

    private func miniatureMessage(isUser: Bool, availableWidth: CGFloat) -> some View {
        let isFullWidth = appearance.usesFullWidthLayout(isUser: isUser)
        let isClear = isFullWidth || (isUser ? appearance.userBubbleTransparent : appearance.botBubbleTransparent)
        let widthRatio = isUser ? appearance.clampedUserMessageBubbleWidthRatio : appearance.clampedBotMessageBubbleWidthRatio
        let width = availableWidth * (isFullWidth ? 1 : widthRatio * (isUser ? 0.94 : 0.84))
        let height = availableWidth * 0.215
        let radius = isUser ? appearance.clampedUserMessageBubbleCornerRadius : appearance.clampedBotMessageBubbleCornerRadius
        let shape = RoundedRectangle(cornerRadius: radius * availableWidth / 290)
        let ink = isUser && !isClear ? Color.white : Color.primary
        let fill = ChatAppearanceColor.makeColor(
            red: isUser ? appearance.userBubbleRed : appearance.botBubbleRed,
            green: isUser ? appearance.userBubbleGreen : appearance.botBubbleGreen,
            blue: isUser ? appearance.userBubbleBlue : appearance.botBubbleBlue,
            opacity: isUser ? appearance.userBubbleOpacity : appearance.botBubbleOpacity
        )

        return VStack(alignment: .leading, spacing: height * 0.13) {
            Capsule().frame(width: width * 0.66, height: height * 0.12)
            Capsule().frame(width: width * (isUser ? 0.38 : 0.5), height: height * 0.12)
        }
        .foregroundStyle(ink.opacity(isClear ? 0.64 : 0.82))
        .frame(width: width, height: height)
        .background {
            if !isClear {
                shape.fill(fill)
                ChatMaterialBackground(material: appearance.messageMaterial, shape: shape)
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser && !isFullWidth ? .trailing : .leading)
    }

    @concurrent
    private static func thumbnail(from path: String) async -> UIImage? {
        ChatWallpaperStore.loadImage(from: path)?.preparingThumbnail(of: CGSize(width: 440, height: 440))
    }
}
