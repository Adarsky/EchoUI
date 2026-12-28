import Foundation

struct OpenRouterModel: Codable, Equatable, Identifiable, Sendable {
    struct Architecture: Codable, Equatable, Sendable {
        let modality: String?
        let inputModalities: [String]?
        let outputModalities: [String]?

        init(
            modality: String? = nil,
            inputModalities: [String]? = nil,
            outputModalities: [String]? = nil
        ) {
            self.modality = modality
            self.inputModalities = inputModalities
            self.outputModalities = outputModalities
        }

        private enum CodingKeys: String, CodingKey {
            case modality
            case inputModalities = "input_modalities"
            case outputModalities = "output_modalities"
        }
    }

    let id: String
    let created: Int?
    let name: String?
    let description: String?
    let contextLength: Int?
    let architecture: Architecture?
    let supportedParameters: [String]?
    let reasoning: Reasoning?

    init(
        id: String,
        created: Int? = nil,
        name: String? = nil,
        description: String? = nil,
        contextLength: Int? = nil,
        architecture: Architecture? = nil,
        supportedParameters: [String]? = nil,
        reasoning: Reasoning? = nil
    ) {
        self.id = id
        self.created = created
        self.name = name
        self.description = description
        self.contextLength = contextLength
        self.architecture = architecture
        self.supportedParameters = supportedParameters
        self.reasoning = reasoning
    }

    fileprivate enum CodingKeys: String, CodingKey {
        case id
        case created
        case name
        case description
        case contextLength = "context_length"
        case architecture
        case supportedParameters = "supported_parameters"
        case reasoning
    }

    var normalizedDescription: String? {
        guard let description else { return nil }
        let normalized = description
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    var modalityDisplayText: String? {
        if let modality = architecture?.modality?.trimmingCharacters(in: .whitespacesAndNewlines),
           !modality.isEmpty {
            return modality.replacingOccurrences(of: "->", with: " -> ")
        }

        guard
            let inputModalities = architecture?.inputModalities,
            let outputModalities = architecture?.outputModalities,
            !inputModalities.isEmpty,
            !outputModalities.isEmpty
        else {
            return nil
        }

        return "\(inputModalities.joined(separator: ", ")) -> \(outputModalities.joined(separator: ", "))"
    }

    var companyIconAssetName: String? {
        OpenRouterModelCompanyIcon.assetName(forModelID: id, modelName: name)
    }

    var supportsReasoningEffort: Bool {
        if let reasoning { return !reasoning.supportedEfforts.isEmpty }
        return supportedParameters?.contains { parameter in
            parameter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "reasoning"
        } ?? false
    }
}

private enum OpenRouterModelCompanyIcon {
    private static let providerAssetNames: [String: String] = [
        "anthropic": "AICompanyAnthropic",
        "apple": "AICompanyApple",
        "claude": "AICompanyClaude",
        "cohere": "AICompanyCohere",
        "deepseek": "AICompanyDeepSeek",
        "gemini": "AICompanyGemini",
        "google": "AICompanyGoogle",
        "google-ai-studio": "AICompanyGoogle",
        "grok": "AICompanyGrok",
        "huggingface": "AICompanyHuggingFace",
        "huggingfaceh4": "AICompanyHuggingFace",
        "hf": "AICompanyHuggingFace",
        "hunyuan": "AICompanyHunyuan",
        "ibm": "AICompanyIBM",
        "liquid": "AICompanyLiquid",
        "liquidai": "AICompanyLiquid",
        "meta": "AICompanyMeta",
        "meta-llama": "AICompanyMeta",
        "microsoft": "AICompanyMicrosoft",
        "minimax": "AICompanyMinimax",
        "mistral": "AICompanyMistral",
        "mistralai": "AICompanyMistral",
        "moonshot": "AICompanyMoonshot",
        "moonshotai": "AICompanyMoonshot",
        "nvidia": "AICompanyNvidia",
        "openai": "AICompanyOpenAI",
        "openrouter": "AICompanyOpenRouter",
        "perplexity": "AICompanyPerplexity",
        "qwen": "AICompanyQwen",
        "x-ai": "AICompanyXAI",
        "xai": "AICompanyXAI",
        "z-ai": "AICompanyZAI",
        "zai": "AICompanyZAI"
    ]

