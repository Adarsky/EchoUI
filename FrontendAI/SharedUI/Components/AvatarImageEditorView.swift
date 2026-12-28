import SwiftUI
import UIKit

struct AvatarEditorDraftImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct AvatarImageEditorView: View {
    let onCancel: () -> Void
    let onApply: (UIImage) -> Void

    @State private var crop: ImageCrop

    init(image: UIImage, onCancel: @escaping () -> Void, onApply: @escaping (UIImage) -> Void) {
        self.onCancel = onCancel
        self.onApply = onApply
        _crop = State(initialValue: ImageCrop(image: image, target: .avatar))
    }

    var body: some View {
        NavigationStack {
            ImageCropEditor(crop: $crop) { EmptyView() }
                .navigationTitle("Edit Avatar")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel", action: onCancel)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Use Photo") { onApply(crop.renderedImage()) }
                            .fontWeight(.semibold)
                    }
                }
        }
    }
}
