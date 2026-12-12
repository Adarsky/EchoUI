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

    @Test func previewUsesLastNonblankByIndexAndRanksHistoriesByItsDate() {
        let bot = makeBot("Luna")
        let now = Date()
        let history = ChatHistory(messages: [
            ChatMessageEntity(text: "first\n winner", isUser: true, index: 4),
            ChatMessageEntity(text: "later tie", isUser: false, index: 4),
            ChatMessageEntity(text: " \n ", isUser: false, index: 8, timestamp: now.addingTimeInterval(100)),
            ChatMessageEntity(text: "out of order", isUser: false, index: 1, timestamp: now.addingTimeInterval(200))
        ], date: now, bot: bot)
        let other = ChatHistory(messages: [
            ChatMessageEntity(text: "another branch", isUser: false, index: 0, timestamp: now)
        ], date: now.addingTimeInterval(300), bot: bot)

        #expect(latestChatPreview(for: bot, histories: [history, other]).subtitle == "You: first winner")
        #expect(latestChatPreview(for: bot, histories: [other, history]).subtitle == "Luna: another branch")
        other.messages[0].timestamp = now.addingTimeInterval(-10)
        #expect(latestChatPreview(for: bot, histories: [other, history]).subtitle == "You: first winner")
    }

    @Test func previewDisplaysFailureOnlyRepliesAndFallsBackForBlankHistories() throws {
        let bot = makeBot("Luna")
        let failure = ChatReplyFailure(kind: .offline, message: "No connection")
        let message = ChatMessageEntity(
            text: "", isUser: false, index: 1, messageFormatVersion: ChatMessagePersistenceValues.currentFormatVersion,
            variantFailureData: try JSONEncoder().encode([failure])
        )
        let history = ChatHistory(messages: [
            message, ChatMessageEntity(text: "\n ", isUser: false, index: 2)
        ], bot: bot)
        #expect(latestChatPreview(for: bot, histories: [history]).subtitle == "Luna: \(failure.title)")
        message.variantFailureData = nil
        #expect(latestChatPreview(for: bot, histories: [history]).subtitle == "No messages yet")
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
