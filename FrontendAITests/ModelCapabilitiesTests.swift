import Foundation
import Testing
@testable import FrontendAI

@MainActor
struct ModelCapabilitiesTests {
    private let request = APIModelCatalogRequest(type: .openai, baseURL: "https://Example.invalid/Home/v1/",
                                                 apiKey: "test", tlsPolicy: .strict)

    @Test
    func routerLevelsRespectMandatoryNullMissingAndOrderAfterCaching() throws {
        let data = Data("""
        {"data":[
          {"id":"fixed","context_length":4096,"reasoning":{"mandatory":true,"default_effort":"low",
             "supported_efforts":["high","low","low","none","unsupported"]}},
          {"id":"all","reasoning":{"supported_efforts":null}},
          {"id":"required","reasoning":{"mandatory":true,"supported_efforts":null}},
          {"id":"toggle","reasoning":{"default_enabled":true}},
          {"id":"no-reasoning","supported_parameters":["temperature"]},
          {"id":"limited","reasoning":{"supported_efforts":["minimal","none"]}}
        ]}
        """.utf8)
        let models = try JSONDecoder().decode(OpenRouterModelList.self, from: data).data
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = "https://openrouter.ai"
        APIModelCatalogCache.storeOpenRouterModels(models, for: url, defaults: defaults)
        let store = ModelCapabilitiesStore(defaults: defaults)
        func options(_ id: String) throws -> ModelCapabilities {
            try #require(store.cached(.init(type: .openrouter, baseURL: url, modelID: id)))
        }
        let fixed = try options("fixed")
        #expect(fixed.contextLength == 4096)
        #expect(fixed.efforts == [.automatic, .low, .high])
        #expect(fixed.defaultEffort == "low")
        #expect(fixed.resolved(.none) == .automatic)
        #expect(fixed.resolved(.high) == .high)
        #expect(try options("all").efforts == APIThinkingEffort.allCases)
        #expect(try options("required").efforts == APIThinkingEffort.allCases.filter { $0 != .none })
        #expect(try options("toggle").efforts == [.automatic])
        #expect(try options("no-reasoning").efforts == [.automatic])
        #expect(try options("limited").efforts == [.automatic, .none, .minimal])
    }

    @Test
    func llamaPropertiesIncludeActiveWindowAndRemoveRejectedLevels() throws {
        let data = Data("""
        {"default_generation_settings":{"n_ctx":8192},"chat_template_caps":{
          "reasoning_effort_levels":["high","medium","low","xhigh"],"reasoning_effort_rejected":["medium"]
        }}
        """.utf8)
        let props = try JSONDecoder().decode(LlamaModelProperties.self, from: data).capabilities
        #expect(props.efforts == [.automatic, .low, .high, .xhigh])
        #expect(props.contextLength == 8192)
        let empty = Data(#"{"chat_template_caps":{"reasoning_effort_levels":[]}}"#.utf8)
        let old = Data(#"{"default_generation_settings":{"n_ctx":0},"chat_template_caps":{}}"#.utf8)
        #expect(try JSONDecoder().decode(LlamaModelProperties.self, from: empty).capabilities.efforts == [.automatic])
        let oldProps = try JSONDecoder().decode(LlamaModelProperties.self, from: old).capabilities
        #expect(oldProps.efforts == APIThinkingEffort.allCases)
        #expect(oldProps.contextLength == nil)
    }

    @Test
    func requestPreservesProxyPathModelIDAndTransportPolicy() throws {
        let id = "ggml-org/Some Model+v1:Q4&other=1#id"
        let props = try request.makePropertiesRequest(modelID: id)
        #expect(props.url?.path == "/Home/props")
        #expect(props.url?.host == "example.invalid")
        let url = try #require(props.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems == [URLQueryItem(name: "model", value: id)])
        #expect(components.percentEncodedQuery?.contains("%2B") == true)
        #expect(props.value(forHTTPHeaderField: "Authorization") == "Bearer test")
        let proxy = APIModelCatalogRequest(type: .openai, baseURL: "https://example.invalid/tenant%2Fname/v1",
                                            apiKey: "test", tlsPolicy: .strict)
        #expect(try proxy.makePropertiesRequest(modelID: "m").url?.absoluteString == "https://example.invalid/tenant%2Fname/props?model=m")
        let local = APIModelCatalogRequest(type: .openai, baseURL: "http://localhost:8080",
                                            apiKey: "test", tlsPolicy: .strict)
        #expect(try local.makePropertiesRequest(modelID: id).value(forHTTPHeaderField: "Authorization") == nil)
        let official = APIModelCatalogRequest(type: .openai, baseURL: "https://api.openai.com",
                                               apiKey: "test", tlsPolicy: .strict)
        #expect(throws: URLError.self) { try official.makePropertiesRequest(modelID: id) }
    }

    @Test
    func propertiesFetchOnceEvenAcrossConcurrentSelectionsAndRestarts() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var calls: [String] = []
        let gate = AsyncStream<Void>.makeStream()
        let store = ModelCapabilitiesStore(defaults: defaults, fetchProperties: { _, model in
            calls.append(model)
            if model == "a" {
                var iterator = gate.stream.makeAsyncIterator()
                _ = await iterator.next()
            }
            return ModelCapabilities(levels: model == "a" ? ["low"] : [], contextLength: 1024)
        })
        let a = ModelCapabilitiesStore.Key(type: .openai, baseURL: "https://example.invalid/Home", modelID: "a")
        let b = ModelCapabilitiesStore.Key(type: .openai, baseURL: request.baseURL, modelID: "b")
        let first = Task.immediate { await store.load(a) { request } }
        let repeatVisit = Task.immediate { await store.load(a) { request } }
        first.cancel()
        let second = await store.load(b) { request }
        #expect(second?.efforts == [.automatic])
        #expect(store.forGeneration(a).resolved(.max) == .automatic)
        gate.continuation.finish()
        #expect(await repeatVisit.value?.efforts == [.automatic, .low])
        #expect(await first.value?.contextLength == 1024)
        #expect(await store.load(b) { request } == second)
        #expect(calls.sorted() == ["a", "b"])
        let reopened = ModelCapabilitiesStore(defaults: defaults, fetchProperties: { _, _ in
            Issue.record("A cached model must never cause a new request")
            return ModelCapabilities()
        })
        #expect(await reopened.load(a) { request }?.efforts == [.automatic, .low])
        #expect(await reopened.load(b) { request } == second)
        #expect(reopened.cached(.init(type: .openai, baseURL: "https://other.invalid", modelID: "a")) == nil)
        #expect(reopened.cached(.init(type: .openai, baseURL: "https://example.invalid/home", modelID: "a")) == nil)
    }

    @Test
    func routerReusesOneCatalogForEverySelectedModel() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let router = APIModelCatalogRequest(type: .openrouter, baseURL: "https://openrouter.ai",
                                            apiKey: "", tlsPolicy: .strict)
        var calls = 0
        let store = ModelCapabilitiesStore(defaults: defaults, fetchModels: { _ in
            calls += 1
            return [OpenRouterModel(id: "a", contextLength: 2000), OpenRouterModel(id: "b", contextLength: 4000)]
        })
        for id in ["a", "b", "a"] {
            let key = ModelCapabilitiesStore.Key(type: .openrouter, baseURL: router.baseURL, modelID: id)
            let result = await store.load(key) { router }
            #expect(result?.contextLength == (id == "a" ? 2000 : 4000))
        }
        #expect(calls == 1)
    }

