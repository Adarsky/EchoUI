import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import UniformTypeIdentifiers

/// The timeline, search and gallery load this small index, never a base64 string.
struct ChatAttachment: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case image, pdf, text }
    let id: UUID
    let name: String
    let kind: Kind
    let byteCount: Int
    var scope: Data?

    var label: String { kind == .image ? "Photo" : name }

    static func summary(_ files: [Self]) -> String {
        if files.count == 1 { return files[0].label }
        return files.isEmpty ? "" : "\(files.count) attachments"
    }
}

struct ChatMediaReference: Hashable, Identifiable, Sendable {
    let messageID: UUID
    let file: ChatAttachment
    var id: UUID { file.id }
}

struct ChatUpload: Identifiable, Sendable {
    static let maximumCount = 4
    static let maximumBytes = 12 * 1_024 * 1_024
    static let maximumFileBytes = 8 * 1_024 * 1_024
    static let maximumTextBytes = 256 * 1_024
    private(set) var file: ChatAttachment
    let data: Data
    var id: UUID { file.id }

    init(name: String, kind: ChatAttachment.Kind, data: Data) throws {
        try Self.validate(data, kind: kind)
        let cleanName = name.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
        guard !cleanName.isEmpty else { throw AttachmentError.invalid }
        self.file = ChatAttachment(id: UUID(), name: String(cleanName.prefix(190)), kind: kind, byteCount: data.count)
        self.data = data
    }

    private static func validate(_ data: Data, kind: ChatAttachment.Kind) throws {
        guard !data.isEmpty else { throw AttachmentError.invalid }
        guard data.count <= Self.maximumFileBytes else { throw AttachmentError.size }
        switch kind {
        case .image:
            guard data.starts(with: [0xff, 0xd8]),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  CGImageSourceGetStatus(source) == .statusComplete else { throw AttachmentError.invalid }
        case .pdf:
            guard data.starts(with: Data("%PDF-".utf8)), let provider = CGDataProvider(data: data as CFData),
                  let pdf = CGPDFDocument(provider), pdf.isUnlocked, pdf.numberOfPages > 0 else {
                throw AttachmentError.invalid
            }
        case .text:
            guard data.count <= Self.maximumTextBytes else { throw AttachmentError.textSize }
            guard !data.contains(0), String(data: data, encoding: .utf8) != nil else { throw AttachmentError.invalid }
        }
    }

    init(file: ChatAttachment, storedBytes: Data) throws {
        guard file.byteCount == storedBytes.count, file.byteCount <= Self.maximumFileBytes else {
            throw AttachmentError.unavailable
        }
        try Self.validate(storedBytes, kind: file.kind)
        self.file = file
        data = storedBytes
    }

    func bound(to scope: Data?) -> Self {
        var copy = self
        copy.file.scope = scope
        return copy
    }

    static func validate(_ items: [Self], for support: AttachmentSupport) throws {
        guard items.count <= maximumCount, items.reduce(0, { $0 + $1.data.count }) <= maximumBytes
        else { throw AttachmentError.totalSize }
        guard items.allSatisfy({ support.accepts($0.file.kind) }) else { throw AttachmentError.unsupported }
    }

    static func photo(_ bytes: Data) throws -> Self {
        guard bytes.count <= PhotoPreparation.sourceLimit else { throw AttachmentError.size }
        let jpeg = try PhotoPreparation.jpeg(bytes, longestSide: 2048)
        return try Self(name: "Photo.jpg", kind: .image, data: jpeg)
    }

    static func read(url: URL, support: AttachmentSupport) throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.contentTypeKey, .isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let type = values.contentType ?? UTType(filenameExtension: url.pathExtension),
              support.fileTypes.contains(where: { type.conforms(to: $0) }) else { throw AttachmentError.unsupported }
        let image = type.conforms(to: .image)
        let limit = image ? PhotoPreparation.sourceLimit : maximumFileBytes
        guard (values.fileSize ?? 0) <= limit else { throw AttachmentError.size }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else { throw AttachmentError.size }
        if image { return try photo(data) }
        return try Self(name: url.lastPathComponent, kind: type.conforms(to: .pdf) ? .pdf : .text, data: data)
    }
}

