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
    let jump: ChatJump?
    let replySession: ChatReplySession?

    @MainActor
    init(bot: BotModel, histories: [ChatHistory], context: ModelContext, cache: ChatHistoryCache,
         defaults: UserDefaults = .standard, destination: StoryDestination? = nil,
         sessions: ChatReplySessions? = nil) async throws {
        let id = bot.id
        let greeting = bot.greeting
        let key = ChatHistoryReader.selectionKey(for: id)
        let identifier = defaults.string(forKey: key)
        let selected: ChatHistory?
        if let requested = destination?.historyID {
            guard destination?.botID == id,
                  let target = histories.first(where: { $0.botID == id && $0.persistentModelID == requested }) else {
                throw CocoaError(.validationMissingMandatoryProperty)
            }
            selected = target
        } else {
            selected = identifier.flatMap(UUID.init(uuidString:)).flatMap { selectedID in
                histories.first { $0.botID == id && $0.historyID == selectedID }
            }
        }
        let live = sessions?.session(for: id, historyID: destination?.historyID)
        let snapshot: ChatHistorySnapshot?
        if live != nil {
            snapshot = nil
        } else {
            snapshot = try await cache.load(
                container: context.container, botID: id, greeting: greeting, rememberedIdentifier: identifier,
                selection: selected.map { ($0.persistentModelID, $0.date) }
            )
            try Task.checkCancellation()
        }
        if let snapshot { sessions?.restoreThinking(in: snapshot, for: id) }
        let messages = live?.messages ?? snapshot?.messages ?? ChatMessageModel.initialMessages(greeting: greeting)
        self.jump = ChatJump.target(destination, in: messages)
        ChatAppearanceStore.migrateLegacyWallpaperIfNeeded(defaults: defaults)
        let chatID = ChatAppearanceStore.migrateChatID(botID: id, historyID: live?.history.historyID ?? snapshot?.historyID,
                                                       firstMessageID: messages.first?.id, defaults: defaults)
        let appearance = ChatAppearanceStore.resolved(botID: id, chatID: chatID, defaults: defaults)
        if !appearance.wallpaperPath.isEmpty {
            _ = await ChatWallpaperStore.loadImageForDisplay(from: appearance.wallpaperPath)
        }
        try Task.checkCancellation()
        self.botID = id
        self.replySession = live
        self.history = try live?.history ?? snapshot?.history(for: id, in: context)
        self.personaID = history?.personaID
        self.hasPersonaOverride = history?.hasPersonaOverride ?? false
        self.messages = messages
        self.appearance = appearance
    }

    static func == (lhs: PreparedChat, rhs: PreparedChat) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
