import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct StoriesTests {
    private let container = StoreSchema.previewContainer()
    private var context: ModelContext { container.mainContext }

    private func character(_ name: String = "Mira") -> BotModel {
        let bot = BotModel(name: name, subtitle: "Friendly", date: "", avatarSystemName: "moon",
                           iconColorName: "blue", isPinned: false, greeting: "The sun is setting.")
        context.insert(bot)
        return bot
    }

    @Test func scenarioSurvivesEditsDeletionAndBranching() throws {
        let bot = character()
        let scene = StoryScenario(title: "Night train", greeting: "Welcome aboard!",
                                  prompt: "Keep it mysterious.", cover: Data([1, 2, 3]))
        var draft = CharacterDraft(bot: bot)
        draft.scenarios = [scene]
        #expect(draft.hasChanges(from: bot))
        try draft.save(in: context, editing: bot)
        let reopened = try #require(try ModelContext(container).fetch(FetchDescriptor<BotModel>()).first)
        #expect(reopened.scenarios == [scene])
        let persona = UUID()
        let story = scene.start(for: bot, personaID: persona, hasPersonaOverride: true)
        context.insert(story)
        try context.save()
        #expect(story.messages.first?.isGreeting == true)
        #expect(story.messages.first?.text == scene.greeting)
        draft.scenarios = []
        try draft.save(in: context, editing: bot)
        #expect(bot.scenarios.isEmpty)
        let first = try #require(story.messages.first)
        first.bookmarkedAt = .now
        let child = try #require(ChatHistoryPersistence.createBranch(from: story, throughMessageID: first.id, context: context))
        try context.save()
        #expect(child.storyCover == scene.cover)
        #expect(child.storyTitle == "Branch · Night train")
        #expect(child.personaID == persona)
        #expect(child.messages.first?.bookmarkedAt == nil)
        #expect(child.scenarioPrompt == scene.prompt)
        let prompt = ChatSystemPrompt.make(persona: "Passenger", character: bot.subtitle,
                                          includeMarkdownInstructions: false, scenario: child.scenarioPrompt)
        #expect(prompt == "Passenger\n\nFriendly\n\nKeep it mysterious.")
        try ChatHistoryPersistence.deleteAndSave(story, context: context)
        #expect(child.parentHistoryID == nil)
        #expect(child.scenarioPrompt == scene.prompt)
    }

    @Test func bookmarkSelectsItsOriginalVariantWithoutChangingTheCache() async throws {
        let bot = character()
        let first = ChatMessageEntity(text: "Other", isUser: false, index: 0,
                                      variants: ["Saved", "Other"], currentVariantIndex: 1)
        let old = ChatHistory(messages: [first], date: .distantPast, bot: bot)
        let latest = ChatHistory(messages: [], bot: bot)
        context.insert(old)
        context.insert(latest)
        try context.save()
        let entry = ChatMoment(history: old, message: first)
        try entry.setBookmark(true, context: context)
        #expect(entry.quote == "Saved")
        var design = MomentDesign(palette: .lagoon, typeface: .mono)
        design.photo = Data([1, 2])
        first.momentDesignData = try PropertyListEncoder().encode(design)
        try context.save()
        #expect(entry.design == design)
        let cache = ChatHistoryCache()
        let chat = try await PreparedChat(bot: bot, histories: [old, latest], context: context, cache: cache,
                                          destination: entry.destination)
        #expect(chat.history === old)
        #expect(chat.messages.first?.content == "Saved")
        #expect(chat.jump?.messageID == first.id)
        let plain = try await PreparedChat(bot: bot, histories: [old, latest], context: context, cache: cache,
                                          destination: StoryDestination(botID: bot.id, historyID: old.persistentModelID))
        #expect(plain.messages.first?.content == "Other")
        try entry.setBookmark(false, context: context)
        #expect(first.momentDesignData == nil)
        #expect(ChatMoment.collect(histories: [old], allowed: [bot.id]).isEmpty)
    }

    @Test func searchAndMomentsRespectVisibilityAcrossStoriesAndArchives() async throws {
        let bot = character()
        let hidden = character("Secret")
        let archived = character("Mia")
        archived.isArchived = true
        let histories = [bot, hidden, archived].map { character -> ChatHistory in
            let entry = ChatMessageEntity(text: String(repeating: "abc", count: 100) + " Café", isUser: true, index: 0)
            entry.bookmarkedAt = .now
            let history = ChatHistory(messages: [entry], bot: character)
            history.storyTitle = "Train"
            context.insert(history)
            return history
        }
        try context.save()
        let ids = Set([bot.id, archived.id])
        let search = StorySearch(modelContainer: container)
        let matches = try await search.matches("cafe", allowed: ids)
        #expect(matches.count == 2)
        #expect(matches.allSatisfy { $0.excerpt.contains("Café") })
        #expect(matches.contains { $0.archived })
        #expect(!matches.contains { $0.id.botID == hidden.id })
        #expect(try await search.matches("Train", allowed: []).isEmpty)
        #expect(try await search.matches("Train", allowed: ids).count == 2)
        #expect(ChatMoment.collect(histories: histories, allowed: [bot.id]).map(\.history.botID) == [bot.id])
        let order = ChatListOrdering(bots: [bot, archived], histories: histories, collectMomentsFor: [bot.id])
        #expect(order.moments.map(\.history.botID) == [bot.id])
        #expect(ChatListOrdering(bots: [bot, archived], histories: histories).moments.isEmpty)
        let foreign = StoryDestination(botID: bot.id, historyID: histories[1].persistentModelID)
        await #expect(throws: CocoaError.self) {
            _ = try await PreparedChat(bot: bot, histories: histories, context: context,
                                       cache: ChatHistoryCache(), destination: foreign)
        }
    }

    @Test func searchFindsSavedAlternativesAndFilenamesWithoutReadingFileContents() async throws {
        let bot = character()
        let entry = ChatMessageEntity(text: "A different route", isUser: false, index: 0,
            variants: ["Take the ferry", "A different route", "Take the ferry"], currentVariantIndex: 1)
        let user = ChatMessageEntity(text: "Please review", isUser: true, index: 1)
        try user.attach([ChatUpload(name: "Map.txt", kind: .text, data: Data("Unindexed contents".utf8))])
        let history = ChatHistory(messages: [entry, user], bot: bot)
        history.storyCover = Data([1, 2, 3])
        context.insert(history)
        try context.save()
        let search = StorySearch(modelContainer: container)
        let found = try await search.matches("FERRY", allowed: [bot.id])
        #expect(found.count == 1)
        let match = try #require(found.first)
        #expect(match.id.variant == 0)
        #expect(match.cover == history.storyCover)
        let destination = try await PreparedChat(bot: bot, histories: [history], context: context,
                                                 cache: ChatHistoryCache(), destination: match.id)
        #expect(destination.messages.first?.content == "Take the ferry")
        #expect(destination.jump?.messageID == entry.id)
        #expect(try await search.matches("Map.txt", allowed: [bot.id]).first?.id.messageID == user.id)
        #expect(try await search.matches("Unindexed contents", allowed: [bot.id]).isEmpty)
    }

    @Test func greetingOnlyAppearsBeforeTheFirstConversation() {
        let bot = character()
        #expect(ChatListOrdering(bots: [bot], histories: []).preview(for: bot).subtitle == bot.greeting)
        let empty = ChatHistory(messages: [], bot: bot)
        #expect(ChatListOrdering(bots: [bot], histories: [empty]).preview(for: bot).subtitle == "No messages yet")
    }
}
