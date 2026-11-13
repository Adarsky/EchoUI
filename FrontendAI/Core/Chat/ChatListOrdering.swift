import Foundation

enum ChatListOrdering {
    static func byLastConversation(_ bots: [BotModel], histories: [ChatHistory]) -> [BotModel] {
        var lastActivityByBotID: [UUID: Date] = [:]

        for history in histories {
            guard let lastMessage = history.messages.max(by: { $0.index < $1.index }) else { continue }
            let activity = lastMessage.timestamp ?? history.date
            if activity > (lastActivityByBotID[history.botID] ?? .distantPast) {
                lastActivityByBotID[history.botID] = activity
            }
        }

        return bots.sorted { lhs, rhs in
            switch (lastActivityByBotID[lhs.id], lastActivityByBotID[rhs.id]) {
            case let (left?, right?) where left != right:
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                let comparison = lhs.name.localizedStandardCompare(rhs.name)
                return comparison == .orderedSame
                    ? lhs.id.uuidString < rhs.id.uuidString
                    : comparison == .orderedAscending
            }
        }
    }
}
