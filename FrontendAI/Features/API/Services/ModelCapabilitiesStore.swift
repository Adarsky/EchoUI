import Foundation

/// Shared by the server editor, character profile and request builder. No API
/// keys, chat templates or generation settings are persisted in this cache.
@MainActor
final class ModelCapabilitiesStore {
    struct Key: Hashable {
        let type: APIType
        let baseURL: String
        let modelID: String

        init(type: APIType, baseURL: String, modelID: String) {
            self.type = type
            self.baseURL = type.canonicalBaseURL(baseURL)
            self.modelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        init(server: APIServer, modelID: String) {
            self.init(type: server.type, baseURL: server.baseURL, modelID: modelID)
        }

        var fallback: ModelCapabilities {
            type.requiresHTTPSForOfficialOpenRouter(baseURL: baseURL)
                ? ModelCapabilities(levels: [])
                : ModelCapabilities()
        }

        fileprivate var storageKey: String {
            let suffix = Data("\(baseURL)\u{0}\(modelID)".utf8).base64EncodedString()
            return "apiModelCatalog.props.v2.\(type.rawValue).\(suffix)"
        }
    }

    private let defaults: UserDefaults
    private let fetchProperties: (APIModelCatalogRequest, String) async throws -> ModelCapabilities
    private let fetchModels: (APIModelCatalogRequest) async throws -> [OpenRouterModel]
    private var pending: [Key: Task<ModelCapabilities?, Never>] = [:]
    private var routerSnapshot: (data: Data, models: [OpenRouterModel])?

    init(
        defaults: UserDefaults = .standard,
        fetchProperties: @escaping (APIModelCatalogRequest, String) async throws -> ModelCapabilities = {
            try await $0.fetchProperties(modelID: $1)
        },
        fetchModels: @escaping (APIModelCatalogRequest) async throws -> [OpenRouterModel] = { try await $0.fetchModels() }
    ) {
        self.defaults = defaults
        self.fetchProperties = fetchProperties
        self.fetchModels = fetchModels
    }

    func cached(_ key: Key) -> ModelCapabilities? {
        guard !key.modelID.isEmpty, !key.baseURL.isEmpty else { return nil }
        if key.type == .openrouter {
            guard let data = APIModelCatalogCache.openRouterCatalogData(for: key.baseURL, defaults: defaults) else { return nil }
            // Avoid decoding the entire catalog on each chat turn. A manual
            // refresh replaces the persisted data and invalidates this snapshot.
            if routerSnapshot?.data != data {
                guard let models = APIModelCatalogCache.decodeOpenRouterCatalog(data, requireReasoningMetadata: true) else { return nil }
                routerSnapshot = (data, models)
            }
            let official = key.type.requiresHTTPSForOfficialOpenRouter(baseURL: key.baseURL)
            let model = routerSnapshot?.models.first { $0.id == key.modelID }
            return model?.capabilities(official: official) ?? key.fallback
        }
        if key.type.requiresHTTPSForOfficialEndpoint(baseURL: key.baseURL) {
            return .officialOpenAI(model: key.modelID)
        }
        let data = defaults.data(forKey: key.storageKey)
        guard var result = data.flatMap({ try? JSONDecoder().decode(ModelCapabilities.self, from: $0) }) else {
            // Gate attachments from the catalog even if the proxy has no /props endpoint.
            guard let inputs = APIModelCatalogCache.openAIInputs(model: key.modelID, baseURL: key.baseURL, defaults: defaults)
            else { return nil }
            return ModelCapabilities(inputModalities: inputs)
        }
        if result.inputModalities == nil {
            result.inputModalities = APIModelCatalogCache.openAIInputs(model: key.modelID, baseURL: key.baseURL, defaults: defaults)
        }
        return result
    }

    func forGeneration(_ key: Key) -> ModelCapabilities {
        if let result = cached(key) { return result }
        // Never send the last model's explicit override during discovery.
        return pending[key] == nil ? key.fallback : ModelCapabilities(levels: [])
    }

    func load(_ key: Key, request: () throws -> APIModelCatalogRequest) async -> ModelCapabilities? {
        let shouldDiscoverProperties = key.type == .openai &&
            !key.type.requiresHTTPSForOfficialEndpoint(baseURL: key.baseURL) && defaults.data(forKey: key.storageKey) == nil
        if let result = cached(key), !shouldDiscoverProperties { return result }
        guard !key.modelID.isEmpty, !key.baseURL.isEmpty, !Task.isCancelled,
              let source = try? request(), source.type == key.type,
              source.type.canonicalBaseURL(source.baseURL) == key.baseURL else { return nil }

        // All OpenRouter models share one catalog, including when upgrading an
        // older snapshot. A llama.cpp query belongs only to its selected model.
        let scope = key.type == .openrouter ? Key(type: key.type, baseURL: key.baseURL, modelID: "") : key
        if let task = pending[scope] {
            let result = await task.value
            return key.type == .openrouter ? cached(key) : result
        }
        // Keep the lookup alive if a sheet closes or the user changes models.
        // Each caller checks its own selection before applying the result.
        let task = Task<ModelCapabilities?, Never> {
            defer { pending[scope] = nil }
            do {
                if key.type == .openrouter {
                    guard source.canAutomaticallyRefresh else { return nil }
                    let models = try await fetchModels(source)
                    guard !models.isEmpty else { return nil }
                    APIModelCatalogCache.storeOpenRouterModels(models, for: key.baseURL, defaults: defaults)
                    return cached(key)
                }
                let result = try await fetchProperties(source, key.modelID)
                defaults.set(try JSONEncoder().encode(result), forKey: key.storageKey)
                return cached(key)
            } catch {
                // Keep independently advertised catalog inputs. Do not cache a failed probe.
                return cached(key)
            }
        }
        pending[scope] = task
        return await task.value
    }
}
