import Foundation
import SwiftData

extension APIManager {
    /// Summaries use the same credentials, endpoint and trust policy as the story.
    /// The override changes only the summarizer, never the character's reply model.
    func compact(_ plan: ChatCompactionPlan, history: ChatHistory, messages: [ChatMessageModel],
                 memory: ChatContextMemory, chatModel: String, focus: String = "") async throws -> ChatContextMemory {
        try Task.checkCancellation()
        guard let server = selectedServer, server.attachmentScope == memory.scope,
              let context = history.modelContext, !history.isDeleted,
              (history.contextMemory ?? ChatContextMemory(scope: memory.scope)) == memory,
              plan.through <= messages.count,
              ChatContextMemory.signature(messages.prefix(plan.through)) == plan.signature
        else { throw ChatCompactionError.changed }
        let model = memory.modelOverride ?? chatModel
        guard !model.isEmpty else { throw ChatCompactionError.unavailable }
        let original = history.contextMemoryData
        let date = history.date
        if server.migrateAPIKeyToKeychainIfNeeded() { try context.save() }
        let config = ServerConfig(type: server.type, baseURL: server.baseURL, selectedModel: model,
                                  apiKey: server.apiKey, allowInsecureTLS: server.allowInsecureTLS,
                                  customCACertificateData: server.customCACertificateData,
                                  thinkingEffort: .automatic, attachmentScope: memory.scope)
        let key = ModelCapabilitiesStore.Key(server: server, modelID: model)
        let capabilities = await modelCapabilities.load(key) { try APIModelCatalogRequest.saved(server) }
        let ensureCurrent: @MainActor @Sendable () throws -> Void = {
            try Task.checkCancellation()
            guard self.selectedServer === server, server.attachmentScope == memory.scope,
                  history.modelContext === context, !history.isDeleted,
                  history.date == date, history.contextMemoryData == original else {
                throw ChatCompactionError.changed
            }
        }
        try ensureCurrent()
        let checkpoint = try await compactor.summarize(plan, focus: focus, config: config,
                                                       contextLength: capabilities?.contextLength, validate: ensureCurrent)
        try ensureCurrent()
        guard checkpoint.matches(messages[...]) else { throw ChatCompactionError.changed }
        var updated = memory
        if memory.validCheckpoint(in: messages[...]) == nil { updated.pinned.removeAll() }
        updated.checkpoint = checkpoint
        try history.saveContextMemory(updated)
        return updated
    }
}
