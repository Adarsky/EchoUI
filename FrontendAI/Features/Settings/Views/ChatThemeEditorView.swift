import SwiftUI

struct ChatThemeEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var appearance: ChatAppearanceSnapshot
    @State private var pendingWallpaper: UIImage?
    @State private var saving = false
    @State private var wallpaperSaveFailed = false
    @State private var confirmsDeletion = false

    private let isNew: Bool
    let onSave: (String, ChatAppearanceSnapshot) -> Void
    let onDelete: (() -> Void)?

    init(
        appearance: ChatAppearanceSnapshot, name: String? = nil,
        onSave: @escaping (String, ChatAppearanceSnapshot) -> Void, onDelete: (() -> Void)? = nil
    ) {
        _appearance = State(initialValue: appearance)
        _name = State(initialValue: name ?? "")
        isNew = name == nil
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            ChatAppearanceForm(
                appearance: $appearance, wallpaperOverride: pendingWallpaper, onSetWallpaper: setWallpaper,
                onDeleteTheme: onDelete == nil ? nil : { confirmsDeletion = true }
            ) {
                Section("Theme Name") {
                    TextField("Theme name", text: $name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .accessibilityIdentifier("themeEditor.name")
                }
            } themeActions: {
                EmptyView()
            }
            .navigationTitle(isNew ? "New Theme" : "Edit Theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.tint(.blue).interactive())
                    }
                    .buttonStyle(.plain)
                    .disabled(trimmedName.isEmpty || saving)
                    .opacity(trimmedName.isEmpty || saving ? 0.45 : 1)
                    .accessibilityLabel("Save")
                    .accessibilityIdentifier("themeEditor.save")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(saving)
        .disabled(saving)
        .themeDeletionAlert(isPresented: $confirmsDeletion) {
            onDelete?()
            dismiss()
        }
        .alert("Couldn’t Save Wallpaper", isPresented: $wallpaperSaveFailed) {
            Button("OK", role: .cancel) { }
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func setWallpaper(_ result: WallpaperEditorResult?) {
        pendingWallpaper = result?.image
        appearance.setWallpaper(result, path: "")
    }

    private func save() {
        guard !trimmedName.isEmpty, !saving else { return }
        guard let pendingWallpaper else {
            onSave(trimmedName, appearance)
            dismiss()
            return
        }

        saving = true
        Task {
            let path = await Task.detached(priority: .userInitiated) { ChatWallpaperStore.saveImage(pendingWallpaper) }.value
            saving = false
            guard let path else {
                wallpaperSaveFailed = true
                return
            }
            appearance.wallpaperPath = path
            onSave(trimmedName, appearance)
            dismiss()
        }
    }
}
