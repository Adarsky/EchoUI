import SwiftUI

struct ChatThemesView: View {
    @Binding var presets: [ChatAppearancePreset]
    let selectedID: UUID?
    let charactersByPreset: [UUID: [BotModel]]
    let currentAppearance: ChatAppearanceSnapshot
    let onCreate: (String, ChatAppearanceSnapshot) -> Void
    let onApply: (ChatAppearancePreset) -> Void

    @State private var editingTheme: ChatAppearancePreset?
    @State private var creatingTheme = false
    @ScaledMetric(relativeTo: .body) private var minimumCardWidth: CGFloat = 100

    var body: some View {
        ScrollView {
            if presets.isEmpty {
                ContentUnavailableView {
                    Label("No Saved Themes", systemImage: "swatchpalette")
                } actions: {
                    Button("Create Theme") { creatingTheme = true }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 64)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumCardWidth), spacing: 12)], alignment: .leading, spacing: 20) {
                    ForEach(presets) { preset in
                        Button {
                            editingTheme = preset
                        } label: {
                            ChatThemeCard(preset: preset, characters: charactersByPreset[preset.id] ?? [], isSelected: preset.id == selectedID)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit theme")
                        .accessibilityIdentifier("themeLibrary.edit.\(preset.id)")
                        .contextMenu {
                            Button("Edit Theme", systemImage: "pencil") { editingTheme = preset }
                            Button("Use Theme", systemImage: "checkmark") { onApply(preset) }
                        }
                    }
                }
                .padding(20)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Chat Themes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Create Theme", systemImage: "plus") { creatingTheme = true }
                    .accessibilityIdentifier("themeLibrary.newTheme")
            }
        }
        .sheet(isPresented: $creatingTheme) {
            ChatThemeEditorView(appearance: currentAppearance, onSave: onCreate)
        }
        .sheet(item: $editingTheme) { preset in
            ChatThemeEditorView(appearance: preset.appearance, name: preset.name) { name, appearance in
                var edited = preset
                edited.name = name
                edited.appearance = appearance
                presets = ChatAppearancePresetStore.update(edited)
            } onDelete: {
                presets = ChatAppearancePresetStore.delete(preset)
            }
        }
    }
}
