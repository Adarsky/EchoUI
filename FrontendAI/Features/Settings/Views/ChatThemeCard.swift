import SwiftUI

extension View {
    func themeDeletionAlert(isPresented: Binding<Bool>, action: @escaping () -> Void) -> some View {
        alert("Delete Theme?", isPresented: isPresented) {
            Button("Delete Theme", role: .destructive, action: action)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Chats using this theme will keep their current appearance.")
        }
    }
}

struct ChatThemeMenu: ViewModifier {
    var edit: (() -> Void)?
    let apply: () -> Void
    let delete: () -> Void
    @State private var confirmsDeletion = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let edit { Button("Edit Theme", systemImage: "pencil", action: edit) }
                Button("Use Theme", systemImage: "checkmark", action: apply)
                Button("Delete Theme", systemImage: "trash", role: .destructive) {
                    confirmsDeletion = true
                }
            }
            .themeDeletionAlert(isPresented: $confirmsDeletion, action: delete)
    }
}

struct ChatThemeCard: View {
    let preset: ChatAppearancePreset
    let characters: [BotModel]
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ChatThemeMiniature(appearance: preset.appearance)
                .overlay(alignment: .bottomLeading) {
                    if !characters.isEmpty {
                        ChatThemeAvatars(characters: characters)
                            .padding(8)
                    } else {
                        Image(systemName: "swatchpalette")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color(.secondarySystemGroupedBackground), in: .circle)
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .background(.black.opacity(0.35), in: .circle)
                            .padding(8)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                            lineWidth: isSelected ? 2.5 : 0.5
                        )
                }

            Text(preset.name)
                .font(.caption.weight(isSelected ? .bold : .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: preset.name))
        .accessibilityValue(Text(verbatim: accessibilityUsage))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityUsage: String {
        guard !characters.isEmpty else { return "No characters using this theme" }
        let names = characters.prefix(3).map(\.name).formatted(.list(type: .and))
        if characters.count > 3 {
            return "Used by \(names) and \(characters.count - 3) more"
        }
        return "Used by \(names)"
    }
}

private struct ChatThemeAvatars: View {
    let characters: [BotModel]

    var body: some View {
        HStack(spacing: -5) {
            ForEach(characters.prefix(characters.count > 3 ? 2 : 3)) { character in
                ChatThemeAvatar(character: character)
            }
            if characters.count > 3 {
                Text(characters.count > 101 ? "99+" : "+\(characters.count - 2)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Color(.secondarySystemGroupedBackground), in: .capsule)
                    .overlay { Capsule().strokeBorder(.primary.opacity(0.16), lineWidth: 1) }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ChatThemeAvatar: View {
    let character: BotModel
    @State private var thumbnail: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemGroupedBackground)
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: character.avatarSystemName)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: 22, height: 22)
        .clipShape(.circle)
        .overlay {
            Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5)
        }
        .task(id: character.avatarData) {
            thumbnail = nil
            guard let data = character.avatarData else { return }
            let image = await Self.thumbnail(from: data)
            guard !Task.isCancelled else { return }
            thumbnail = image
        }
    }

    @concurrent
    private static func thumbnail(from data: Data) async -> UIImage? {
        UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 72, height: 72))
    }
}
