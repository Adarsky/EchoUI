import SwiftUI
import PhotosUI

struct ThemeWallpaperSection: View {
    let image: UIImage?
    let appearance: ChatAppearanceSnapshot
    let isLoading: Bool
    let onChange: (WallpaperEditorResult?) -> Void

    var body: some View {
        Section {
            NavigationLink {
                ThemeWallpaperPage(image: image, appearance: appearance, onChange: onChange)
            } label: {
                LabeledContent {
                    if isLoading {
                        ProgressView()
                    } else {
                        Text(image == nil ? "None" : "Custom")
                    }
                } label: {
                    Label("Wallpaper", systemImage: "photo")
                }
            }
            .disabled(isLoading)
            .accessibilityLabel("Wallpaper")
            .accessibilityValue(isLoading ? "Loading" : (image == nil ? "None" : "Custom"))
            .accessibilityIdentifier("themeEditor.wallpaper")
        }
    }
}

struct WallpaperPhotoPicker: ViewModifier {
    @Binding var isPresented: Bool
    let onPick: (UIImage) -> Void
    @State private var selection: PhotosPickerItem?
    @State private var loadFailed = false

    func body(content: Content) -> some View {
        content
            .disabled(selection != nil)
            .overlay {
                if selection != nil {
                    ProgressView("Loading photo")
                        .padding()
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
            .photosPicker(isPresented: $isPresented, selection: $selection, matching: .images, photoLibrary: .shared())
            .task(id: selection) {
                guard let selection else { return }
                let image = await Self.load(selection)
                guard !Task.isCancelled else { return }
                self.selection = nil
                if let image {
                    onPick(image)
                } else {
                    loadFailed = true
                }
            }
            .alert("Couldn’t Open Photo", isPresented: $loadFailed) {
                Button("OK", role: .cancel) { }
            }
    }

    @concurrent
    private static func load(_ item: PhotosPickerItem) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled else { return nil }
        return UIImage(data: data)?.normalizedForWallpaperEditing()
    }
}