    private static let tokenAssetNames: [(token: String, assetName: String)] = [
        ("anthropic", "AICompanyAnthropic"),
        ("claude", "AICompanyClaude"),
        ("cohere", "AICompanyCohere"),
        ("deepseek", "AICompanyDeepSeek"),
        ("gemini", "AICompanyGemini"),
        ("google", "AICompanyGoogle"),
        ("grok", "AICompanyGrok"),
        ("huggingface", "AICompanyHuggingFace"),
        ("hunyuan", "AICompanyHunyuan"),
        ("liquid", "AICompanyLiquid"),
        ("llama", "AICompanyMeta"),
        ("meta", "AICompanyMeta"),
        ("microsoft", "AICompanyMicrosoft"),
        ("minimax", "AICompanyMinimax"),
        ("mistral", "AICompanyMistral"),
        ("moonshot", "AICompanyMoonshot"),
        ("kimi", "AICompanyMoonshot"),
        ("nvidia", "AICompanyNvidia"),
        ("openai", "AICompanyOpenAI"),
        ("openrouter", "AICompanyOpenRouter"),
        ("perplexity", "AICompanyPerplexity"),
        ("qwen", "AICompanyQwen"),
        ("x-ai", "AICompanyXAI"),
        ("xai", "AICompanyXAI"),
        ("z-ai", "AICompanyZAI"),
        ("zai", "AICompanyZAI")
    ]

    static func assetName(forModelID modelID: String, modelName: String?) -> String? {
        let normalizedID = normalizedSearchText(modelID)
        if let provider = normalizedID.split(separator: "/", maxSplits: 1).first.map(String.init),
           let assetName = providerAssetNames[provider] {
            return assetName
        }

        var searchableText = normalizedID
        if let modelName {
            searchableText += " \(normalizedSearchText(modelName))"
        }

        return tokenAssetNames.first { searchableText.contains($0.token) }?.assetName
    }

    private static func normalizedSearchText(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
    }
}

struct OpenRouterModelList: Decodable, Equatable, Sendable {
    let data: [OpenRouterModel]

    // Both catalog endpoints use a data array. Custom endpoints sometimes
    // return null or differently typed metadata. Keep every usable ID.
    private struct Row: Decodable {
        let model: OpenRouterModel?

        private typealias Keys = OpenRouterModel.CodingKeys

        init(from decoder: Decoder) throws {
            guard let values = try? decoder.container(keyedBy: Keys.self),
                  let id = try? values.decode(String.self, forKey: .id).trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty else {
                model = nil
                return
            }
            func integer(_ key: Keys) -> Int? {
                if let value = try? values.decode(Int.self, forKey: key) { return value }
                return (try? values.decode(String.self, forKey: key)).flatMap(Int.init)
            }
            // Some compatible servers put input_modalities directly on the model.
            // Preserve explicit restrictions from the provider's nested metadata.
            var architecture = try? values.decodeIfPresent(OpenRouterModel.Architecture.self, forKey: .architecture)
            if architecture?.inputModalities == nil, architecture?.modality == nil,
               let flat = try? OpenRouterModel.Architecture(from: decoder),
               flat.inputModalities != nil || flat.modality != nil {
                architecture = flat
            }
            model = OpenRouterModel(
                id: id, created: integer(.created),
                name: try? values.decodeIfPresent(String.self, forKey: .name),
                description: try? values.decodeIfPresent(String.self, forKey: .description),
                contextLength: integer(.contextLength),
                architecture: architecture,
                supportedParameters: try? values.decodeIfPresent([String].self, forKey: .supportedParameters),
                reasoning: try? values.decodeIfPresent(OpenRouterModel.Reasoning.self, forKey: .reasoning)
            )
        }
    }

