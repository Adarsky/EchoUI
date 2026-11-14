import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct TypingIndicatorPersistenceTests {
    @Test
    func savingWhileWaitingNeverReopensAnEmptyReplyOrRegeneration() throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext
        let bot = BotModel(name: "Test", subtitle: "", date: "Today", avatarSystemName: "person",
                           iconColorName: "blue", isPinned: false, greeting: "Hello")
        context.insert(bot)
        let prompt = ChatMessageModel(content: "Question", isUser: true)
        let reply = ChatMessageModel(content: " \n", isUser: false)
        reply.setStreaming(true)

        let history = try #require(try ChatHistoryWriter.save(
            messages: [prompt, reply], history: nil, bot: bot, personaID: nil,
            hasPersonaOverride: false, context: context
        ))
        let waitingSnapshot = try ModelContext(container).fetch(FetchDescriptor<ChatMessageEntity>())
        #expect(waitingSnapshot.map(\.id) == [prompt.id])
        #expect(reply.isWaitingForResponse)

        reply.appendChunk("Answer", to: 0)
        reply.finishStreaming()
        reply.addNewVariant()
        reply.setStreaming(true)
        _ = try ChatHistoryWriter.save(
            messages: [prompt, reply], history: history, bot: bot, personaID: nil,
            hasPersonaOverride: false, context: context
        )

        let savedMessages = try ModelContext(container).fetch(FetchDescriptor<ChatMessageEntity>())
            .sorted { $0.index < $1.index }
        #expect(savedMessages.map(\.id) == [prompt.id, reply.id])
        #expect(savedMessages.map(\.index) == [0, 1])
        let savedReply = try #require(savedMessages.last)
        let restored = ChatMessageModel(
            content: savedReply.text, isUser: false, variants: savedReply.variants,
            currentIndex: savedReply.currentVariantIndex ?? 0, restorePersistedFailures: true,
            messageFormatVersion: savedReply.messageFormatVersion, variantFailureData: savedReply.variantFailureData
        )
        #expect(restored.content == " \nAnswer")
        #expect(restored.variantCount == 1)
        #expect(!restored.isWaitingForResponse)
        #expect(reply.variantCount == 2)
        #expect(reply.isWaitingForResponse)
    }
}
