import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class ChatAttachmentDraft {
    enum Picker { case camera, photos, files }
    private var pendingPicker: Picker?
    var items: [ChatUpload] = []
    var support = AttachmentSupport.none
    private(set) var menuSource: CGRect?
    var showsMenu = false
    var showsPhotos = false
    var showsCamera = false
    var showsFiles = false
    var error: String?
    private(set) var loading = false
    private var request: Task<Void, Never>?
    struct Destination: Equatable {
        let model: ModelCapabilitiesStore.Key
        let scope: Data
    }
    private(set) var destination: Destination?

    var hasTray: Bool { loading || !items.isEmpty }
    var remaining: Int { max(0, ChatUpload.maximumCount - items.count) }
    var canAttach: Bool { support.isAvailable && remaining > 0 && !loading }

    func configure(for key: Destination?, support: AttachmentSupport) {
        if destination != key || self.support != support {
            cancelMenu()
        }
        if destination != key && (hasTray || showsCamera || showsFiles || showsPhotos) {
            clear()
            error = "The server or model changed. Choose your attachments again before sending."
        }
        if self.support != support { showsFiles = false }
        destination = key
        self.support = support
    }

    func clear() {
        request?.cancel()
        request = nil
        loading = false
        items.removeAll()
        cancelMenu()
        showsPhotos = false
        showsFiles = false
        showsCamera = false
    }

    func openMenu(from source: CGRect) {
        guard canAttach, menuSource == nil, !source.isEmpty else { return }
        menuSource = source
        showsMenu = true
    }

    func cancelMenu() {
        pendingPicker = nil
        showsMenu = false
        menuSource = nil
    }

    func choose(_ picker: Picker) {
        guard showsMenu, canAttach else { return }
        pendingPicker = picker
        showsMenu = false
    }

    // Keep the real plus hidden until the menu has returned to its source.
    func menuDidDisappear() {
        guard !showsMenu else { return }
        menuSource = nil
        guard let picker = pendingPicker else { return }
        pendingPicker = nil
        guard canAttach else { return }
        switch picker {
        case .camera: takePhoto()
        case .photos: showsPhotos = support.photos
        case .files: showsFiles = true
        }
    }

    private func takePhoto() {
        guard support.photos, UIImagePickerController.isSourceTypeAvailable(.camera) else {
            error = AttachmentError.camera.localizedDescription
            return
        }
        let target = destination
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            guard target == destination && support.photos else { return }
            if allowed { showsCamera = true } else { error = AttachmentError.camera.localizedDescription }
        }
    }

    func importPhotos(_ photos: [PhotosPickerItem]) {
        guard !photos.isEmpty else { return }
        load {
            var files = [ChatUpload]()
            for photo in photos {
                try Task.checkCancellation()
                guard let input = try await photo.loadTransferable(type: Data.self) else { throw AttachmentError.invalid }
                files.append(try ChatUpload.photo(input))
            }
            return files
        }
    }

    func importCamera(_ image: UIImage) {
        load {
            guard let data = image.jpegData(compressionQuality: 0.95) else { throw AttachmentError.invalid }
            return [try ChatUpload.photo(data)]
        }
    }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard urls.count <= remaining else { error = AttachmentError.totalSize.localizedDescription; return }
        let formats = support
        load {
            try urls.map {
                try Task.checkCancellation()
                return try ChatUpload.read(url: $0, support: formats)
            }
        }
    }

    private func load(_ operation: @escaping @Sendable () async throws -> [ChatUpload]) {
        guard !loading else { return }
        loading = true
        request = Task {
            defer {
                if !Task.isCancelled {
                    request = nil
                    loading = false
                }
            }
            let job = Task.detached(priority: .userInitiated, operation: operation)
            do {
                let added = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                try Task.checkCancellation()
                try ChatUpload.validate(items + added, for: support)
                items.append(contentsOf: added)
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? AttachmentError ?? .invalid).localizedDescription
            }
        }
    }
}

struct AttachmentPickers: ViewModifier {
    @Bindable var draft: ChatAttachmentDraft
    let toasts: ChatToasts
    @State private var photos: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $draft.showsPhotos, selection: $photos,
                          maxSelectionCount: max(1, draft.remaining), selectionBehavior: .ordered, matching: .images)
            .onChange(of: photos) { _, selected in
                guard !selected.isEmpty else { return }
                photos = []
                draft.importPhotos(selected)
            }
            .background { fileImporter }
            .fullScreenCover(isPresented: $draft.showsCamera) {
                CameraCapture { image in
                    draft.showsCamera = false
                    if let image { draft.importCamera(image) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: draft.error) { _, message in
                guard let message else { return }
                draft.error = nil
                toasts.show(.error("Couldn’t attach file", message: message))
            }
    }

    // SwiftUI validates the types even while the picker is closed. Keep only the
    // presenter conditional so loading capabilities never recreates the chat.
    @ViewBuilder private var fileImporter: some View {
        let types = draft.support.fileTypes
        if !types.isEmpty {
            Color.clear.frame(width: 0, height: 0)
                .fileImporter(isPresented: $draft.showsFiles, allowedContentTypes: types,
                              allowsMultipleSelection: true) { result in
                    switch result {
                    case let .success(urls): draft.importFiles(urls)
                    case let .failure(error):
                        if (error as? CocoaError)?.code != .userCancelled {
                            draft.error = AttachmentError.unavailable.localizedDescription
                        }
                    }
                }
        }
    }
}

private struct CameraCapture: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier]
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void
        init(finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }
}
