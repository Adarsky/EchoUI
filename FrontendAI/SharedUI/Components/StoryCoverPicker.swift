import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum PhotoPreparation {
    static let sourceLimit = 40 * 1_024 * 1_024

    /// Downsample before decoding full-resolution photos. Only pixels go into the
    /// new JPEG, never the source file's GPS, camera or other EXIF metadata.
    static func jpeg(_ data: Data, longestSide: Int, quality: Double = 0.85) throws -> Data {
        guard data.count <= sourceLimit,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = thumbnail(source, longestSide: longestSide) else { throw CocoaError(.fileReadCorruptFile) }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return output as Data
    }

    static func thumbnail(_ source: CGImageSource, longestSide: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide
        ] as CFDictionary)
    }
}

struct StoryCover: View {
    let data: Data?
    var height: CGFloat = 54

    var body: some View {
        Color.secondary.opacity(0.13)
            .frame(width: height * 1.32, height: height)
            .overlay {
                if let data, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "book.closed.fill").foregroundStyle(.secondary)
                }
            }
            .clipShape(.rect(cornerRadius: height * 0.21))
            .accessibilityHidden(true)
    }
}

struct StoryCoverPicker: View {
    @Binding var data: Data?
    @Binding var loading: Bool
    var title = "Choose Cover"
    @State private var selection: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        PhotosPicker(selection: $selection, matching: .images) {
            HStack(spacing: 12) {
                StoryCover(data: data)
                Text(title)
                Spacer()
                if loading { ProgressView() }
            }
            .contentShape(.rect)
        }
        .disabled(loading)
        .onChange(of: selection) { _, value in loading = value != nil }
        .task(id: selection) {
            guard let selection else { return }
            defer {
                if !Task.isCancelled {
                    self.selection = nil
                    loading = false
                }
            }
            do {
                guard let input = try await selection.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadUnknown)
                }
                let cover = try await Task.detached(priority: .userInitiated) {
                    try PhotoPreparation.jpeg(input, longestSide: 1280)
                }.value
                try Task.checkCancellation()
                data = cover
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .alert("Couldn’t Load Photo", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Choose a different image under 40 MB.") }

        if data != nil {
            Button("Remove Photo", systemImage: "trash", role: .destructive) { data = nil }
                .disabled(loading)
        }
    }
}
