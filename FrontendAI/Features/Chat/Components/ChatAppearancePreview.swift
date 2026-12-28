import SwiftUI

struct ChatAppearancePreview: View {
    static let userMessage = "Where should our story begin?"
    static let botMessage = "At the bookshop by the sea, just before it opens."

    let appearance: ChatAppearanceSnapshot
    let wallpaperImage: UIImage?
    var botName: String?

    @State private var availableWidth: CGFloat = 300

    var body: some View {
        VStack(spacing: 6) {
            ChatAppearancePreviewRow(text: Self.userMessage, isUser: true, availableWidth: availableWidth)
            ChatAppearancePreviewRow(text: Self.botMessage, isUser: false, availableWidth: availableWidth, botName: botName ?? "Bot")
        }
        .environment(\.chatAppearance, appearance)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            if let wallpaperImage {
                GeometryReader { proxy in
                    Image(uiImage: wallpaperImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: appearance.wallpaperBlurEnabled ? appearance.clampedWallpaperBlurRadius : 0)
                        .overlay(Color.black.opacity(appearance.clampedWallpaperTintOpacity))
                        .clipped()
                }
                .accessibilityHidden(true)
            }
            ChatSnowfall()
        }
        .clipShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("appearance.preview")
    }
}
