import Foundation
import UniformTypeIdentifiers

struct AttachmentSupport: Sendable, Equatable {
    let photos: Bool
    let pdf: Bool

    static let none = Self(photos: false, pdf: false)
    var isAvailable: Bool { photos || pdf }

    func accepts(_ kind: ChatAttachment.Kind) -> Bool {
        switch kind {
        case .image: photos
        case .pdf: pdf
        case .text: isAvailable
        }
    }

    var fileTypes: [UTType] {
        guard isAvailable else { return [] }
        var result: [UTType] = [.plainText, .json, .commaSeparatedText, .sourceCode]
        if let markdown = UTType(filenameExtension: "md") { result.append(markdown) }
        if photos { result.append(.image) }
        if pdf { result.append(.pdf) }
        return result
    }
}

extension ModelCapabilities {
    var attachments: AttachmentSupport {
        let inputs = Set((inputModalities ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        return AttachmentSupport(photos: inputs.contains("image"), pdf: inputs.contains("file") || inputs.contains("pdf"))
    }

    /// The official /models endpoint reports IDs only. Use a conservative list
    /// of chat models and dated snapshots, never guesses for arbitrary proxies.
    static func officialOpenAI(model: String) -> Self {
        let family = model.lowercased().replacing(/-\d{4}-\d{2}-\d{2}$/, with: "")
        let vision: Set<String> = [
            "gpt-4o", "gpt-4o-mini", "chatgpt-4o-latest", "gpt-4.1", "gpt-4.1-mini", "gpt-4.1-nano",
            "o1", "o3", "o4-mini", "gpt-5", "gpt-5-mini", "gpt-5-nano", "gpt-5-chat-latest",
            "gpt-5.1", "gpt-5.1-chat-latest", "gpt-5.2", "gpt-5.2-chat-latest", "gpt-5.3-chat-latest",
            "gpt-5.4", "gpt-5.4-mini", "gpt-5.4-nano", "gpt-5.5"
        ]
        return ModelCapabilities(inputModalities: vision.contains(family) ? ["image", "file", "text"] : ["text"])
    }
}