    private enum CodingKeys: CodingKey { case data }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try container.decode([Row].self, forKey: .data)
        var seen = Set<String>()
        // Swift's stable sort preserves provider order for ties and undated entries.
        data = rows.compactMap(\.model)
            .sorted { ($0.created ?? .min) > ($1.created ?? .min) }
            .filter { seen.insert($0.id).inserted }
        guard !data.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .data, in: container, debugDescription: "No valid models")
        }
    }
}

enum APIModelCatalogCache {
    private struct OpenAIModelsEntry: Codable, Equatable {
        let models: [String]
        let cachedAt: Date
        var inputs: [String: [String]]?
    }

    private struct OpenRouterModelsEntry: Codable, Equatable {
        let models: [OpenRouterModel]
        let cachedAt: Date
        // Catalogs saved before effort discovery only contain parameter names.
        var includesReasoningMetadata: Bool?
    }

    private static let openAIModelsKeyPrefix = "apiModelCatalog.openAIModels.v2."
    private static let openRouterModelsKeyPrefix = "apiModelCatalog.openRouterModels.v2."

    static func cachedOpenAIModels(
        for type: APIType,
        baseURL: String,
        defaults: UserDefaults = .standard
    ) -> [String]? {
        guard let key = cacheKey(prefix: openAIModelsKeyPrefix, type: type, baseURL: baseURL),
              let data = defaults.data(forKey: key),
              let entry = try? JSONDecoder().decode(OpenAIModelsEntry.self, from: data),
              !entry.models.isEmpty else {
            return nil
        }

        return entry.models
    }

    static func openAIInputs(model: String, baseURL: String, defaults: UserDefaults) -> [String]? {
        guard let key = cacheKey(prefix: openAIModelsKeyPrefix, type: .openai, baseURL: baseURL),
              let data = defaults.data(forKey: key),
              let entry = try? JSONDecoder().decode(OpenAIModelsEntry.self, from: data) else { return nil }
        return entry.inputs?[model]
    }

    static func storeOpenAIModels(
        _ models: [String],
        for type: APIType,
        baseURL: String,
        metadata: [OpenRouterModel] = [],
        defaults: UserDefaults = .standard
    ) {
        guard let key = cacheKey(prefix: openAIModelsKeyPrefix, type: type, baseURL: baseURL) else {
            return
        }

        guard !models.isEmpty else {
            defaults.removeObject(forKey: key)
            return
        }

        var inputs: [String: [String]] = [:]
        for model in metadata { inputs[model.id] = model.inputTypes }
        let entry = OpenAIModelsEntry(models: models, cachedAt: Date(), inputs: inputs.isEmpty ? nil : inputs)
        if let data = try? JSONEncoder().encode(entry) {
            defaults.set(data, forKey: key)
        }
    }

    static func cachedOpenRouterModels(
        for baseURL: String,
        defaults: UserDefaults = .standard,
        requireReasoningMetadata: Bool = false
    ) -> [OpenRouterModel]? {
        guard let data = openRouterCatalogData(for: baseURL, defaults: defaults) else { return nil }
        return decodeOpenRouterCatalog(data, requireReasoningMetadata: requireReasoningMetadata)
    }

    static func openRouterCatalogData(for baseURL: String, defaults: UserDefaults) -> Data? {
        guard let key = cacheKey(prefix: openRouterModelsKeyPrefix, type: .openrouter, baseURL: baseURL) else { return nil }
        return defaults.data(forKey: key)
    }

    static func decodeOpenRouterCatalog(_ data: Data, requireReasoningMetadata: Bool) -> [OpenRouterModel]? {
        guard let entry = try? JSONDecoder().decode(OpenRouterModelsEntry.self, from: data),
              !requireReasoningMetadata || entry.includesReasoningMetadata == true,
              !entry.models.isEmpty else { return nil }
        return entry.models
    }

