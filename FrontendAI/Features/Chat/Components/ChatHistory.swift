import Foundation
import SwiftData

@Model
class ChatHistory {
    @Attribute
    var historyID: UUID?

    @Attribute
    var parentHistoryID: UUID?

    var branchedAt: Date?
    var branchPointMessageID: UUID?
    var storyTitle: String?
    var storyCover: Data?
    var scenarioPrompt: String?
    var contextMemoryData: Data?

    @Attribute
    var messages: [ChatMessageEntity]
    
    @Attribute
    var date: Date
    
    @Relationship
    var bot: BotModel
    
    @Attribute
    var botID: UUID
    
    @Attribute
    var personaID: UUID?
    
    @Attribute
    var hasPersonaOverride: Bool = false

    init(
        historyID: UUID = UUID(),
        parentHistoryID: UUID? = nil,
        branchedAt: Date? = nil,
        branchPointMessageID: UUID? = nil,
        messages: [ChatMessageEntity],
        date: Date = .now,
        bot: BotModel,
        personaID: UUID? = nil,
        hasPersonaOverride: Bool = false
    ) {
        self.historyID = historyID
        self.parentHistoryID = parentHistoryID
        self.branchedAt = branchedAt
        self.branchPointMessageID = branchPointMessageID
        self.messages = messages
        self.date = date
        self.bot = bot
        self.botID = bot.id
        self.personaID = personaID
        self.hasPersonaOverride = hasPersonaOverride
    }

    @discardableResult
    func ensureHistoryID() -> UUID {
        if let historyID {
            return historyID
        }

        let generatedID = UUID()
        historyID = generatedID
        return generatedID
    }

    var selectionIdentifier: String? {
        messages
            .min(by: { $0.index < $1.index })?
            .id
            .uuidString
            ?? historyID?.uuidString
    }

    func retainedBranchPointMessageID(in messageIDs: Set<UUID>) -> UUID? {
        guard let branchPointMessageID else { return nil }
        let orderedMessages = messages.sorted { $0.index < $1.index }
        guard let index = orderedMessages.firstIndex(where: { $0.id == branchPointMessageID }) else {
            return nil
        }
        return orderedMessages[...index].last(where: { messageIDs.contains($0.id) })?.id
    }
}

@Model
class ChatMessageEntity: Identifiable {
    var id: UUID
    var text: String
    var isUser: Bool
    var index: Int
    var timestamp: Date?
    var variants: [String]?
    var currentVariantIndex: Int?
    // Nil identifies older histories that predate explicit greeting metadata.
    var isGreeting: Bool?
    // Nil denotes the old text/envelope format. Version 2 keeps errors separate.
    var messageFormatVersion: Int?
    var variantFailureData: Data?
    var bookmarkedAt: Date?
    var bookmarkVariant: Int?
    var momentDesignData: Data?
    var attachmentIndex: Data?
    @Relationship(deleteRule: .cascade) var media: [ChatMediaBlob] = []

    init(
        id: UUID = UUID(),
        text: String,
        isUser: Bool,
        index: Int,
        timestamp: Date? = nil,
        variants: [String]? = nil,
        currentVariantIndex: Int? = nil,
        isGreeting: Bool? = nil,
        messageFormatVersion: Int? = nil,
        variantFailureData: Data? = nil
    ) {
        self.id = id
        self.text = text
        self.isUser = isUser
        self.index = index
        self.timestamp = timestamp
        self.variants = variants
        self.currentVariantIndex = currentVariantIndex
        self.isGreeting = isGreeting
        self.messageFormatVersion = messageFormatVersion
        self.variantFailureData = variantFailureData
    }

    func isGreetingMessage(matching greeting: String, isFirst: Bool? = nil) -> Bool {
        guard !isUser else { return false }
        if let isGreeting { return isGreeting }
        guard isFirst ?? (index == 0), let original = storedVariants.first, original.failure == nil else { return false }
        // Old stores treated /n as a newline even before lowercase letters.
        // Recreate that behavior only for matching, never when displaying or sending the text.
        func legacyText(_ text: String) -> String {
            CharacterTextFormatting.normalized(text.replacing("/n", with: "\n"))
        }
        return legacyText(original.content) == legacyText(greeting)
    }

    var displayText: String {
        let value = selectedStoredVariant.displayText
        if attachmentIndex != nil && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ChatAttachment.summary(attachments)
        }
        return value
    }

    var usageTexts: [String] {
        guard variants?.isEmpty == false else { return [selectedStoredVariant.content] }
        let alternatives = storedVariants.map(\.content)
        // Version 2 mirrors the selected variant in text. Older stores may keep it separately.
        if messageFormatVersion == ChatMessagePersistenceValues.currentFormatVersion { return alternatives }
        return [selectedStoredVariant.content] + alternatives
    }

    var storedVariants: [ChatStoredVariant] {
        ChatStoredVariant.restore(
            texts: variants?.isEmpty == false ? (variants ?? [text]) : [text],
            formatVersion: messageFormatVersion,
            failureData: variantFailureData,
            allowsLegacyEnvelope: !isUser
        )
    }

    var selectedStoredVariant: ChatStoredVariant {
        guard messageFormatVersion == ChatMessagePersistenceValues.currentFormatVersion else {
            return ChatStoredVariant.restore(texts: [text], formatVersion: messageFormatVersion,
                                             failureData: nil, allowsLegacyEnvelope: !isUser)[0]
        }
        guard variantFailureData != nil else { return ChatStoredVariant(content: text, failure: nil) }
        let values = storedVariants
        let index = min(max(0, currentVariantIndex ?? 0), values.count - 1)
        return ChatStoredVariant(content: text, failure: values[index].failure)
    }
}

