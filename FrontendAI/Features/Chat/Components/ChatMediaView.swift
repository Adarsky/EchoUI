import ImageIO
import PDFKit
import SwiftData
import SwiftUI

struct SharedPhotosSection: View {
    let history: ChatHistory
    @State private var selected: ChatMediaReference?

    var body: some View {
        let photos = history.messages.sorted { $0.index > $1.index }.flatMap { message in
            message.attachments.filter { $0.kind == .image }.map { ChatMediaReference(messageID: message.id, file: $0) }
        }
        if !photos.isEmpty {
            Section {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 7) {
                        ForEach(photos) { photo in
                            Button { selected = photo } label: {
                                ChatThumbnail(reference: photo, longestSide: 240)
                                    .frame(width: 76, height: 76)
                                    .clipShape(.rect(cornerRadius: 13))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("View photo")
                            .accessibilityIdentifier("profile.photo.\(photo.id)")
                        }
                    }
                    .padding(9)
                }
                .scrollIndicators(.hidden)
                .listRowInsets(EdgeInsets())
                .fullScreenCover(item: $selected) { photo in
                    ChatMediaViewer(items: photos, initial: photo)
                }
            } header: {
                HStack { Text("Photos in This Chat"); Spacer(); Text(photos.count.formatted()) }
            }
        }
    }
}

struct MessageDocuments: View {
    let files: [ChatMediaReference]
    @State private var selected: ChatMediaReference?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(files) { file in
                Button { selected = file } label: {
                    HStack(spacing: 10) {
                        Image(systemName: file.file.kind == .pdf ? "doc.richtext.fill" : "doc.text.fill")
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.file.name).font(.subheadline.weight(.semibold))
                                .lineLimit(2).truncationMode(.middle)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(file.file.byteCount), countStyle: .file))
                                .font(.caption).opacity(0.82)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View \(file.file.label)")
                .accessibilityIdentifier("message.file.\(file.id)")
            }
        }
        .frame(maxWidth: 250, alignment: .leading)
        .fullScreenCover(item: $selected) { file in
            ChatMediaViewer(items: files, initial: file)
        }
    }
}

/// Drafts stay in memory until the user actually sends the message.
private enum MediaItem: Identifiable, Sendable {
    case stored(ChatMediaReference)
    case draft(ChatUpload)

    var file: ChatAttachment {
        switch self {
        case .stored(let reference): reference.file
        case .draft(let upload): upload.file
        }
    }

    var id: UUID { file.id }

    @concurrent
    func bytes(in container: ModelContainer) async throws -> Data {
        try Task.checkCancellation()
        switch self {
        case .stored(let reference):
            return try await ChatMediaReader(modelContainer: container).read(reference).data
        case .draft(let upload):
            return upload.data
        }
    }

    @concurrent
    func thumbnail(in container: ModelContainer, longestSide: Int) async throws -> CGImage {
        let data = try await bytes(in: container)
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = PhotoPreparation.thumbnail(source, longestSide: longestSide) else {
            throw AttachmentError.invalid
        }
        return image
    }
}

struct ChatThumbnail: View {
    private let item: MediaItem
    let longestSide: Int
    @Environment(\.modelContext) private var context
    @State private var thumbnail: CGImage?
    @State private var failed = false

    init(reference: ChatMediaReference, longestSide: Int) {
        item = .stored(reference)
        self.longestSide = longestSide
    }

    init(upload: ChatUpload, longestSide: Int) {
        item = .draft(upload)
        self.longestSide = longestSide
    }

    var body: some View {
        Color.secondary.opacity(0.14)
            .overlay {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "photo.badge.exclamationmark")
                } else {
                    ProgressView()
                }
            }
            .clipped()
            .task(id: item.id) {
                guard thumbnail == nil else { return }
                let result = try? await item.thumbnail(in: context.container, longestSide: longestSide)
                guard !Task.isCancelled else { return }
                thumbnail = result
                failed = thumbnail == nil
            }
    }
}

struct ChatMediaViewer: View {
    private let items: [MediaItem]
    let onPageChange: (UUID) -> Void
    @State private var selected: UUID
    @Environment(\.dismiss) private var dismiss

    init(items: [ChatMediaReference], initial: ChatMediaReference, onPageChange: @escaping (UUID) -> Void = { _ in }) {
        self.items = items.map(MediaItem.stored)
        self.onPageChange = onPageChange
        _selected = State(initialValue: initial.id)
    }

    init(uploads: [ChatUpload], initial: ChatUpload) {
        items = uploads.map(MediaItem.draft)
        onPageChange = { _ in }
        _selected = State(initialValue: initial.id)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $selected) {
                ForEach(items) { file in
                    MediaPage(item: file, active: selected == file.id)
                        .tag(file.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onChange(of: selected) { _, page in onPageChange(page) }
            .background(Color(.systemBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if items.count > 1, let file = items.first(where: { $0.id == selected })?.file, file.kind != .image {
                    ToolbarItem(placement: .subtitle) { Text(file.name).lineLimit(1).truncationMode(.middle) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("media.close")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var title: String {
        guard let i = items.firstIndex(where: { $0.id == selected }) else { return "" }
        return items.count > 1 ? "\(i + 1) of \(items.count)" : items[i].file.label
    }
}

private struct MediaPage: View {
    let item: MediaItem
    let active: Bool
    @Environment(\.modelContext) private var context
    @State private var storedData: Data?
    @State private var failed = false

    // Let the pager render the next draft image during the swipe. Only saved
    // attachments need an asynchronous fetch on becoming the active page.
    private var data: Data? {
        switch item {
        case .draft(let upload): upload.data
        case .stored: storedData
        }
    }

    var body: some View {
        Group {
            if let data {
                switch item.file.kind {
                case .image:
                    ZoomablePhoto(data: data)
                case .pdf:
                    PDFPreview(data: data)
                case .text:
                    ScrollView {
                        Text(verbatim: String(decoding: data, as: UTF8.self))
                            .font(.system(.subheadline, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
                    }
                }
            } else if failed {
                ContentUnavailableView("Attachment Unavailable", systemImage: "doc.badge.ellipsis")
            } else { ProgressView() }
        }
        .accessibilityIdentifier("media.page.\(item.id)")
        .task(id: active) {
            guard case .stored = item else { return }
            guard active else { storedData = nil; return }
            let result = try? await item.bytes(in: context.container)
            guard !Task.isCancelled else { return }
            storedData = result
            failed = result == nil
        }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

private struct ZoomablePhoto: UIViewRepresentable {
    let data: Data

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let imageView = UIImageView()
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    }

    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.delegate = context.coordinator
        view.maximumZoomScale = 6
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        let image = context.coordinator.imageView
        image.image = UIImage(data: data)
        image.contentMode = .scaleAspectFit
        image.accessibilityLabel = "Photo"
        image.isAccessibilityElement = true
        image.frame = view.bounds
        image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(image)
        return view
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {}
}