enum AttachmentError: LocalizedError {
    case unavailable, invalid, size, totalSize, unsupported, textSize, camera, differentServer
    var errorDescription: String? {
        switch self {
        case .differentServer: "This attachment belongs to a different server. Switch back or attach it again in a new message."
        case .unavailable: "The attachment could not be opened. Please choose the file again."
        case .invalid: "Use a readable photo, PDF or UTF-8 text file."
        case .size: "Choose a photo under 40 MB or a document under 8 MB."
        case .totalSize: "Attach up to four items and 12 MB in one message."
        case .unsupported: "The selected model can’t use this attachment. Choose a compatible model or remove the file."
        case .textSize: "Choose a UTF-8 text file under 256 KB."
        case .camera: "The camera isn’t available. Check camera access in Settings or choose an existing photo."
        }
    }
}

/// Keep bytes in the database, on separate rows from text. The existing SQLite
/// snapshot and encrypted full backup then include the files without sidecars.
@Model
final class ChatMediaBlob {
    var messageID: UUID
    var fileID: UUID
    var bytes: Data

    init(messageID: UUID, fileID: UUID, bytes: Data) {
        self.messageID = messageID
        self.fileID = fileID
        self.bytes = bytes
    }
}

extension ChatMessageEntity {
    var attachments: [ChatAttachment] {
        guard let attachmentIndex, isUser,
              let files = try? JSONDecoder().decode([ChatAttachment].self, from: attachmentIndex),
              files.count <= ChatUpload.maximumCount,
              files.allSatisfy({ $0.byteCount > 0 && $0.byteCount <= ChatUpload.maximumFileBytes }) else { return [] }
        return files
    }

    func attach(_ uploads: [ChatUpload]) throws {
        guard isUser, !uploads.isEmpty, attachmentIndex == nil else { throw AttachmentError.invalid }
        try ChatUpload.validate(uploads, for: .init(photos: true, pdf: true))
        attachmentIndex = try JSONEncoder().encode(uploads.map(\.file))
        media = uploads.map { ChatMediaBlob(messageID: id, fileID: $0.id, bytes: $0.data) }
    }
}

@ModelActor
actor ChatMediaReader {
    /// Include recent uploads, newest turns first. Earlier media never evicts
    /// the current input or makes a text conversation unusable after switching models.
    func prepare(_ payload: [ChatPayloadMessage], support: AttachmentSupport, scope: Data? = nil) throws -> [ChatPayloadMessage] {
        var remaining = ChatUpload.maximumBytes
        var slots = ChatUpload.maximumCount
        var messages = payload
        for i in payload.indices.reversed() where !payload[i].references.isEmpty {
            try Task.checkCancellation()
            let message = payload[i]
            let files = message.references
            do {
                guard files.allSatisfy({ $0.file.scope == scope }) else { throw AttachmentError.differentServer }
                guard files.allSatisfy({ support.accepts($0.file.kind) }) else { throw AttachmentError.unsupported }
                let size = files.reduce(0) { $0 + $1.file.byteCount }
                guard files.count <= slots, size <= remaining else { throw AttachmentError.totalSize }
                messages[i].uploads = try files.map(read)
                messages[i].references = []
                remaining -= size
                slots -= files.count
            } catch is AttachmentError where i != payload.indices.last {
                let note = "[Previous attachment omitted]"
                messages[i] = ChatPayloadMessage(role: "user", content: message.content.isEmpty ? note : message.content + "\n" + note)
            }
        }
        return messages
    }

    func read(_ reference: ChatMediaReference) throws -> ChatUpload {
        try Task.checkCancellation()
        let mid = reference.messageID
        let fid = reference.file.id
        var descriptor = FetchDescriptor<ChatMediaBlob>(predicate: #Predicate {
            $0.messageID == mid && $0.fileID == fid
        })
        descriptor.fetchLimit = 1
        guard let blob = try modelContext.fetch(descriptor).first else { throw AttachmentError.unavailable }
        return try ChatUpload(file: reference.file, storedBytes: blob.bytes)
    }
}