enum ChatHistoryPersistence {
    @MainActor
    static func deleteAndSave(
        _ history: ChatHistory,
        context: ModelContext,
        saveContext: (ModelContext) throws -> Void = { try $0.save() }
    ) throws {
        let children = try survivingChildren(of: [history], context: context)
        let childStates = children.map { ($0, $0.parentHistoryID, $0.branchedAt, $0.branchPointMessageID) }
        let originalMessages = history.messages
        do {
            delete([history], detaching: children, context: context)
            try saveContext(context)
        } catch {
            context.rollback()
            // Registered relationships can remain cached after a failed save.
            history.messages = originalMessages
            for (child, parentID, branchedAt, branchPointID) in childStates {
                child.parentHistoryID = parentID
                child.branchedAt = branchedAt
                child.branchPointMessageID = branchPointID
            }
            throw error
        }
    }

    @MainActor
    static func createBranch(
        from parent: ChatHistory,
        throughMessageID messageID: UUID,
        context: ModelContext
    ) -> ChatHistory? {
        let orderedMessages = parent.messages.sorted { $0.index < $1.index }
        guard
            let selectedIndex = orderedMessages.firstIndex(where: { $0.id == messageID }),
            !orderedMessages[selectedIndex].isUser
        else {
            return nil
        }

        let copiedMessages = orderedMessages[...selectedIndex].enumerated().map { index, message in
            let copy = ChatMessageEntity(
                text: message.text,
                isUser: message.isUser,
                index: index,
                timestamp: message.timestamp,
                variants: message.variants,
                currentVariantIndex: message.currentVariantIndex,
                isGreeting: message.isGreeting,
                messageFormatVersion: message.messageFormatVersion,
                variantFailureData: message.variantFailureData
            )
            if let index = message.attachmentIndex {
                copy.attachmentIndex = index
                copy.media = message.media.map { ChatMediaBlob(messageID: copy.id, fileID: $0.fileID, bytes: $0.bytes) }
            }
            return copy
        }

        let date = Date.now
        let branch = ChatHistory(
            parentHistoryID: parent.ensureHistoryID(),
            branchedAt: date,
            branchPointMessageID: copiedMessages.last?.id,
            messages: copiedMessages,
            date: date,
            bot: parent.bot,
            personaID: parent.personaID,
            hasPersonaOverride: parent.hasPersonaOverride
        )
        branch.storyTitle = parent.storyTitle.map { "Branch · " + $0 }
        branch.storyCover = parent.storyCover
        branch.scenarioPrompt = parent.scenarioPrompt
        context.insert(branch)
        return branch
    }

    @MainActor
    static func replaceMessages(
        in history: ChatHistory,
        with messages: [ChatMessageEntity],
        context: ModelContext
    ) {
        let retainedObjects = Set(messages.map(ObjectIdentifier.init))
        let removedMessages = history.messages.filter {
            !retainedObjects.contains(ObjectIdentifier($0))
        }

        history.messages = messages
        for message in removedMessages {
            context.delete(message)
        }
    }

    @MainActor
    static func delete(_ histories: [ChatHistory], context: ModelContext) throws {
        let children = try survivingChildren(of: histories, context: context)
        delete(histories, detaching: children, context: context)
    }

    @MainActor
    private static func survivingChildren(of histories: [ChatHistory], context: ModelContext) throws -> [ChatHistory] {
        let parentIDs = Set(histories.compactMap(\.historyID))
        guard !parentIDs.isEmpty else { return [] }
        let removed = Set(histories.map(\.persistentModelID))
        let descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.parentHistoryID != nil })
        return try context.fetch(descriptor).filter { child in
            guard let parentID = child.parentHistoryID else { return false }
            return parentIDs.contains(parentID) && !removed.contains(child.persistentModelID)
        }
    }

    @MainActor
    private static func delete(_ histories: [ChatHistory], detaching children: [ChatHistory], context: ModelContext) {
        for child in children {
            child.parentHistoryID = nil
            child.branchedAt = nil
            child.branchPointMessageID = nil
        }
        for history in histories {
            let messages = history.messages
            context.delete(history)
            for message in messages {
                context.delete(message)
            }
        }
    }

    @MainActor
    static func deleteHistories(for botID: UUID, context: ModelContext) throws {
        let descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.botID == botID })
        try delete(context.fetch(descriptor), context: context)
    }

    @MainActor
    static func deleteAllHistoriesAndMessages(context: ModelContext) throws {
        for history in try context.fetch(FetchDescriptor<ChatHistory>()) {
            context.delete(history)
        }
        for message in try context.fetch(FetchDescriptor<ChatMessageEntity>()) {
            context.delete(message)
        }
    }
}