    @Test
    func legacyCatalogIsUpgradedOnceAndManualCatalogChangesTakeEffect() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let router = APIModelCatalogRequest(type: .openrouter, baseURL: "https://openrouter.ai",
                                            apiKey: "", tlsPolicy: .strict)
        let key = ModelCapabilitiesStore.Key(type: .openrouter, baseURL: router.baseURL, modelID: "saved")
        APIModelCatalogCache.storeOpenRouterModels([OpenRouterModel(id: "saved")], for: router.baseURL, defaults: defaults)
        let storageKey = try #require(defaults.persistentDomain(forName: suite)?.keys.first)
        let legacy = Data(#"{"models":[{"id":"saved","supported_parameters":["reasoning"]}],"cachedAt":0}"#.utf8)
        defaults.set(legacy, forKey: storageKey)
        var calls = 0
        let store = ModelCapabilitiesStore(defaults: defaults, fetchModels: { _ in
            calls += 1
            let data = Data(#"{"data":[{"id":"saved","reasoning":{"supported_efforts":["high"]}}]}"#.utf8)
            return try JSONDecoder().decode(OpenRouterModelList.self, from: data).data
        })
        #expect(store.cached(key) == nil)
        #expect(store.forGeneration(key).resolved(.none) == .automatic)
        #expect(await store.load(key) { router }?.resolved(.high) == .high)
        #expect(await store.load(key) { router }?.efforts == [.automatic, .high])
        APIModelCatalogCache.storeOpenRouterModels([OpenRouterModel(id: "saved")], for: router.baseURL, defaults: defaults)
        #expect(store.forGeneration(key).resolved(.high) == .automatic)
        #expect(calls == 1)
    }

    @Test
    func failureCanRetryAndIncompatibleOverridesAreNeverSent() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let server = APIServer(name: "Example", baseURL: request.baseURL, selectedModel: "model",
                               type: .openai, thinkingEffort: .max)
        let key = ModelCapabilitiesStore.Key(server: server, modelID: "model")
        var count = 0
        let store = ModelCapabilitiesStore(defaults: defaults, fetchProperties: { _, _ in
            count += 1
            if count == 1 { throw URLError(.notConnectedToInternet) }
            return ModelCapabilities(levels: ["high"])
        })
        #expect(await store.load(key) { request } == nil)
        let properties = await store.load(key) { request }
        #expect(count == 2)
        #expect(CharacterGenerationSettings.resolvedThinkingEffort(
            for: nil, botID: nil, server: server, capabilities: properties, defaults: defaults
        ) == .automatic)
        #expect(server.thinkingEffort == .max)
    }
}
