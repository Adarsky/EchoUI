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

        let bots = [empty, older, newer]
        let ordered = ChatListOrdering(bots: bots, histories: [olderHistory, newerHistory, emptyHistory]).byLastConversation(bots)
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

        let bots = [other, branching]
        let ordered = ChatListOrdering(bots: bots, histories: [branchOne, otherHistory, branchTwo]).byLastConversation(bots)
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

        #expect(ChatListOrdering(bots: [bot], histories: [history, other]).preview(for: bot).subtitle == "You: first winner")
        #expect(ChatListOrdering(bots: [bot], histories: [other, history]).preview(for: bot).subtitle == "Luna: another branch")
        other.messages[0].timestamp = now.addingTimeInterval(-10)
        #expect(ChatListOrdering(bots: [bot], histories: [other, history]).preview(for: bot).subtitle == "You: first winner")
    }

    @Test func blankTrailingPlaceholderDoesNotMoveAChatAheadOfItsPreviewDate() {
        let older = makeBot("Older")
        let newer = makeBot("Newer")
        let bots = [older, newer]
        let histories = [
            ChatHistory(messages: [
                ChatMessageEntity(text: "First", isUser: true, index: 0, timestamp: .distantPast),
                ChatMessageEntity(text: " ", isUser: false, index: 1, timestamp: .distantFuture)
            ], bot: older),
            ChatHistory(messages: [ChatMessageEntity(text: "New", isUser: true, index: 0)], bot: newer)
        ]
        let order = ChatListOrdering(bots: bots, histories: histories)
        #expect(order.byLastConversation(bots).map(\.id) == [newer.id, older.id])
        #expect(order.preview(for: older).subtitle == "You: First")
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
        #expect(ChatListOrdering(bots: [bot], histories: [history]).preview(for: bot).subtitle == "Luna: \(failure.title)")
        message.variantFailureData = nil
        #expect(ChatListOrdering(bots: [bot], histories: [history]).preview(for: bot).subtitle == "No messages yet")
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
