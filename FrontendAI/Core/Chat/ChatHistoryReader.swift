import Foundation
import SwiftData

struct ChatHistorySnapshot: Sendable {
    let id: PersistentIdentifier
    let messages: [ChatHistoryMessageSnapshot]
}

struct ChatHistoryMessageSnapshot: Sendable {
    let id: UUID
    let text: String
    let isUser: Bool
    let timestamp: Date
    let variants: [String]?
    let currentIndex: Int
    let isGreeting: Bool?
    let messageFormatVersion: Int?
    let variantFailureData: Data?

    init(_ entity: ChatMessageEntity, historyDate: Date) {
        id = entity.id
        text = entity.text
        isUser = entity.isUser
        timestamp = entity.timestamp ?? historyDate
        variants = entity.variants
        currentIndex = entity.currentVariantIndex ?? 0
        isGreeting = entity.isGreeting
        messageFormatVersion = entity.messageFormatVersion
        variantFailureData = entity.variantFailureData
    }

    @MainActor
    func makeMessage(greeting: String, index: Int) -> ChatMessageModel {
        let original = ChatStoredVariant.restore(texts: [variants?.first ?? text], formatVersion: messageFormatVersion,
                                                failureData: variantFailureData, allowsLegacyEnvelope: !isUser).first
        let greetingMatch = !isUser && (isGreeting ?? (index == 0 && original?.failure == nil &&
            CharacterTextFormatting.normalized(original?.content ?? "") == CharacterTextFormatting.normalized(greeting)))
        return ChatMessageModel(id: id, content: text, isUser: isUser, timestamp: timestamp, variants: variants,
                                currentIndex: currentIndex, restorePersistedFailures: true,
                                messageFormatVersion: messageFormatVersion, variantFailureData: variantFailureData,
                                isGreeting: greetingMatch)
    }
}

/// Created off the main actor, so database reads and sorting use a separate context.
@ModelActor
actor ChatHistoryReader {
    func load(botID: UUID, preferredID: PersistentIdentifier?, rememberedIdentifier: String?) throws -> ChatHistorySnapshot? {
        try Task.checkCancellation()
        let history: ChatHistory?
        if let preferredID {
            var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.persistentModelID == preferredID })
            descriptor.fetchLimit = 1
            guard let selected = try modelContext.fetch(descriptor).first else {
                throw CocoaError(.validationMissingMandatoryProperty)
            }
            history = selected
        } else {
            history = try rememberedHistory(botID: botID, identifier: rememberedIdentifier) ?? latestHistory(botID: botID)
        }
        guard let history, history.botID == botID else { return nil }
        let ordered = history.messages.sorted { $0.index < $1.index }
        var messages: [ChatHistoryMessageSnapshot] = []
        messages.reserveCapacity(ordered.count)
        for message in ordered {
            try Task.checkCancellation()
            messages.append(ChatHistoryMessageSnapshot(message, historyDate: history.date))
        }
        return ChatHistorySnapshot(id: history.persistentModelID, messages: messages)
    }

    private func latestHistory(botID: UUID) throws -> ChatHistory? {
        var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.botID == botID },
                                                      sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func rememberedHistory(botID: UUID, identifier: String?) throws -> ChatHistory? {
        guard let identifier, let id = UUID(uuidString: identifier) else { return nil }
        var byHistoryID = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.botID == botID && $0.historyID == id })
        byHistoryID.fetchLimit = 1
        if let history = try modelContext.fetch(byHistoryID).first { return history }
        // Earlier versions remembered the first message ID, not the history ID.
        var byMessageID = FetchDescriptor<ChatHistory>(predicate: #Predicate {
            $0.botID == botID && $0.messages.contains { $0.id == id }
        })
        byMessageID.fetchLimit = 1
        return try modelContext.fetch(byMessageID).first
    }
}
