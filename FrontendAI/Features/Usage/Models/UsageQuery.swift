import SwiftData
import SwiftUI

@MainActor
struct UsageQuery: DynamicProperty {
    @Environment(PrivateChatAccess.self) private var privateChatAccess: PrivateChatAccess?
    @Query private var folders: [ChatFolder]
    @Query private var bots: [BotModel]
    @Query private var histories: [ChatHistory]

    var isUnlocked: Bool { privateChatAccess?.isUnlocked == true }

    var visibleHistories: [ChatHistory] {
        PrivateChatVisibility.visibleHistories(from: histories, folders: folders, isUnlocked: isUnlocked)
    }

    var visible: (bots: [BotModel], histories: [ChatHistory]) {
        let visible = visibleHistories
        let botIDs = Set(visible.map(\.botID))
        return (bots.filter { botIDs.contains($0.id) }, visible)
    }

    func canAccess(botID: UUID) -> Bool {
        PrivateChatVisibility.canAccess(botID: botID, folders: folders, isUnlocked: isUnlocked)
    }
}
