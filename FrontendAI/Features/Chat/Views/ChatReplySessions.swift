import Foundation
import SwiftData

/// A live response belongs to a particular saved conversation. Navigation may
/// discard its view, but reopening the history should show the same live objects.
@MainActor
@Observable
final class ChatReplySession {
    enum Outcome { case completed, failed, stopped, saveFailed }

    let history: ChatHistory
    let historyID: PersistentIdentifier
    let botID: UUID
    fileprivate let started = ContinuousClock.now
    let reply: ChatMessageModel
    fileprivate(set) var messages: [ChatMessageModel]
    fileprivate(set) var isThinking = false
    fileprivate(set) var isCompacting = false
    fileprivate(set) var outcome: Outcome?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?

    init(history: ChatHistory, messages: [ChatMessageModel], reply: ChatMessageModel) {
        self.history = history
        historyID = history.persistentModelID
        botID = history.botID
        self.messages = messages
        self.reply = reply
    }

    var isRunning: Bool { outcome == nil }

    fileprivate func persist() -> Bool {
        guard let context = history.modelContext, !history.isDeleted else { return false }
        let bot = history.bot
        guard bot.modelContext === context, !bot.isDeleted else { return false }
        do {
            // Persona and story settings may have changed while the stream was in flight.
            _ = try ChatHistoryWriter.save(messages: messages, history: history, bot: bot,
                                       personaID: history.personaID, hasPersonaOverride: history.hasPersonaOverride,
                                       context: context)
            return true
        } catch {
            return false
        }
    }
}

@MainActor
@Observable
final class ChatReplySessions {
    typealias Preparation = @MainActor () async throws -> [ChatPayloadMessage]
    typealias StreamFactory = ([ChatPayloadMessage], ServerConfig, Double, ModelContainer) -> ChatReplyEventStream
    private let makeStream: StreamFactory
    private var running: [PersistentIdentifier: ChatReplySession] = [:]
    @ObservationIgnored private var panels: [(bot: UUID, history: PersistentIdentifier, panel: ChatMessageModel.ThinkingPanel)] = []

    init(makeStream: @escaping StreamFactory = { payload, config, interval, container in
        ChatReplyStreamService.makeEventStream(payload: payload, config: config, chunkFlushIntervalMs: interval,
                                               mediaContainer: container)
    }) {
        self.makeStream = makeStream
    }

    func isGenerating(for botID: UUID) -> Bool {
        running.values.contains { $0.botID == botID }
    }

    /// Keep a bounded, memory-only copy so that a reply that finishes on Home
    /// still has its disclosure button on return. Never replace a live stream.
    private func rememberThinking(_ session: ChatReplySession) {
        guard let panel = session.reply.finishedThinkingPanel else { return }
        panels.removeAll { $0.panel.messageID == panel.messageID && $0.panel.index == panel.index }
        panels.append((session.botID, session.historyID, panel))
        var bytes = panels.reduce(0) { $0 + $1.panel.text.utf8.count + $1.panel.answer.utf8.count }
        while panels.count > 32 || bytes > 4 * 1_024 * 1_024 {
            let old = panels.removeFirst().panel
            bytes -= old.text.utf8.count + old.answer.utf8.count
        }
    }

    func restoreThinking(in snapshot: ChatHistorySnapshot, for botID: UUID) {
        let relevant = panels.filter { $0.bot == botID && $0.history == snapshot.id }
        guard !relevant.isEmpty else { return }
        let grouped = Dictionary(grouping: relevant, by: { $0.panel.messageID })
        for message in snapshot.messages {
            for entry in grouped[message.id] ?? [] { message.restoreThinkingPanel(entry.panel) }
        }
    }

    func session(for botID: UUID, historyID: PersistentIdentifier?) -> ChatReplySession? {
        stopDeletedHistories()
        if let historyID {
            guard let match = running[historyID], match.botID == botID else { return nil }
            return match
        }
        // A bookmark or search hit can open another story while this character is replying.
        // Tapping the character in the list resumes the most recently started response.
        return running.values.lazy.filter { $0.botID == botID }.max { $0.started < $1.started }
    }

