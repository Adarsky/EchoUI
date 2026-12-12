import SwiftData
import Foundation

/// The destination's first frame uses the same history and theme as the rest of the session.
final class PreparedChat: Hashable {
    let botID: UUID
    let history: ChatHistory?
    let personaID: UUID?
    let hasPersonaOverride: Bool
    let messages: [ChatMessageModel]
    let appearance: ChatAppearanceSnapshot

    @MainActor
    init(bot: BotModel, histories: [ChatHistory], context: ModelContext, cache: ChatHistoryCache,
         defaults: UserDefaults = .standard) async throws {
        let id = bot.id
        let greeting = bot.greeting
        let key = ChatHistoryReader.selectionKey(for: id)
        let identifier = defaults.string(forKey: key)
        let selected = identifier.flatMap(UUID.init(uuidString:)).flatMap { selectedID in
            histories.first { $0.botID == id && $0.historyID == selectedID }
        }
        let snapshot = try await cache.load(
            container: context.container, botID: id, greeting: greeting, rememberedIdentifier: identifier,
            selection: selected.map { ($0.persistentModelID, $0.date) }
        )
        try Task.checkCancellation()
        let messages = snapshot?.messages ?? ChatMessageModel.initialMessages(greeting: greeting)
        ChatAppearanceStore.migrateLegacyWallpaperIfNeeded(defaults: defaults)
        let chatID = ChatAppearanceStore.chatID(botID: id, firstMessageID: messages.first?.id)
        let appearance = ChatAppearanceStore.resolved(botID: id, chatID: chatID, defaults: defaults)
        if !appearance.wallpaperPath.isEmpty {
            _ = await ChatWallpaperStore.loadImageForDisplay(from: appearance.wallpaperPath)
        }
        try Task.checkCancellation()
        self.botID = id
        self.history = try snapshot?.history(for: id, in: context)
        self.personaID = history?.personaID
        self.hasPersonaOverride = history?.hasPersonaOverride ?? false
        self.messages = messages
        self.appearance = appearance
    }

    static func == (lhs: PreparedChat, rhs: PreparedChat) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
