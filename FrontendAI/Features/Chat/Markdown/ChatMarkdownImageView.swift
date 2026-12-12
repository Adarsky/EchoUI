import SwiftUI

struct ChatMarkdownImageView: View {
    let url: URL
    let alternative: String
    @Environment(\.chatClipboard) private var clipboard
    @State private var image: UIImage?
    @State private var request: LoadRequest?
    @State private var isLoading = false
    @State private var didFail = false

    private struct LoadRequest: Equatable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 320)
                    .accessibilityLabel(alternative.isEmpty ? "Image" : alternative)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if !alternative.isEmpty { Text(alternative) }
                    if ChatMarkdownImageURLPolicy.allows(url) {
                        Button {
                            request = LoadRequest(url: url)
                        } label: {
                            Label(
                                isLoading ? "Loading image…" : "\(didFail ? "Retry image" : "Load image") from \(url.host ?? "website")",
                                systemImage: "photo"
                            )
                        }
                        .disabled(isLoading)
                        .accessibilityIdentifier("chat.image.load")
                        if isLoading {
                            Button("Cancel image") {
                                request = nil
                                isLoading = false
                            }
                        }
                    }
                    if didFail {
                        Text("The image could not be loaded.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Link("Open image link", destination: url)
                }
                .contextMenu {
                    Text(url.absoluteString)
                    Button("Copy", systemImage: "doc.on.doc") {
                        clipboard.copy(url.absoluteString)
                    }
                }
            }
        }
        .task(id: url) {
            await restoreCachedImage()
        }
        .task(id: request) {
            guard let request, request.url == url else { return }
            await loadImage(for: request)
        }
        .onChange(of: url) { _, _ in
            request = nil
            image = nil
            didFail = false
            isLoading = false
        }
    }

    private func restoreCachedImage() async {
        let cached = await ChatMarkdownImageLoader.shared.cachedImage(at: url)
        guard !Task.isCancelled, image == nil, request == nil, let cached else { return }
        image = cached
    }

    private func loadImage(for request: LoadRequest) async {
        isLoading = true
        didFail = false
        let loaded = try? await ChatMarkdownImageLoader.shared.image(at: request.url)
        guard !Task.isCancelled, self.request == request else { return }
        isLoading = false
        didFail = loaded == nil
        image = loaded
    }
}