    func start(history: ChatHistory, messages: [ChatMessageModel], reply: ChatMessageModel,
               payload: [ChatPayloadMessage], config: ServerConfig, interval: Double,
               prepare: Preparation? = nil) -> ChatReplySession? {
        guard let context = history.modelContext, !history.isDeleted, running[history.persistentModelID] == nil else {
            return nil
        }
        let session = ChatReplySession(history: history, messages: messages, reply: reply)
        reply.setStreaming(true)
        running[session.historyID] = session
        let container = context.container
        if let prepare {
            session.isCompacting = true
            session.task = Task { [weak self, weak session] in
                do {
                    let prepared = try await prepare()
                    guard !Task.isCancelled, let self, let session,
                          self.running[session.historyID] === session else { return }
                    self.stream(session, payload: prepared, config: config, interval: interval, container: container)
                } catch {
                    guard !Task.isCancelled, let self, let session else { return }
                    let message = (error as? ChatCompactionError)?.localizedDescription
                        ?? ChatReplyStreamService.userFacingFailure(from: error).message
                    self.finish(session, failure: .init(kind: .requestRejected,
                        message: "Couldn’t compact context. " + message))
                }
            }
        } else {
            stream(session, payload: payload, config: config, interval: interval, container: container)
        }
        return session
    }

    private func stream(_ session: ChatReplySession, payload: [ChatPayloadMessage],
                        config: ServerConfig, interval: Double, container: ModelContainer) {
        session.isCompacting = false
        let events = makeStream(payload, config, interval, container)
        let cancel = events.cancel
        session.task = Task { [weak self, weak session] in
            await withTaskCancellationHandler {
                for await event in events.stream {
                    guard !Task.isCancelled, let self, let session, self.running[session.historyID] === session else { return }
                    switch event {
                    case let .chunk(chunk):
                        guard !chunk.isEmpty else { continue }
                        session.reply.appendChunk(chunk, to: session.reply.currentIndex)
                        let thinking = session.reply.isThinkingInProgress
                        if session.isThinking != thinking { session.isThinking = thinking }
                    case let .failed(failure):
                        self.finish(session, failure: failure)
                        return
                    case .finished:
                        self.finish(session, failure: nil)
                        return
                    }
                }
                if !Task.isCancelled, let self, let session {
                    self.finish(session, failure: ChatReplyFailure(kind: .connectionInterrupted,
                        message: "The reply stream ended unexpectedly. Try again."))
                }
            } onCancel: { cancel() }
        }
    }

    private func finish(_ session: ChatReplySession, failure: ChatReplyFailure?) {
        guard running[session.historyID] === session else { return }
        let reply = session.reply
        reply.finalizeThinkingNow()
        let completed: Bool
        if let failure {
            reply.setFailure(failure)
            completed = false
        } else if reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            reply.setFailure(ChatReplyFailure(kind: .unknown,
                message: "The server finished without returning a reply. Try again."))
            completed = false
        } else {
            completed = reply.finishStreaming()
        }
        let saved = session.persist()
        if completed && saved { rememberThinking(session) }
        session.isThinking = false
        session.isCompacting = false
        session.outcome = saved ? (completed ? .completed : .failed) : .saveFailed
        session.task = nil
        running.removeValue(forKey: session.historyID)
    }

    /// The caller can save through its normal edit flow or discard a deleted chat.
    func cancel(_ session: ChatReplySession, save: Bool = false) {
        guard running[session.historyID] === session else { return }
        session.task?.cancel()
        session.task = nil
        session.reply.stopStreaming(in: &session.messages)
        session.isThinking = false
        session.isCompacting = false
        session.outcome = save && !session.persist() ? .saveFailed : .stopped
        running.removeValue(forKey: session.historyID)
    }

    func cancelAll(for botID: UUID) {
        panels.removeAll { $0.bot == botID }
        for session in running.values where session.botID == botID { cancel(session) }
    }

    func stopDeletedHistories(remaining: [ChatHistory]? = nil) {
        if let remaining, !panels.isEmpty {
            let ids = Set(remaining.map(\.persistentModelID))
            panels.removeAll { !ids.contains($0.history) }
        }
        for session in running.values where session.history.modelContext == nil || session.history.isDeleted {
            cancel(session)
        }
    }

    func stopInaccessible(canAccess: (UUID) -> Bool) {
        panels.removeAll { !canAccess($0.bot) }
        for session in running.values where !canAccess(session.botID) { cancel(session, save: true) }
    }
}
