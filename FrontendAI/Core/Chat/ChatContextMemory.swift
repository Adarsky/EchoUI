import CryptoKit
import Foundation
import SwiftData

/// A checkpoint is a replaceable view of a prefix. The history remains authoritative.
struct ChatContextMemory: Codable, Equatable, Sendable {
    struct Checkpoint: Codable, Equatable, Sendable {
        let through: Int
        let signature: Data
        let text: String
        let model: String
        let date: Date

        func matches(_ messages: ArraySlice<ChatMessageModel>) -> Bool {
            guard through > 0, through <= messages.count, !text.isEmpty else { return false }
            return signature == ChatContextMemory.signature(messages.prefix(through))
        }
    }

    let scope: Data
    var modelOverride: String?
    var automatic = false
    var checkpoint: Checkpoint?
    var pinned: [UUID] = []

    func validCheckpoint(in messages: ArraySlice<ChatMessageModel>) -> Checkpoint? {
        guard let checkpoint, checkpoint.matches(messages) else { return nil }
        return checkpoint
    }

    mutating func removeCheckpoint() {
        checkpoint = nil
        pinned.removeAll()
    }

    // IDs alone miss edits and variant switches. Hash only what is visible to
    // the conversation, with explicit boundaries between variable-length fields.
    static func signature(_ messages: ArraySlice<ChatMessageModel>) -> Data {
        var hash = SHA256()
        for message in messages {
            let text = message.contentForConversation
            let flags = [message.isUser, message.isGreeting, text != nil].map { $0 ? UInt8(1) : 0 }
            hash.update(data: Data(message.id.uuidString.utf8))
            hash.update(data: Data(flags))
            if let text {
                hash.update(data: Data("\(text.utf8.count):".utf8))
                hash.update(data: Data(text.utf8))
            }
            hash.update(data: Data("\(message.attachments.count):".utf8))
            for file in message.attachments {
                hash.update(data: Data(file.id.uuidString.utf8))
            }
        }
        return Data(hash.finalize())
    }
}

extension ChatHistory {
    var contextMemory: ChatContextMemory? {
        guard let contextMemoryData else { return nil }
        return try? JSONDecoder().decode(ChatContextMemory.self, from: contextMemoryData)
    }

    func contextMemory(for scope: Data?) -> ChatContextMemory? {
        guard let scope, let memory = contextMemory, memory.scope == scope else { return nil }
        return memory
    }

    @MainActor
    func saveContextMemory(_ memory: ChatContextMemory) throws {
        guard !isDeleted, let context = modelContext else { throw ChatCompactionError.changed }
        let previous = contextMemoryData
        contextMemoryData = try JSONEncoder().encode(memory)
        do {
            try context.save()
        } catch {
            contextMemoryData = previous
            throw ChatCompactionError.saveFailed
        }
    }

    func invalidateEditedCheckpoint(in messages: [ChatMessageModel]) throws {
        guard var memory = contextMemory, let checkpoint = memory.checkpoint,
              !checkpoint.matches(messages[...]) else { return }
        memory.removeCheckpoint()
        contextMemoryData = try JSONEncoder().encode(memory)
    }
}

/// Numbered, visible text only. Never copy a file body, an unselected answer,
/// hidden reasoning or a failure string into a summary or a recalled passage.
struct ChatArchiveLine: Identifiable, Equatable, Sendable {
    let id: UUID
    let number: Int
    let isUser: Bool
    let text: String

    static func lines(_ messages: ArraySlice<ChatMessageModel>) -> [Self] {
        messages.indices.compactMap { index in
            let message = messages[index]
            guard !message.isGreeting, var text = message.contentForConversation else { return nil }
            if !message.attachments.isEmpty {
                let types = message.attachments.map { $0.kind.rawValue }.joined(separator: ", ")
                text += "\n[Attachments omitted: \(types)]"
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return Self(id: message.id, number: index + 1, isUser: message.isUser, text: text)
        }
    }

    var sourceLabel: String { "#\(number) \(isUser ? "user" : "assistant")" }
    var pinCost: Int { TokenUsageEstimator.estimatedTokenCount(for: quoted()) + 1 }

    func quoted(_ excerpt: String? = nil) -> String {
        let escaped = (try? JSONEncoder().encode(excerpt ?? text)) ?? Data()
        return "\(sourceLabel): " + String(decoding: escaped, as: UTF8.self)
    }
}
