import SwiftUI

struct ChatThemeCarousel: View {
    let presets: [ChatAppearancePreset]
    let selectedID: UUID?
    let charactersByPreset: [UUID: [BotModel]]
    let onSelect: (ChatAppearancePreset) -> Void
    let onCreate: () -> Void
    let onDelete: (ChatAppearancePreset) -> Void
    @ScaledMetric(relativeTo: .caption) private var cardWidth: CGFloat = 100

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(presets) { preset in
                        Button {
                            onSelect(preset)
                        } label: {
                            ChatThemeCard(
                                preset: preset,
                                characters: charactersByPreset[preset.id] ?? [],
                                isSelected: preset.id == selectedID
                            )
                        }
                        .frame(width: min(cardWidth, 180))
                        .id(preset.id)
                        .accessibilityIdentifier("appearance.theme.\(preset.id.uuidString)")
                        .modifier(ChatThemeMenu(apply: { onSelect(preset) }, delete: { onDelete(preset) }))
                    }
                    Button(action: onCreate) {
                        VStack(alignment: .leading, spacing: 6) {
                            Color.clear
                                .aspectRatio(1.05, contentMode: .fit)
                                .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16)
                                        .strokeBorder(.secondary.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                }
                                .overlay {
                                    Image(systemName: "plus")
                                        .font(.title3.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            Text("Save Theme")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .frame(width: min(cardWidth, 180))
                    .accessibilityLabel("Save Theme")
                    .accessibilityHint("Saves the current chat appearance as a new theme.")
                    .accessibilityIdentifier("appearance.newTheme")
                }
                .buttonStyle(.plain)
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .contentMargins(.vertical, 8, for: .scrollContent)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("appearance.themeCarousel")
            .onChange(of: selectedID, initial: true) {
                if let selectedID { reader.scrollTo(selectedID) }
            }
        }
    }
}
