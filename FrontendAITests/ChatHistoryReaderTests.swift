import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct ChatHistoryReaderTests {
    @Test
    func readsSelectedHistoryAndLegacySelectionOnASeparateContext() async throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let container = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let bot = BotModel(name: "Test", subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "Hello")
        context.insert(bot)
        let first = ChatMessageEntity(text: "Hello", isUser: false, index: 0, isGreeting: true)
        let second = ChatMessageEntity(text: "Error: literal answer", isUser: false, index: 1,
                                       messageFormatVersion: 2)
        let old = ChatHistory(messages: [second, first], date: .distantPast, bot: bot)
        let latest = ChatHistory(messages: [ChatMessageEntity(text: "Latest", isUser: true, index: 0)], bot: bot)
        context.insert(old)
        context.insert(latest)
        try context.save()
        let botID = bot.id
        let oldID = old.persistentModelID
        let oldHistoryID = old.historyID?.uuidString
        let legacyID = first.id.uuidString
        let reader = await Task.detached { ChatHistoryReader(modelContainer: container) }.value
        for remembered in [oldHistoryID, legacyID] {
            let result = try #require(try await reader.load(botID: botID, preferredID: nil,
                                                            rememberedIdentifier: remembered, greeting: "Changed"))
            #expect(result.id == oldID)
            #expect(result.messages.map(\.content) == ["Hello", "Error: literal answer"])
            #expect(result.messages[0].isGreeting)
            #expect(result.messages[1].failure == nil)
        }
        let result = try #require(try await reader.load(botID: botID, preferredID: nil, rememberedIdentifier: nil, greeting: ""))
        #expect(result.id == latest.persistentModelID)
        #expect(try await reader.load(botID: UUID(), preferredID: oldID, rememberedIdentifier: nil, greeting: "") == nil)
    }

    @Test
    func restoresOrderedVariantsAndLegacyGreetingBeforeDroppingEmptyPlaceholders() async throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let container = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let bot = BotModel(name: "Test", subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "Old\\nhello")
        context.insert(bot)
        let first = ChatMessageEntity(text: "Edited", isUser: false, index: 0,
                                      variants: ["Old/nhello", "Edited"], currentVariantIndex: 1)
        let empty = ChatMessageEntity(text: "<think>thinking</think>", isUser: false, index: 1)
        let user = ChatMessageEntity(text: "", isUser: true, index: 2)
        let last = ChatMessageEntity(text: "Old/nhello", isUser: false, index: 3)
        let history = ChatHistory(messages: [last, user, empty, first], date: .distantPast, bot: bot)
        context.insert(history)
        try context.save()
        let reader = await Task.detached { ChatHistoryReader(modelContainer: container) }.value
        let result = try #require(try await reader.load(botID: bot.id, preferredID: history.persistentModelID,
                                                        rememberedIdentifier: nil, greeting: bot.greeting))
        #expect(result.messages.map(\.id) == [first.id, user.id, last.id])
        #expect(result.messages.map(\.isGreeting) == [true, false, false])
        #expect(result.messages[0].timestamp == history.date)
        #expect(result.messages[0].content == "Edited")
        #expect(result.messages[0].allVariants == ["Old/nhello", "Edited"])
    }

    @Test
    func deletedPreferredHistoryFailsWithoutCreatingAnInvalidFault() async throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let container = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let bot = BotModel(name: "Test", subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "")
        context.insert(bot)
        let history = ChatHistory(messages: [], bot: bot)
        context.insert(history)
        try context.save()
        let id = history.persistentModelID
        let botID = bot.id
        context.delete(history)
        try context.save()
        let reader = await Task.detached { ChatHistoryReader(modelContainer: container) }.value
        await #expect(throws: CocoaError.self) {
            _ = try await reader.load(botID: botID, preferredID: id, rememberedIdentifier: nil, greeting: "")
        }
    }
}
