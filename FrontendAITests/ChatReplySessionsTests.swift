import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct ChatReplySessionsTests {
    private let container = StoreSchema.previewContainer()
    private var context: ModelContext { container.mainContext }

    private let config = ServerConfig(type: .openai, baseURL: "https://studio.invalid", selectedModel: "fixture",
                                      apiKey: nil, allowInsecureTLS: false, customCACertificateData: nil,
                                      thinkingEffort: .automatic)

    private func conversation(named name: String) throws -> ChatHistory {
        let bot = BotModel(name: name, subtitle: "", date: "", avatarSystemName: "moon",
                           iconColorName: "blue", isPinned: false, greeting: "")
        context.insert(bot)
        let entry = ChatMessageEntity(text: "Hello", isUser: true, index: 0)
        let history = ChatHistory(messages: [entry], bot: bot)
        context.insert(history)
        try context.save()
        return history
    }

    private func start(_ sessions: ChatReplySessions, for history: ChatHistory,
                       prepare: ChatReplySessions.Preparation? = nil) throws -> ChatReplySession {
        let entry = try #require(history.messages.first)
        let user = ChatMessageModel(id: entry.id, content: entry.text, isUser: true)
        let reply = ChatMessageModel(content: "", isUser: false)
        return try #require(sessions.start(history: history, messages: [user, reply], reply: reply, payload: [],
                                           config: config, interval: 20, prepare: prepare))
    }

    @Test func stoppingOrFailingCompactionNeverStartsTheReplyRequest() async throws {
        var requests = 0
        let sessions = ChatReplySessions { _, _, _, _ in
            requests += 1
            return ChatReplyEventStream(stream: AsyncStream { $0.finish() }, cancel: {})
        }
        let story = try conversation(named: "Mira")
        var entered = false
        let gate = AsyncStream<Void>.makeStream()
        let live = try start(sessions, for: story) {
            entered = true
            for await _ in gate.stream { break }
            return [.init(role: "user", content: "Canceled")]
        }
        try await waitUntil { entered }
        #expect(live.isCompacting && sessions.isGenerating(for: story.botID))
        sessions.stopInaccessible { _ in false }
        gate.continuation.finish()
        #expect(!live.isCompacting && live.outcome == .stopped)
        #expect(story.messages.map(\.text) == ["Hello"])
        let failed = try start(sessions, for: story) { throw ChatCompactionError.invalidSummary }
        try await waitUntil { failed.outcome == .failed }
        #expect(failed.reply.failure?.kind == .requestRejected)
        #expect(failed.reply.contentForConversation == nil)
        #expect(!failed.isCompacting && !sessions.isGenerating(for: story.botID))
        #expect(requests == 0)
    }

    @Test func successfulPreparationOnlySendsNewPayloadWithTheChatModel() async throws {
        var payloads: [[String]] = []
        let sessions = ChatReplySessions { payload, model, _, _ in
            payloads.append(payload.map(\.content) + [model.selectedModel])
            return ChatReplyEventStream(stream: AsyncStream {
                $0.yield(.chunk("Ready"))
                $0.yield(.finished)
                $0.finish()
            }, cancel: {})
        }
        let story = try conversation(named: "Mira")
        let live = try start(sessions, for: story) {
            [.init(role: "system", content: "Rules"), .init(role: "assistant", content: "Notes"),
             .init(role: "user", content: "Hello")]
        }
        try await waitUntil { live.outcome == .completed }
        #expect(!live.isCompacting)
        #expect(payloads == [["Rules", "Notes", "Hello", "fixture"]])
        #expect(story.messages.count == 2)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The reply did not reach its expected state")
    }

    @Test func openingTheLiveStoryReusesTheReplyButNotForADifferentHistory() async throws {
        let (stream, continuation) = AsyncStream<ChatReplyStreamEvent>.makeStream()
        defer { continuation.finish() }
        var count = 0
        let sessions = ChatReplySessions { _, _, _, _ in
            count += 1
            return ChatReplyEventStream(stream: stream, cancel: {})
        }
        let history = try conversation(named: "Yuki")
        let older = ChatHistory(messages: [ChatMessageEntity(text: "Evening", isUser: true, index: 0)], bot: history.bot)
        context.insert(older)
        try context.save()
        let live = try start(sessions, for: history)
        continuation.yield(.chunk("<think>Checking"))
        try await waitUntil { live.isThinking }
        #expect(sessions.isGenerating(for: history.botID))
        #expect(sessions.start(history: history, messages: [], reply: live.reply, payload: [], config: config, interval: 20) == nil)
        let reopen = try await PreparedChat(bot: history.bot, histories: [history, older], context: context,
                                            cache: ChatHistoryCache(), sessions: sessions)
        #expect(reopen.replySession === live)
        #expect(reopen.messages.last === live.reply)
        #expect(reopen.messages.last?.isWaitingForResponse == true)
        let other = try await PreparedChat(bot: history.bot, histories: [history, older], context: context,
                                           cache: ChatHistoryCache(),
                                           destination: .init(botID: history.botID, historyID: older.persistentModelID),
                                           sessions: sessions)
        #expect(other.replySession == nil)
        #expect(other.messages.last?.content == "Evening")
        #expect(count == 1)
        continuation.yield(.chunk("</think>Only once"))
        continuation.yield(.finished)
        try await waitUntil { live.outcome == .completed }
        #expect(!sessions.isGenerating(for: history.botID))
        #expect(!live.isThinking)
        #expect(history.messages.count == 2)
        #expect(older.messages.count == 1)
        #expect(ChatListOrdering(bots: [history.bot], histories: [history]).preview(for: history.bot).subtitle == "Yuki: Only once")
        #expect(history.messages.first { !$0.isUser }?.text == "Only once")
        let destination = StoryDestination(botID: history.botID, historyID: history.persistentModelID)
        let cache = ChatHistoryCache()
        let after = try await PreparedChat(bot: history.bot, histories: [history], context: context,
                                           cache: cache, destination: destination, sessions: sessions)
        let finished = try #require(after.messages.last)
        #expect(finished.thinkingContent == "Checking")
        #expect(!finished.isThinkingInProgress && !finished.isWaitingForResponse)
        #expect(finished.contentForConversation == "Only once")
        let panel = try #require(finished.finishedThinkingPanel)
        finished.replaceCurrentVariant(with: "Edited")
        finished.restoreThinkingPanel(panel)
        #expect(!finished.hasThinkingContent)
        sessions.stopInaccessible { _ in false }
        let locked = try await PreparedChat(bot: history.bot, histories: [history], context: context,
                                            cache: cache, destination: destination, sessions: sessions)
        #expect(locked.messages.last?.hasThinkingContent == false)
    }

    @Test func twoLiveStoriesResumeIndependentlyAndHomeChoosesTheLatest() throws {
        let sessions = ChatReplySessions { _, _, _, _ in
            let (stream, continuation) = AsyncStream<ChatReplyStreamEvent>.makeStream()
            return ChatReplyEventStream(stream: stream, cancel: { continuation.finish() })
        }
        let history = try conversation(named: "Mira")
        let other = ChatHistory(messages: [ChatMessageEntity(text: "Hello", isUser: true, index: 0)], bot: history.bot)
        context.insert(other)
        try context.save()
        let a = try start(sessions, for: history)
        let b = try start(sessions, for: other)
        #expect(sessions.session(for: history.botID, historyID: nil) === b)
        #expect(sessions.session(for: history.botID, historyID: history.persistentModelID) === a)
        sessions.cancel(b)
        #expect(sessions.session(for: history.botID, historyID: nil) === a)
        sessions.cancelAll(for: history.botID)
        #expect(!sessions.isGenerating(for: history.botID))
    }

    @Test func lockingOneConversationDoesNotCancelAnotherOrAcceptLateChunks() async throws {
        let a = try conversation(named: "Private")
        let b = try conversation(named: "Public")
        var channels = [AsyncStream<ChatReplyStreamEvent>.Continuation]()
        let sessions = ChatReplySessions { _, _, _, _ in
            let (stream, continuation) = AsyncStream<ChatReplyStreamEvent>.makeStream()
            channels.append(continuation)
            return ChatReplyEventStream(stream: stream, cancel: { continuation.finish() })
        }
        let first = try start(sessions, for: a)
        let second = try start(sessions, for: b)
        channels[0].yield(.chunk("Visible"))
        try await waitUntil { first.reply.content == "Visible" }
        sessions.stopInaccessible { $0 == b.botID }
        #expect(first.outcome == .stopped)
        #expect(!sessions.isGenerating(for: a.botID))
        #expect(sessions.isGenerating(for: b.botID))
        channels[0].yield(.chunk("Late"))
        channels[1].yield(.failed(.init(kind: .offline, message: "No connection")))
        channels[1].finish()
        try await waitUntil { second.outcome == .failed }
        #expect(first.reply.content == "Visible")
        #expect(a.messages.count == 2)
        #expect(second.reply.failure?.kind == .offline)
        #expect(!sessions.isGenerating(for: b.botID))
    }

    @Test func cancellingADeletedChatNeverRecreatesIt() async throws {
        let history = try conversation(named: "Temporary")
        let botID = history.botID
        let (stream, continuation) = AsyncStream<ChatReplyStreamEvent>.makeStream()
        let sessions = ChatReplySessions { _, _, _, _ in
            ChatReplyEventStream(stream: stream, cancel: { continuation.finish() })
        }
        let live = try start(sessions, for: history)
        try ChatHistoryPersistence.deleteAndSave(history, context: context)
        sessions.stopDeletedHistories()
        continuation.yield(.finished)
        await Task.yield()
        #expect(live.outcome == .stopped)
        #expect(!sessions.isGenerating(for: botID))
        #expect(try context.fetchCount(FetchDescriptor<ChatHistory>()) == 0)
    }
}
