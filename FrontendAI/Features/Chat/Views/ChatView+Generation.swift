import SwiftUI
import Foundation

extension ChatView {
    // MARK: - Generation flow
    func stopGeneration() {
        cancelGeneration()
        saveChatHistory()
    }

    func cancelGeneration() {
        guard let replySession, replySession.isRunning else { return }
        apiManager.replySessions.cancel(replySession)
        messages = replySession.messages
        self.replySession = nil
    }

    @MainActor
    func sendMessage() {
        if attachmentDraft.items.isEmpty, !attachmentDraft.loading,
           let focus = ChatCompactionPlan.command(inputText) {
            guard !isGenerating, canAccessCurrentChat else { return }
            guard apiManager.selectedServer != nil else { showMissingAPIAlert = true; return }
            guard let currentHistory else {
                toasts.show(.error("Nothing to compact", message: "Start a conversation first."))
                return
            }
            compactSheet = ChatCompactSheet(history: currentHistory, focus: focus)
            inputText = ""
            clearSavedDraft()
            return
        }
        guard !attachmentDraft.loading,
              !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachmentDraft.items.isEmpty,
              let config = prepareGeneration() else { return }

        guard attachmentDraft.items.isEmpty || attachmentDraft.destination == attachmentDestination else {
            attachmentDraft.clear()
            attachmentDraft.error = AttachmentError.differentServer.localizedDescription
            return
        }
        let uploads = attachmentDraft.items.map { $0.bound(to: config.attachmentScope) }
        do { try ChatUpload.validate(uploads, for: config.attachmentSupport) }
        catch { attachmentDraft.error = error.localizedDescription; return }
        let userMessage = ChatMessageModel(content: inputText, isUser: true, animatesSend: uploads.isEmpty,
                                           attachments: uploads.map(\.file))
        withTransaction(.init(animation: nil)) { messages.append(userMessage) }
        guard saveOutgoingMessage(uploads: uploads) else {
            messages.removeAll { $0.id == userMessage.id }
            persistDraftImmediately()
            return
        }
        inputText = ""
        attachmentDraft.clear()
        clearSavedDraft()
        appendAssistantResponse(using: config)
    }

    @MainActor
    func generateResponseToLastMessage() {
        guard messages.last?.isUser == true, attachmentDraft.items.isEmpty, !attachmentDraft.loading,
              inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let config = prepareGeneration() else { return }
        appendAssistantResponse(using: config)
    }

    @MainActor
    private func appendAssistantResponse(using config: ServerConfig) {
        let context = generationContext(using: config, upTo: messages.count)
        let reply = ChatMessageModel(content: "", isUser: false)
        messages.append(reply)
        startGeneration(for: reply, context: context, config: config)
    }

    @MainActor
    func regenerateMessage(for message: ChatMessageModel) {
        guard !message.isUser, !message.isGreeting,
              let index = messages.firstIndex(where: { $0.id == message.id }),
              let config = prepareGeneration() else { return }

        let context = generationContext(using: config, upTo: index)
        let reply = messages[index]
        reply.addNewVariant()
        startGeneration(for: reply, context: context, config: config)
    }

    @MainActor
    private func prepareGeneration() -> ServerConfig? {
        guard !isGenerating, !isLoadingHistory, !historyLoadFailed,
              selectedMessageIDs == nil, canAccessCurrentChat else { return nil }
        guard let server = apiManager.selectedServer else {
            showMissingAPIAlert = true
            return nil
        }
        if server.migrateAPIKeyToKeychainIfNeeded() {
            try? modelContext.save()
        }
        let model = CharacterGenerationSettings.resolvedModel(for: currentBotModel, server: server)
        let capabilities = apiManager.modelCapabilities.forGeneration(.init(server: server, modelID: model))
        return ServerConfig(
            type: server.type,
            baseURL: server.baseURL,
            selectedModel: model,
            apiKey: server.apiKey,
            allowInsecureTLS: server.allowInsecureTLS,
            customCACertificateData: server.customCACertificateData,
            thinkingEffort: CharacterGenerationSettings.resolvedThinkingEffort(
                for: currentBotModel,
                botID: botID,
                server: server,
                capabilities: capabilities
            ),
            attachmentSupport: capabilities.attachments,
            attachmentScope: server.attachmentScope
        )
    }

    private struct GenerationContext {
        let payload: [ChatPayloadMessage]
        var prepare: ChatReplySessions.Preparation?
    }

    @MainActor
    private func generationContext(using config: ServerConfig, upTo end: Int) -> GenerationContext {
        let prompt = currentSystemPrompt
        let memory = currentHistory?.contextMemory(for: config.attachmentScope)
        let manager = apiManager
        let length = manager.modelCapabilities.forGeneration(.init(type: config.type, baseURL: config.baseURL,
                                                                   modelID: config.selectedModel)).contextLength
        let payload = ChatConversationContext.payload(messages: messages, systemPrompt: prompt, upTo: end,
                                                       memory: memory, contextLength: length)
        guard let memory, memory.automatic, let history = currentHistory else { return .init(payload: payload) }
        let source = Array(messages.prefix(end))
        guard ChatCompactionPlan.shouldCompact(source, payload: payload, memory: memory, contextLength: length),
              let plan = ChatCompactionPlan.make(messages: source, memory: memory,
                                                 contextLength: length, systemPrompt: prompt) else {
            return .init(payload: payload)
        }
        return GenerationContext(payload: payload) {
            let updated = try await manager.compact(plan, history: history, messages: source,
                                                     memory: memory, chatModel: config.selectedModel)
            return ChatConversationContext.payload(messages: source, systemPrompt: prompt,
                                                   memory: updated, contextLength: length)
        }
    }

    @MainActor
    private func startGeneration(for reply: ChatMessageModel, context: GenerationContext, config: ServerConfig) {
        guard let currentHistory,
              let session = apiManager.replySessions.start(
                history: currentHistory, messages: messages, reply: reply, payload: context.payload, config: config,
                interval: ChatStreamingDefaults.clampedChunkFlushIntervalMs(streamChunkFlushIntervalMs),
                prepare: context.prepare
              ) else {
            reply.stopStreaming(in: &messages)
            toasts.show(.error("Couldn’t start a reply", message: "Please reopen the chat and try again."))
            return
        }
        replySession = session
    }

    @MainActor
    func switchVariant(for id: UUID, direction: Int) {
        guard !isGenerating else { return }
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].switchVariant(offset: direction)
        saveChatHistory()
    }
}
