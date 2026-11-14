import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct ChatPersistenceSecurityTests {
    @Test(arguments: [false, true])
    func literalTextSurvivesSavingAndReopening(isUser: Bool) throws {
        let payload = ChatStoredVariant(content: "Do not replace my text", failure: .init(kind: .unknown, message: "Synthetic error"))
        let envelope = "frontendai-internal://reply-failure/v1/" + (try JSONEncoder().encode(payload)).base64EncodedString()
        for original in ["Error: example compiler output", "An example ⚠️ Error: timeout", envelope] {
            let model = ChatMessageModel(content: original, isUser: isUser)
            #expect(model.content == original)
            #expect(model.failure == nil)
            let saved = try #require(model.persistenceValues(includeVariants: !isUser))
            let restored = ChatMessageModel(content: saved.text, isUser: isUser, variants: saved.variants,
                                            currentIndex: saved.currentVariantIndex ?? 0, restorePersistedFailures: true,
                                            messageFormatVersion: saved.messageFormatVersion, variantFailureData: saved.variantFailureData)
            #expect(restored.content == original)
            #expect(restored.failure == nil)
        }
    }

    @Test
    func explicitLegacyFailureMigratesToSeparateMetadata() throws {
        let failure = ChatReplyFailure(kind: .timedOut, message: "Timed out")
        let legacy = "frontendai-internal://reply-failure/v1/" + (try JSONEncoder().encode(ChatStoredVariant(content: "Partial", failure: failure))).base64EncodedString()
        let restored = ChatMessageModel(content: legacy, isUser: false, restorePersistedFailures: true)
        #expect(restored.content == "Partial")
        #expect(restored.failure == failure)
        let saved = try #require(restored.persistenceValues(includeVariants: true))
        #expect(saved.text == "Partial")
        #expect(saved.messageFormatVersion == 2)
        #expect(saved.variantFailureData != nil)
    }

    @Test
    func legacyEnvelopeWithoutFailureRemainsLiteralText() throws {
        let versions: [Int?] = [nil, 1]
        for payload in [#"{"content":"replacement"}"#, #"{"content":"replacement","failure":null}"#] {
            let original = "frontendai-internal://reply-failure/v1/" + Data(payload.utf8).base64EncodedString()
            for version in versions {
                let restored = ChatMessageModel(content: original, isUser: false, restorePersistedFailures: true,
                                                messageFormatVersion: version)
                #expect(restored.content == original)
                #expect(restored.failure == nil)
                let saved = try #require(restored.persistenceValues(includeVariants: true))
                #expect(saved.text == original)
                #expect(saved.messageFormatVersion == 2)
            }
        }
    }

    @Test
    func editCannotReplaceAnActiveStreamingVariant() {
        let message = ChatMessageModel(content: "Original", isUser: false)
        message.setStreaming(true)
        message.replaceCurrentVariant(with: "Edited")
        message.appendChunk(" suffix", to: 0)
        #expect(message.content == "Original suffix")
        message.finishStreaming()
        message.replaceCurrentVariant(with: "Edited")
        #expect(message.content == "Edited")
    }

    @Test
    func metadataSurvivesDatabaseReloadAndBranching() throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let container = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let bot = BotModel(name: "Test", subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "")
        context.insert(bot)
        let message = ChatMessageModel(content: "Error: legitimate answer", isUser: false)
        message.addNewVariant()
        let failure = ChatReplyFailure(kind: .offline, message: "Offline")
        message.setFailure(failure)
        let history = try #require(try ChatHistoryWriter.save(messages: [message], history: nil, bot: bot,
                                                             personaID: nil, hasPersonaOverride: false, context: context))
        let branch = try #require(ChatHistoryPersistence.createBranch(from: history, throughMessageID: message.id, context: context))
        try context.save()
        let branchID = branch.historyID
        let reloaded = try #require(try ModelContext(container).fetch(FetchDescriptor<ChatHistory>()).first { $0.historyID == branchID })
        let entity = try #require(reloaded.messages.first)
        #expect(entity.storedVariants.first?.content == "Error: legitimate answer")
        #expect(entity.storedVariants.first?.failure == nil)
        #expect(entity.selectedStoredVariant.failure == failure)
        #expect(entity.messageFormatVersion == 2)
    }

    @Test
    func failedHistoryDeletionRestoresParentChildrenAndMessages() throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let container = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let bot = BotModel(name: "Test", subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "")
        context.insert(bot)
        let message = ChatMessageEntity(text: "Keep this", isUser: false, index: 0)
        let parent = ChatHistory(messages: [message], bot: bot)
        context.insert(parent)
        let child = try #require(ChatHistoryPersistence.createBranch(from: parent, throughMessageID: message.id, context: context))
        try context.save()
        let parentID = parent.historyID
        #expect(throws: CocoaError.self) {
            try ChatHistoryPersistence.deleteAndSave(parent, context: context, saveContext: { _ in
                throw CocoaError(.fileWriteOutOfSpace)
            })
        }
        #expect(parent.messages.map(\.text) == ["Keep this"])
        #expect(child.parentHistoryID == parentID)
        try context.save()
        let reloaded = ModelContext(container)
        #expect(try reloaded.fetchCount(FetchDescriptor<ChatHistory>()) == 2)
        #expect(try reloaded.fetchCount(FetchDescriptor<ChatMessageEntity>()) == 2)
    }
}
