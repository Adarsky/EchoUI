import PhotosUI
import SwiftUI

struct AvatarPhotoEditor: ViewModifier {
    @Binding var selection: PhotosPickerItem?
    @Binding var data: Data?
    let dismissKeyboard: () -> Void
    @State private var draft: AvatarEditorDraftImage?
    @State private var showsError = false

    func body(content: Content) -> some View {
        content
            .task(id: selection) {
                guard let selection else { return }
                let bytes = try? await selection.loadTransferable(type: Data.self)
                guard !Task.isCancelled, self.selection == selection else { return }
                guard let bytes, let image = UIImage(data: bytes) else {
                    self.selection = nil
                    showsError = true
                    return
                }
                dismissKeyboard()
                draft = AvatarEditorDraftImage(image: image)
            }
            .sheet(item: $draft, onDismiss: { selection = nil }) { item in
                AvatarImageEditorView(image: item.image, onCancel: { draft = nil }) { image in
                    if let jpeg = image.jpegData(compressionQuality: 0.9) {
                        data = jpeg
                    } else {
                        showsError = true
                    }
                    draft = nil
                }
            }
            .alert("Couldn’t Use Photo", isPresented: $showsError) { } message: {
                Text("Choose another photo and try again.")
            }
    }
}
