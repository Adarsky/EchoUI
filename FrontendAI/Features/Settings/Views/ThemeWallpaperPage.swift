import SwiftUI

struct ThemeWallpaperPage: View {
    let image: UIImage?
    let appearance: ChatAppearanceSnapshot
    let onChange: (WallpaperEditorResult?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var chosenPhoto: UIImage?
    @State private var choosingPhoto = false

    var body: some View {
        Group {
            if let photo = chosenPhoto ?? image {
                WallpaperImageEditorView(
                    image: photo,
                    initialBlurEnabled: appearance.wallpaperBlurEnabled,
                    initialBlurRadius: appearance.wallpaperBlurRadius,
                    initialTintOpacity: appearance.wallpaperTintOpacity,
                    onRemove: image == nil ? nil : { finishEditing(nil) },
                    onApply: finishEditing
                )
            } else {
                ContentUnavailableView {
                    Label("No Wallpaper", systemImage: "photo")
                } actions: {
                    Button("Choose Photo") { choosingPhoto = true }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("wallpaperEditor.choosePhoto")
                }
                .modifier(WallpaperPhotoPicker(isPresented: $choosingPhoto) { chosenPhoto = $0 })
            }
        }
        .navigationTitle("Edit Wallpaper")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func finishEditing(_ result: WallpaperEditorResult?) {
        onChange(result)
        dismiss()
    }
}
