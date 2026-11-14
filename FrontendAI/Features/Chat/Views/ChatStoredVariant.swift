import Foundation

struct ChatStoredVariant: Equatable, Sendable, Codable {
    let content: String
    let failure: ChatReplyFailure?

    var displayText: String {
        guard let failure else { return content }
        let visibleContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return visibleContent.isEmpty ? failure.title : "\(visibleContent) — \(failure.title)"
    }

    static func restore(
        texts: [String],
        formatVersion: Int?,
        failureData: Data?,
        allowsLegacyEnvelope: Bool
    ) -> [ChatStoredVariant] {
        if formatVersion == ChatMessagePersistenceValues.currentFormatVersion {
            let failures = failureData.flatMap {
                try? JSONDecoder().decode([ChatReplyFailure?].self, from: $0)
            } ?? []
            return texts.enumerated().map { index, text in
                ChatStoredVariant(content: text, failure: failures.indices.contains(index) ? failures[index] : nil)
            }
        }
        return texts.map { text in
            // Old plain "Error:" text is ambiguous. Preserve it verbatim instead
            // of guessing whether a person or the app wrote the message.
            if allowsLegacyEnvelope, formatVersion == nil || formatVersion == 1,
               let legacy = decodedLegacyEnvelope(from: text) {
                return legacy
            }
            return ChatStoredVariant(content: text, failure: nil)
        }
    }

    private static func decodedLegacyEnvelope(from value: String) -> ChatStoredVariant? {
        let prefix = "frontendai-internal://reply-failure/v1/"
        guard value.hasPrefix(prefix),
              let data = Data(base64Encoded: String(value.dropFirst(prefix.count))),
              let decoded = try? JSONDecoder().decode(ChatStoredVariant.self, from: data),
              decoded.failure != nil else { return nil }
        return decoded
    }
}