    static func storeOpenRouterModels(
        _ models: [OpenRouterModel],
        for baseURL: String,
        defaults: UserDefaults = .standard
    ) {
        guard let key = cacheKey(prefix: openRouterModelsKeyPrefix, type: .openrouter, baseURL: baseURL) else {
            return
        }

        guard !models.isEmpty else {
            defaults.removeObject(forKey: key)
            return
        }

        let entry = OpenRouterModelsEntry(models: models, cachedAt: Date(), includesReasoningMetadata: true)
        if let data = try? JSONEncoder().encode(entry) {
            defaults.set(data, forKey: key)
        }
    }

    private static func cacheKey(prefix: String, type: APIType, baseURL: String) -> String? {
        let normalizedBaseURL = type.canonicalBaseURL(baseURL)

        guard !normalizedBaseURL.isEmpty else { return nil }

        let encodedBaseURL = Data(normalizedBaseURL.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")

        return "\(prefix)\(type.rawValue).\(encodedBaseURL)"
    }
}

enum OpenRouterModelCatalogServiceError: LocalizedError {
    case invalidURL(String)
    case insecureTransportRequired
    case invalidResponse
    case invalidPayload
    case server(statusCode: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid OpenRouter model URL."
        case .insecureTransportRequired:
            return "Official OpenRouter endpoints must use HTTPS."
        case .invalidResponse:
            return "Invalid response from OpenRouter."
        case .invalidPayload:
            return "OpenRouter returned an unexpected model list."
        case let .server(statusCode, message):
            if let message, !message.isEmpty {
                return "OpenRouter error \(statusCode): \(message)"
            }
            return "OpenRouter error \(statusCode)."
        }
    }
}

enum OpenRouterModelCatalogService {
    static func makeModelsRequest(
        baseURL: String,
        apiKey: String?
    ) throws -> URLRequest {
        let endpoint = APIType.openrouter.endpoint(baseURL: baseURL, path: "models")
        guard let url = URL(string: endpoint) else {
            throw OpenRouterModelCatalogServiceError.invalidURL(endpoint)
        }
        guard APIType.openrouter.isSecureTransportURL(url, baseURL: baseURL) else {
            throw OpenRouterModelCatalogServiceError.insecureTransportRequired
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.applyOpenRouterAttributionHeaders()

        if let bearerToken = APIAuthorization.bearerHeaderValue(apiKey: apiKey, for: url) {
            request.setValue(bearerToken, forHTTPHeaderField: "Authorization")
        }

        return request
    }

    static func fetchModels(
        baseURL: String,
        apiKey: String?,
        tlsPolicy: TLSPolicy = .strict
    ) async throws -> [OpenRouterModel] {
        let request = try makeModelsRequest(baseURL: baseURL, apiKey: apiKey)

        let session = TLSSessionFactory.makeSession(policy: tlsPolicy)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await APIResponseReader.data(
            for: request, session: session, maximumByteCount: 16 * 1_024 * 1_024
        )
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenRouterModelCatalogServiceError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw OpenRouterModelCatalogServiceError.server(
                statusCode: httpResponse.statusCode,
                message: OpenRouterHTTPError.message(statusCode: httpResponse.statusCode, data: data)
            )
        }

        do {
            return try JSONDecoder().decode(OpenRouterModelList.self, from: data).data
        } catch {
            throw OpenRouterModelCatalogServiceError.invalidPayload
        }
    }

    static func search(_ models: [OpenRouterModel], matching query: String) -> [OpenRouterModel] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedQuery.isEmpty else { return [] }

        let prefixMatches = models.filter { model in
            model.id.lowercased().hasPrefix(normalizedQuery)
        }
        let prefixMatchIDs = Set(prefixMatches.map(\.id))
        let containsMatches = models.filter { model in
            guard !prefixMatchIDs.contains(model.id) else { return false }
            if model.id.lowercased().contains(normalizedQuery) {
                return true
            }
            return model.name?.lowercased().contains(normalizedQuery) == true
        }

        return prefixMatches + containsMatches
    }

    static func containsModel(id: String, in models: [OpenRouterModel]) -> Bool {
        models.contains { $0.id == id }
    }

    static func requiresOfficialCatalogValidation(baseURL: String) -> Bool {
        APIType.openrouter.requiresHTTPSForOfficialOpenRouter(baseURL: baseURL)
    }
}
