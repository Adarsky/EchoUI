import Foundation
import SwiftData
import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct PreparedChatTests {
    private let container: ModelContainer
    private let bot: BotModel
    private let cache = ChatHistoryCache()
    private let suite = "PreparedChatTests.\(UUID())"
    private let defaults: UserDefaults

    init() throws {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        container = try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
        bot = BotModel(name: "Test", subtitle: "", date: "", avatarSystemName: "person",
                       iconColorName: "blue", isPinned: false, greeting: "Welcome")
        defaults = try #require(UserDefaults(suiteName: suite))
        container.mainContext.insert(bot)
        try container.mainContext.save()
    }

    private func open() async throws -> PreparedChat {
        let context = container.mainContext
        let histories = try context.fetch(FetchDescriptor<ChatHistory>())
        return try await PreparedChat(bot: bot, histories: histories, context: context, cache: cache, defaults: defaults)
    }

    @Test func firstFrameHasTheSelectedConversationPersonaAndWallpaper() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = container.mainContext
        let first = ChatMessageEntity(text: "Selected", isUser: false, index: 0)
        let personaID = UUID()
        let history = ChatHistory(messages: [first], date: .distantPast, bot: bot,
                                  personaID: personaID, hasPersonaOverride: true)
        context.insert(history)
        context.insert(ChatHistory(messages: [], bot: bot))
        try context.save()
        defaults.set(history.historyID?.uuidString, forKey: ChatHistoryReader.selectionKey(for: bot.id))
        let chatID = ChatAppearanceStore.chatID(botID: bot.id, firstMessageID: first.id)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in
            UIColor.red.setFill()
            UIBezierPath(rect: CGRect(x: 0, y: 0, width: 4, height: 4)).fill()
        }
        let path = try #require(ChatWallpaperStore.saveImage(image))
        defer { ChatWallpaperStore.removeWallpaper(at: path) }
        var theme = ChatAppearanceSnapshot.defaultValue
        theme.wallpaperPath = path
        ChatAppearanceStore.save(theme, to: .chat, botID: bot.id, chatID: chatID, defaults: defaults)

        let chat = try await open()
        let view = ChatView(bot: bot, prepared: chat)
        #expect(view.hasLoadedInitialHistory && !view.isLoadingHistory)
        #expect(view.currentHistory === history)
        #expect(view.messages.map(\.content) == ["Selected"])
        #expect(view.hasChatPersonaOverride && view.chatPersonaID == personaID)
        #expect(view.activeChatAppearance.wallpaperPath == path)
        #expect(ChatWallpaperStore.cachedImage(for: path) != nil)
    }

    @Test func reopeningDiscardsUnsavedChangesAndPicksUpEditsAndDeletions() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = container.mainContext
        let history = ChatHistory(messages: [ChatMessageEntity(text: "Saved", isUser: false, index: 0)],
                                  date: .distantPast, bot: bot)
        context.insert(history)
        try context.save()
        defaults.set(history.historyID?.uuidString, forKey: ChatHistoryReader.selectionKey(for: bot.id))
        let original = try await open()
        let message = try #require(original.messages.first)
        message.replaceCurrentVariant(with: "Local edit")
        message.revealSpoiler(1)

        let reopened = try await open()
        let restored = try #require(reopened.messages.first)
        #expect(restored !== message)
        #expect(restored.content == "Saved")
        #expect(restored.revealedSpoilers.isEmpty)
        restored.replaceCurrentVariant(with: "Saved edit")
        _ = try ChatHistoryWriter.save(messages: reopened.messages, history: history, bot: bot, personaID: nil,
                                       hasPersonaOverride: false, context: context)
        let edited = try await open()
        #expect(edited.messages.map(\.content) == ["Saved edit"])
        try ChatHistoryPersistence.deleteAndSave(history, context: context)
        let fresh = try await open()
        #expect(fresh.history == nil)
        #expect(fresh.messages.map(\.content) == ["Welcome"])
        #expect(fresh.messages.first?.isGreeting == true)
    }

    @Test func switchingToAnEmptyHistoryDoesNotReuseMessagesOrTheGreeting() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = container.mainContext
        let original = ChatHistory(messages: [ChatMessageEntity(text: "Original", isUser: true, index: 0)], bot: bot)
        let empty = ChatHistory(messages: [], date: original.date, bot: bot)
        context.insert(original)
        context.insert(empty)
        try context.save()
        let key = ChatHistoryReader.selectionKey(for: bot.id)
        defaults.set(original.historyID?.uuidString, forKey: key)
        let first = try await open()
        #expect(first.messages.map(\.content) == ["Original"])
        defaults.set(empty.historyID?.uuidString, forKey: key)
        let second = try await open()
        #expect(second.history === empty)
        #expect(second.messages.isEmpty)
    }

    @Test func migratedPresetStaysAssignedToAnEmptyConversationUntilDeletion() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = container.mainContext
        let first = ChatMessageEntity(text: "First", isUser: true, index: 0)
        let history = ChatHistory(messages: [first], bot: bot)
        context.insert(history)
        try context.save()
        let legacyID = try #require(ChatAppearanceStore.chatID(botID: bot.id, firstMessageID: first.id))
        let preset = try #require(ChatAppearancePresetStore.load(defaults: defaults).first)
        ChatAppearancePresetStore.apply(preset, to: .chat, botID: bot.id, chatID: legacyID, defaults: defaults)
        let original = try await open()
        #expect(original.appearance == preset.appearance)
        #expect(defaults.object(forKey: ChatAppearanceStore.chatOverrideKey(legacyID)) == nil)

        _ = try ChatHistoryWriter.save(messages: [], history: history, bot: bot, personaID: nil,
                                       hasPersonaOverride: false, context: context)
        let empty = try await open()
        #expect(empty.appearance == preset.appearance)
        let assignments = ChatAppearancePresetStore.characterIDsByPreset(for: [bot.id], context: context, defaults: defaults)
        #expect(assignments[preset.id] == Set([bot.id]))
        try ChatHistoryPersistence.deleteAndSave(history, context: context)
        let remaining = ChatAppearancePresetStore.characterIDsByPreset(for: [bot.id], context: context, defaults: defaults)
        #expect(remaining[preset.id] == nil)
    }
}
