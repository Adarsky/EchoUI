import Foundation
import Testing
@testable import FrontendAI

@MainActor
struct ModelCatalogRefreshTests {
    @Test
    func openAIRequestsRevalidateAndRespectTheConfiguredTransport() throws {
        let secure = APIModelCatalogRequest(type: .openai, baseURL: "https://models.invalid/Team/v1/",
                                            apiKey: " fixture ", tlsPolicy: .strict)
        let request = try secure.makeOpenAIModelsRequest()
        #expect(secure.canAutomaticallyRefresh)
        #expect(request.url?.absoluteString == "https://models.invalid/Team/v1/models")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-cache")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")

        let local = APIModelCatalogRequest(type: .openai, baseURL: "http://models.invalid",
                                           apiKey: "fixture", tlsPolicy: .strict)
        #expect(!local.canAutomaticallyRefresh)
        let manual = try local.makeOpenAIModelsRequest()
        #expect(manual.value(forHTTPHeaderField: "Authorization") == nil)
        let incomplete = APIModelCatalogRequest(type: .openai, baseURL: secure.baseURL, apiKey: "",
                                               tlsPolicy: .init(allowInsecureTLS: true, customCACertificateData: nil))
        #expect(!incomplete.canAutomaticallyRefresh)
    }

    @Test
    func catalogKeepsUsableRowsAndOrdersNewestFirstWithStableTies() throws {
        let payload = Data("""
        {"data":[
          {"id":"old","created":1},
          null, 42, {"id":" "}, {"id":5},
          {"id":"mixed","name":false,"created":4,"architecture":"unknown","supported_parameters":true},
          {"id":"undated","created":"unknown"},
          {"id":" newest ","created":"9","context_length":"128000","supported_parameters":["reasoning"]},
          {"id":"newest","created":2,"name":"superseded"},
          {"id":"another","created":4},
          {"id":"last"}
        ]}
        """.utf8)
        let models = try JSONDecoder().decode(OpenRouterModelList.self, from: payload).data
        #expect(models.map(\.id) == ["newest", "mixed", "another", "old", "undated", "last"])
        #expect(models.first?.contextLength == 128_000)
        #expect(models.first?.supportsReasoningEffort == true)
        #expect(models.first(where: { $0.id == "mixed" }) == OpenRouterModel(id: "mixed", created: 4))
    }

    @Test(arguments: [#"{"data":[]}"#, #"{"data":[{},null,{"id":""}]}"#, #"{"error":"unavailable"}"#])
    func unusableCatalogCannotReplaceCachedModels(payload: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(OpenRouterModelList.self, from: Data(payload.utf8))
        }
    }

    @Test
    func reopeningRefreshesEvenACachedCatalogAndKeepsBothSelections() async throws {
        let suite = "ModelCatalogRefreshTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let server = APIServer(name: "Router", baseURL: "https://router.invalid/api/v1",
                               selectedModel: "default", availableModels: ["retired"], type: .openrouter)
        let cached = [OpenRouterModel(id: "cached")]
        APIModelCatalogCache.storeOpenRouterModels(cached, for: server.baseURL, defaults: defaults)
        let fresh = [OpenRouterModel(id: "z/latest", name: "Preview", contextLength: 128_000),
                     OpenRouterModel(id: "a/older")]
        var fetches = 0
        let catalog = CharacterModelCatalog(defaults: defaults) { request in
            #expect(request.baseURL == "https://router.invalid")
            fetches += 1
            return fetches == 1 ? fresh : [OpenRouterModel(id: "next")]
        }
        catalog.open(server)
        #expect(catalog.models == cached)
        await catalog.refresh(server, automatic: true)
        #expect(catalog.visibleIDs(query: "", defaultModel: server.selectedModel, override: "custom") ==
                ["z/latest", "a/older", "default", "custom"])
        #expect(catalog.visibleIDs(query: "preview", defaultModel: "default", override: "custom") == ["z/latest"])
        #expect(APIModelCatalogCache.cachedOpenRouterModels(for: server.baseURL, defaults: defaults) == fresh)
        #expect(server.selectedModel == "default")
        catalog.open(server)
        #expect(catalog.models == fresh)
        await catalog.refresh(server, automatic: true)
        #expect(fetches == 2)
        #expect(catalog.models.map(\.id) == ["next"])
    }

    @Test
    func failedAndEmptyRefreshRetainTheLastGoodOpenAIList() async throws {
        let suite = "ModelCatalogRefreshTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let server = APIServer(name: "Example", baseURL: "https://models.invalid",
                               selectedModel: "saved", availableModels: ["saved"], type: .openai)
        var attempts = 0
        let catalog = CharacterModelCatalog(defaults: defaults) { _ in
            attempts += 1
            switch attempts {
            case 1: return [OpenRouterModel(id: "fresh")]
            case 2: throw URLError(.notConnectedToInternet)
            default: return []
            }
        }
        catalog.open(server)
        #expect(catalog.models.map(\.id) == ["saved"])
        await catalog.refresh(server, automatic: true)
        #expect(!catalog.refreshFailed)
        catalog.open(server)
        #expect(catalog.models.map(\.id) == ["fresh"])
        for automatic in [true, false] {
            await catalog.refresh(server, automatic: automatic)
            #expect(catalog.refreshFailed)
            #expect(!catalog.isRefreshing)
            #expect(catalog.models.map(\.id) == ["fresh"])
            #expect(APIModelCatalogCache.cachedOpenAIModels(for: server.type, baseURL: server.baseURL,
                                                            defaults: defaults) == ["fresh"])
        }
    }

    @Test
    func oldResponseCannotOverwriteNewServerOrPopulateItsCache() async throws {
        let suite = "ModelCatalogRefreshTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = APIServer(name: "A", baseURL: "https://first.invalid", selectedModel: "a", type: .openai)
        let second = APIServer(name: "B", baseURL: "https://second.invalid", selectedModel: "b", type: .openai)
        let gate = AsyncStream<Void>.makeStream()
        let catalog = CharacterModelCatalog(defaults: defaults) { request in
            if request.baseURL == first.baseURL {
                var iterator = gate.stream.makeAsyncIterator()
                _ = await iterator.next()
                return [OpenRouterModel(id: "stale")]
            }
            return [OpenRouterModel(id: "current")]
        }
        catalog.open(first)
        let pending = Task.immediate { await catalog.refresh(first, automatic: true) }
        #expect(catalog.isRefreshing)
        catalog.open(second)
        await catalog.refresh(second, automatic: true)
        gate.continuation.finish()
        await pending.value
        #expect(catalog.models.map(\.id) == ["current"])
        #expect(!catalog.refreshFailed)
        #expect(!catalog.isRefreshing)
        #expect(APIModelCatalogCache.cachedOpenAIModels(for: .openai, baseURL: first.baseURL, defaults: defaults) == nil)
        #expect(APIModelCatalogCache.cachedOpenAIModels(for: .openai, baseURL: second.baseURL, defaults: defaults) == ["current"])
    }
}
