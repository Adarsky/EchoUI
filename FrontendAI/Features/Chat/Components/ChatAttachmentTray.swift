import SwiftUI

struct ChatAttachmentButton: View {
    let draft: ChatAttachmentDraft
    @Environment(\.scenePhase) private var scenePhase
    @State private var source = AttachmentMenuSource()

    var body: some View {
        Button {
            if let frame = source.frameInWindow { draft.openMenu(from: frame) }
        } label: {
            Self.glyph
                .opacity(draft.menuSource == nil ? 1 : 0)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!draft.canAttach)
        .accessibilityLabel("Add attachment")
        .accessibilityIdentifier("chat.attach")
        .background { source.allowsHitTesting(false).accessibilityHidden(true) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { draft.cancelMenu() }
        }
        .onDisappear { draft.cancelMenu() }
    }

    static var glyph: some View {
        Image(systemName: "plus")
            .font(.system(size: 21, weight: .regular))
            .foregroundStyle(.primary)
    }
}

// The composer has a separate hosting controller. Read the actual window
// position at tap time, even if only its parent moved with the keyboard.
private struct AttachmentMenuSource: UIViewRepresentable {
    private final class Anchor { weak var view: UIView? }
    private let anchor = Anchor()

    var frameInWindow: CGRect? {
        guard let view = anchor.view, let window = view.window else { return nil }
        return view.convert(view.bounds, to: window)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        anchor.view = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct ChatAttachmentTray: View {
    let draft: ChatAttachmentDraft
    let height: CGFloat
    @FocusState.Binding var inputFocused: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var preview: ChatUpload?
    @State private var restoreFocus = false
    private let spacing: CGFloat = 12
    private let fileNameWidth: CGFloat = 125
    private var photoSide: CGFloat { height - 16 }

    static func height(for draft: ChatAttachmentDraft?, compact: Bool) -> CGFloat {
        guard let draft, draft.hasTray else { return 0 }
        if compact { return 90 }
        if draft.items.contains(where: { $0.file.kind == .image }) || (draft.loading && draft.support.photos) {
            return 112
        }
        return 78
    }

    // Leave room for the editor and show a sliver of the next item when scrolling.
    private var inlineWidth: CGFloat {
        let documentWidth = spacing + fileNameWidth + 44
        let content = draft.items.reduce(spacing) { width, upload in
            width + (upload.file.kind == .image ? photoSide : documentWidth) + spacing
        }
        return min(240, content + (draft.loading ? 56 : 0))
    }

    private var photos: [ChatUpload] { draft.items.filter { $0.file.kind == .image } }

    private func photoPosition(_ upload: ChatUpload) -> String {
        let images = photos
        guard images.count > 1, let index = images.firstIndex(where: { $0.id == upload.id }) else { return "" }
        return "\(index + 1) of \(images.count)"
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(draft.items) { upload in
                    if upload.file.kind == .image {
                        photo(upload)
                    } else {
                        document(upload)
                            .padding(.trailing, spacing)
                    }
                }
                if draft.loading { ProgressView().frame(width: 56, height: 56) }
            }
            .padding(.leading, spacing)
        }
        .scrollIndicators(.hidden)
        .frame(width: verticalSizeClass == .compact ? inlineWidth : nil, height: height)
        .accessibilityIdentifier("chat.attachments")
        .fullScreenCover(item: $preview, onDismiss: {
            if restoreFocus { inputFocused = true }
        }) { upload in
            ChatMediaViewer(uploads: photos, initial: upload)
        }
    }

    private func photo(_ upload: ChatUpload) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack(alignment: .topTrailing) {
            Button {
                restoreFocus = inputFocused
                preview = upload
            } label: {
                ChatThumbnail(upload: upload, longestSide: 480)
                    .frame(width: photoSide, height: photoSide)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Preview photo")
            .accessibilityValue(photoPosition(upload))
            .accessibilityIdentifier("chat.attachment.preview")
            .padding([.top, .trailing], 10)

            // Center the remove target on the cross, clear of the photo's center.
            removeButton(for: upload)
        }
        .padding(.trailing, 2)
        .padding(.bottom, 6)
    }

    private func document(_ upload: ChatUpload) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(upload.file.name)
                    .font(.footnote.weight(.semibold))
                    .truncationMode(.middle)
                HStack(spacing: 4) {
                    Image(systemName: upload.file.kind == .pdf ? "doc.richtext" : "doc.text")
                    Text(upload.file.byteCount.formatted(.byteCount(style: .file)))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: fileNameWidth, alignment: .leading)
            .padding(.leading, spacing)
            removeButton(for: upload)
        }
        .frame(height: 56)
        .background(.quaternary, in: .rect(cornerRadius: 13))
    }

    private func removeButton(for upload: ChatUpload) -> some View {
        Button { draft.items.removeAll { $0.id == upload.id } } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: upload.file.kind == .image ? 22 : 19, weight: .medium))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .black.opacity(0.74))
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(upload.file.label)")
        .accessibilityValue(photoPosition(upload))
        .accessibilityIdentifier("chat.attachment.remove")
    }
}
