import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct ChatListOrderingTests {
    @Test func regularChatsFollowTheLastConversationAndEmptyChatsComeLast() {
        let older = makeBot("Older")
        let newer = makeBot("Newer")
        let empty = makeBot("Empty")
        let now = Date()

        let olderHistory = ChatHistory(
            messages: [ChatMessageEntity(text: "Earlier", isUser: true, index: 0, timestamp: now.addingTimeInterval(-600))],
            date: now,
            bot: older
        )
        let newerHistory = ChatHistory(
            messages: [ChatMessageEntity(text: "Recent", isUser: true, index: 0, timestamp: now.addingTimeInterval(-60))],
            date: now.addingTimeInterval(-3_600),
            bot: newer
        )
        let emptyHistory = ChatHistory(messages: [], date: now.addingTimeInterval(60), bot: empty)

        let ordered = ChatListOrdering.byLastConversation(
            [empty, older, newer],
            histories: [olderHistory, newerHistory, emptyHistory]
        )
        #expect(ordered.map(\.id) == [newer.id, older.id, empty.id])
    }

    @Test func latestHistoryAcrossBranchesDeterminesOrder() {
        let branching = makeBot("Branching")
        let other = makeBot("Other")
        let now = Date()
        let branchOne = ChatHistory(
            messages: [ChatMessageEntity(text: "Old branch", isUser: true, index: 0)],
            date: now.addingTimeInterval(-1000),
            bot: branching
        )
        let branchTwo = ChatHistory(
            messages: [ChatMessageEntity(text: "New branch", isUser: true, index: 0)],
            date: now,
            bot: branching
        )
        let otherHistory = ChatHistory(
            messages: [ChatMessageEntity(text: "Other chat", isUser: true, index: 0)],
            date: now.addingTimeInterval(-100),
            bot: other
        )

        let ordered = ChatListOrdering.byLastConversation(
            [other, branching],
            histories: [branchOne, otherHistory, branchTwo]
        )
        #expect(ordered.map(\.id) == [branching.id, other.id])
    }

    private func makeBot(_ name: String) -> BotModel {
        BotModel(
            name: name,
            subtitle: "",
            date: "Today",
            avatarSystemName: "person",
            iconColorName: "blue",
            isPinned: false,
            greeting: "Hello"
        )
    }
}
