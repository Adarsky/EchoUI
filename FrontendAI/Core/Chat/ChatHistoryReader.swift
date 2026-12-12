import Foundation
import SwiftData

struct ChatHistorySnapshot {
    let id: PersistentIdentifier
    let date: Date
    let messages: [ChatMessageModel]

    @MainActor
    func history(for botID: UUID, in context: ModelContext) throws -> ChatHistory {
        let savedID = id
        var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate {
            $0.persistentModelID == savedID && $0.botID == botID
        })
        descriptor.fetchLimit = 1
        guard let history = try context.fetch(descriptor).first, history.date == date else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        return history
    }
}

/// Created off the main actor. Only the freshly restored messages leave the reader.
@ModelActor
actor ChatHistoryReader {
    static func selectionKey(for botID: UUID) -> String {
        "lastOpenedChatHistory.\(botID.uuidString.lowercased())"
    }

    @MainActor
    static func remember(_ history: ChatHistory) {
        UserDefaults.standard.set(history.ensureHistoryID().uuidString, forKey: selectionKey(for: history.botID))
    }

    func load(botID: UUID, preferredID: PersistentIdentifier?, rememberedIdentifier: String?,
              greeting: String) throws -> sending ChatHistorySnapshot? {
        try Task.checkCancellation()
        let history: ChatHistory?
        if let preferredID {
            history = try firstHistory(matching: #Predicate {
                $0.persistentModelID == preferredID && $0.botID == botID
            })
            if history == nil {
                // A deleted selection is a load failure. A selection owned by another bot is inaccessible.
                let byID = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.persistentModelID == preferredID })
                guard try modelContext.fetchCount(byID) > 0 else {
                    throw CocoaError(.validationMissingMandatoryProperty)
                }
            }
        } else {
            history = try rememberedHistory(botID: botID, identifier: rememberedIdentifier) ?? firstHistory(
                matching: #Predicate { $0.botID == botID }, sortBy: [SortDescriptor(\.date, order: .reverse)]
            )
        }
        guard let history else { return nil }

        // Read each SwiftData index once, including when the relationship is out of order.
        var ordered = try history.messages.map { entity in
            try Task.checkCancellation()
            return (index: entity.index, entity: entity)
        }
        ordered.sort { $0.index < $1.index }
        let historyDate = history.date
        var messages: [ChatMessageModel] = []
        messages.reserveCapacity(ordered.count)
        for (offset, item) in ordered.enumerated() {
            try Task.checkCancellation()
            let message = Self.restore(item.entity, historyDate: historyDate, isFirst: offset == 0, greeting: greeting)
            if !message.isDiscardableEmptyAssistantPlaceholder { messages.append(message) }
        }
        return ChatHistorySnapshot(id: history.persistentModelID, date: historyDate, messages: messages)
    }

    private func firstHistory(matching predicate: Predicate<ChatHistory>,
                              sortBy: [SortDescriptor<ChatHistory>] = []) throws -> ChatHistory? {
        var descriptor = FetchDescriptor(predicate: predicate, sortBy: sortBy)
        descriptor.fetchLimit = 1
        descriptor.relationshipKeyPathsForPrefetching = [\.messages]
        return try modelContext.fetch(descriptor).first
    }

    private func rememberedHistory(botID: UUID, identifier: String?) throws -> ChatHistory? {
        guard let identifier, let id = UUID(uuidString: identifier) else { return nil }
        if let history = try firstHistory(matching: #Predicate { $0.botID == botID && $0.historyID == id }) {
            return history
        }
        // Earlier versions remembered the first message ID, not the history ID.
        return try firstHistory(matching: #Predicate {
            $0.botID == botID && $0.messages.contains { $0.id == id }
        })
    }

    private static func restore(_ entity: ChatMessageEntity, historyDate: Date,
                                isFirst: Bool, greeting: String) -> ChatMessageModel {
        let isUser = entity.isUser
        let text = entity.text
        let variants = entity.variants
        let formatVersion = entity.messageFormatVersion
        let failureData = entity.variantFailureData
        let isGreeting: Bool
        if let saved = entity.isGreeting {
            isGreeting = saved
        } else if isFirst && !isUser {
            let original = ChatStoredVariant.restore(texts: [variants?.first ?? text], formatVersion: formatVersion,
                                                     failureData: failureData, allowsLegacyEnvelope: true).first
            isGreeting = original?.failure == nil
                && CharacterTextFormatting.normalized(original?.content ?? "") == CharacterTextFormatting.normalized(greeting)
        } else {
            isGreeting = false
        }
        return ChatMessageModel(id: entity.id, content: text, isUser: isUser, timestamp: entity.timestamp ?? historyDate,
                                variants: variants, currentIndex: entity.currentVariantIndex ?? 0,
                                restorePersistedFailures: true, messageFormatVersion: formatVersion,
                                variantFailureData: failureData, isGreeting: isGreeting)
    }
}
