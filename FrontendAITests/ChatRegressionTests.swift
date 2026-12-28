import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct ChatRegressionTests {
    @Test
    func userTextIsLiteralInRequestsAndHistory() throws {
        for input in ["<", "<think>test</think>rest"] {
            let model = ChatMessageModel(content: input, isUser: true)
            #expect(model.contentForConversation == input)
            let saved = try #require(model.persistenceValues(includeVariants: false))
            #expect(saved.text == input)
            let edited = ChatMessageModel(content: "original", isUser: true)
            edited.replaceCurrentVariant(with: input)
            #expect(edited.content == input)
        }
    }

    @Test
    func cancellingAnEmptyRegenerationRetainsSelection() throws {
        let reply = ChatMessageModel(content: "A", isUser: false, variants: ["A", "B"], currentIndex: 0)
        reply.addNewVariant()
        reply.setStreaming(true)
        let autosaved = try #require(reply.persistenceValues(includeVariants: true))
        #expect(autosaved.text == "A")
        reply.finalizeThinkingNow()
        reply.setStreaming(false)
        #expect(reply.discardEmptyCurrentVariant())
        #expect(reply.content == "A")
    }

    @Test
    func stoppingDuringThinkingKeepsRetryOnlyInTheOpenChat() {
        let prompt = ChatMessageModel(content: "Question", isUser: true)
        let reply = ChatMessageModel(content: "<think>Pending", isUser: false)
        reply.setStreaming(true)
        var messages = [prompt, reply]
        reply.stopStreaming(in: &messages)
        #expect(messages.last === reply)
        #expect(reply.showsAssistantControls)
        #expect(!reply.isThinkingInProgress)
        #expect(reply.persistenceValues(includeVariants: true) == nil)
        #expect(ChatConversationContext.payload(messages: messages, systemPrompt: "").map(\.content) == ["Question"])
        reply.addNewVariant()
        reply.setStreaming(true)
        reply.appendChunk("Visible", to: reply.currentIndex)
        reply.stopStreaming(in: &messages)
        #expect(reply.persistenceValues(includeVariants: true)?.text == "Visible")

        let empty = ChatMessageModel(content: "", isUser: false)
        empty.setStreaming(true)
        messages.append(empty)
        empty.stopStreaming(in: &messages)
        #expect(messages.last === reply)
    }

    @Test
    func changingSelectedVariantDoesNotChangeRecordedUsage() throws {
        let texts = ["1234", "12345678"]
        for index in texts.indices {
            let reply = ChatMessageModel(content: texts[index], isUser: false, variants: texts, currentIndex: index)
            let saved = try #require(reply.persistenceValues(includeVariants: true))
            let entity = ChatMessageEntity(text: saved.text, isUser: false, index: 0, variants: saved.variants,
                                           currentVariantIndex: saved.currentVariantIndex,
                                           messageFormatVersion: saved.messageFormatVersion,
                                           variantFailureData: saved.variantFailureData)
            let tokens = TokenUsageEstimator.estimatedTokenCount(for: entity)
            let bytes = DataUsageEstimator.estimatedTrafficByteCount(for: entity)
            #expect(tokens == 3)
            #expect(bytes == 524)
        }
    }

    @Test
    func lateReasoningStaysOutOfConversation() throws {
        let events = [
            #"{"choices":[{"index":0,"delta":{"reasoning":"internal"}}]}"#,
            #"{"choices":[{"index":0,"delta":{"content":"visible"}}]}"#,
            #"{"choices":[{"index":0,"delta":{"reasoning":"late"}}]}"#,
            "[DONE]"
        ]
        let reply = try streamedReply(events)
        let saved = try #require(reply.persistenceValues(includeVariants: true))
        #expect(reply.contentForConversation == "visible")
        #expect(saved.text == "visible")
    }

    @Test
    func repeatedContentPartsArePreserved() throws {
        let events = [
            #"{"choices":[{"index":0,"delta":{"content":[{"type":"text","text":"ha"},{"type":"text","text":"ha"}]}}]}"#,
            "[DONE]"
        ]
        let reply = try streamedReply(events)
        #expect(reply.content == "haha")
    }

    private func streamedReply(_ events: [String]) throws -> ChatMessageModel {
        var parts = [String]()
        var opened = false
        var closed = false
        let reply = ChatMessageModel(content: "", isUser: false)
        for event in events {
            let done = try APIService.appendOpenRouterEvent(event, to: &parts, thinkingOpened: &opened,
                                                            thinkingClosed: &closed, onStream: {
                reply.appendChunk($0, to: 0)
            })
            if done { break }
        }
        return reply
    }

    @Test
    func distinctAPIPathsKeepSeparateCatalogs() throws {
        let suite = "chat.regression.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = "https://example.invalid/TenantA"
        let second = "https://example.invalid/tenanta"
        APIModelCatalogCache.storeOpenAIModels(["one"], for: .openai, baseURL: first, defaults: defaults)
        APIModelCatalogCache.storeOpenAIModels(["two"], for: .openai, baseURL: second, defaults: defaults)
        let result = APIModelCatalogCache.cachedOpenAIModels(for: .openai, baseURL: first, defaults: defaults)
        #expect(result == ["one"])
    }

    @Test
    func promptPreservesURLPath() {
        let input = "See https://example.invalid/news"
        let prompt = ChatSystemPrompt.make(persona: nil, character: input, includeMarkdownInstructions: false)
        #expect(prompt == input)
    }

    @Test
    func deletingFirstMessageKeepsChatTheme() async throws {
        let suite = "chat.regression.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let store = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let bot = BotModel(name: "Example", subtitle: "", date: "", avatarSystemName: "person",
                           iconColorName: "blue", isPinned: false, greeting: "")
        context.insert(bot)
        let first = ChatMessageModel(content: "One", isUser: true)
        let second = ChatMessageModel(content: "Two", isUser: false)
        let history = try #require(try ChatHistoryWriter.save(messages: [first, second], history: nil,
                                                               bot: bot, personaID: nil, hasPersonaOverride: false,
                                                               context: context))
        let chatID = ChatAppearanceStore.chatID(botID: bot.id, firstMessageID: first.id)
        var theme = ChatAppearanceSnapshot.global(defaults: defaults)
        theme.botBubbleTransparent.toggle()
        ChatAppearanceStore.save(theme, to: .chat, botID: bot.id, chatID: chatID, defaults: defaults)
        let cache = ChatHistoryCache()
        let before = try await PreparedChat(bot: bot, histories: [history], context: context, cache: cache, defaults: defaults)
        try #require(before.appearance.botBubbleTransparent == theme.botBubbleTransparent)
        _ = try ChatHistoryWriter.save(messages: [second], history: history, bot: bot, personaID: nil,
                                       hasPersonaOverride: false, context: context)
        let after = try await PreparedChat(bot: bot, histories: [history], context: context, cache: cache, defaults: defaults)
        try #require(after.history === history)
        try #require(after.messages.map(\.content) == ["Two"])
        #expect(after.appearance.botBubbleTransparent == theme.botBubbleTransparent)
    }
}
