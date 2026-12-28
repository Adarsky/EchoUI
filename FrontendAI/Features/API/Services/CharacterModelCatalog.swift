import Foundation
import Observation

/// Keep the last usable list visible while checking the active server.
@MainActor
@Observable
final class CharacterModelCatalog {
    private let defaults: UserDefaults
    private let fetch: (APIModelCatalogRequest) async throws -> [OpenRouterModel]
    private var revision = 0
    private(set) var models: [OpenRouterModel] = []
    private(set) var isRefreshing = false
    private(set) var refreshFailed = false

    init(
        defaults: UserDefaults = .standard,
        fetch: @escaping (APIModelCatalogRequest) async throws -> [OpenRouterModel] = { try await $0.fetchModels() }
    ) {
        self.defaults = defaults
        self.fetch = fetch
    }

    func reset() {
        revision += 1
        models = []
        isRefreshing = false
        refreshFailed = false
    }

    /// Returns true when the picker already has the provider's cached response.
    @discardableResult
    func open(_ server: APIServer) -> Bool {
        reset()
        // The saved server snapshot can predate the most recent catalog.
        // Never merge retired IDs back into a successful response.
        if server.type == .openrouter, let cached = APIModelCatalogCache.cachedOpenRouterModels(
            for: server.baseURL, defaults: defaults, requireReasoningMetadata: true
        ) {
            models = cached
            return true
        } else {
            let ids = server.type == .openai
                ? APIModelCatalogCache.cachedOpenAIModels(for: .openai, baseURL: server.baseURL, defaults: defaults)
                : nil
            models = (ids ?? server.availableModels).map { OpenRouterModel(id: $0) }
            return ids != nil
        }
    }

    func refresh(_ server: APIServer, automatic: Bool) async {
        guard !isRefreshing, !Task.isCancelled else { return }
        let currentRevision = revision
        let serverID = server.uuid
        isRefreshing = true
        refreshFailed = false
        defer {
            if currentRevision == revision { isRefreshing = false }
        }
        do {
            let request = try APIModelCatalogRequest.saved(server)
            guard !automatic || request.canAutomaticallyRefresh else { return }
            let updated = try await fetch(request)
            try Task.checkCancellation()
            guard currentRevision == revision, !server.isDeleted, server.uuid == serverID,
                  try APIModelCatalogRequest.saved(server) == request else { return }
            guard !updated.isEmpty else { throw URLError(.cannotParseResponse) }
            models = updated
            switch request.type {
            case .openrouter:
                APIModelCatalogCache.storeOpenRouterModels(updated, for: request.baseURL, defaults: defaults)
            case .openai:
                APIModelCatalogCache.storeOpenAIModels(updated.map(\.id), for: request.type,
                                                       baseURL: request.baseURL, metadata: updated, defaults: defaults)
            }
        } catch {
            if currentRevision == revision, !Task.isCancelled, !(error is CancellationError) {
                refreshFailed = true
            }
        }
    }

    func visibleIDs(query: String, defaultModel: String, override: String?) -> [String] {
        var candidates = models
        for id in [defaultModel, override].compactMap({ $0 }) where !id.isEmpty {
            candidates.append(OpenRouterModel(id: id))
        }
        let matches = query.isEmpty ? candidates : OpenRouterModelCatalogService.search(candidates, matching: query)
        var seen = Set<String>()
        return matches.compactMap { model in
            let id = model.id.trimmingCharacters(in: .whitespacesAndNewlines)
            return !id.isEmpty && seen.insert(id.lowercased()).inserted ? id : nil
        }
    }
}
