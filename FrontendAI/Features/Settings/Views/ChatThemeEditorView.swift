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
                appearance: $appearance, wallpaperOverride: pendingWallpaper, onSetWallpaper: setWallpaper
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
                if onDelete != nil {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Delete Theme", systemImage: "trash", role: .destructive) {
                            confirmsDeletion = true
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(trimmedName.isEmpty || saving)
                        .accessibilityIdentifier("themeEditor.save")
                }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(saving)
        .disabled(saving)
        .alert("Delete Theme?", isPresented: $confirmsDeletion) {
            Button("Delete Theme", role: .destructive) {
                onDelete?()
                dismiss()
            }
            Button("Cancel", role: .cancel) { }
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
