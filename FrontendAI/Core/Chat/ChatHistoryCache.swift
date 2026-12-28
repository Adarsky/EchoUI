import Foundation
import SwiftData

/// One pristine read per navigation stack. The writer changes the date on every save.
actor ChatHistoryCache {
    private var lastRead: (container: ModelContainer, botID: UUID, greeting: String, snapshot: ChatHistorySnapshot)?

    func load(container: ModelContainer, botID: UUID, greeting: String, rememberedIdentifier: String?,
              selection: (id: PersistentIdentifier, date: Date)?) async throws -> sending ChatHistorySnapshot? {
        try Task.checkCancellation()
        let snapshot: ChatHistorySnapshot
        if let lastRead, lastRead.container === container, lastRead.botID == botID,
           lastRead.greeting == greeting, let selection,
           lastRead.snapshot.id == selection.id, lastRead.snapshot.date == selection.date {
            snapshot = lastRead.snapshot
        } else {
            lastRead = nil
            let reader = ChatHistoryReader(modelContainer: container)
            guard let loaded = try await reader.load(botID: botID, preferredID: selection?.id,
                                                     rememberedIdentifier: rememberedIdentifier, greeting: greeting)
            else { return nil }
            try Task.checkCancellation()
            lastRead = (container, botID, greeting, loaded)
            snapshot = loaded
        }

        let messages = try snapshot.messages.map {
            try Task.checkCancellation()
            return ChatMessageModel(restoring: $0)
        }
        return ChatHistorySnapshot(id: snapshot.id, historyID: snapshot.historyID,
                                   date: snapshot.date, messages: messages)
    }
}
