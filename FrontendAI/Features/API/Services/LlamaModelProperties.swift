import Foundation

struct LlamaModelProperties: Decodable {
    private struct Template: Decodable {
        let levels: [String]?
        let rejected: [String]?

        enum CodingKeys: String, CodingKey {
            case levels = "reasoning_effort_levels"
            case rejected = "reasoning_effort_rejected"
        }
    }

    private struct Settings: Decodable {
        let nCtx: Int?

        enum CodingKeys: String, CodingKey { case nCtx = "n_ctx" }
    }

    private let template: Template?
    private let settings: Settings?
    private struct Modalities: Decodable { let vision: Bool? }
    private let modalities: Modalities?

    enum CodingKeys: String, CodingKey {
        case template = "chat_template_caps"
        case settings = "default_generation_settings"
        case modalities
    }

    var capabilities: ModelCapabilities {
        let rejected = Set(template?.rejected ?? [])
        let levels = template?.levels ?? (rejected.isEmpty ? nil : APIThinkingEffort.allCases.compactMap(\.reasoningEffortValue))
        return ModelCapabilities(levels: levels?.filter { !rejected.contains($0) }, contextLength: settings?.nCtx,
                                 inputModalities: modalities?.vision.map { $0 ? ["text", "image"] : ["text"] })
    }
}

extension APIModelCatalogRequest {
    func makePropertiesRequest(modelID: String) throws -> URLRequest {
        let root = type.canonicalBaseURL(baseURL)
        guard type == .openai, !type.requiresHTTPSForOfficialEndpoint(baseURL: root),
              !modelID.isEmpty, var components = URLComponents(string: root),
              ["https", "http"].contains(components.scheme), components.host?.isEmpty == false,
              components.user == nil, components.password == nil, components.query == nil, components.fragment == nil,
              !tlsPolicy.allowInsecureTLS || tlsPolicy.customCACertificateData?.isEmpty == false else {
            throw URLError(.badURL)
        }
        // A single-model server ignores the query. A router uses it to address
        // just the selected model, even when the ID contains a slash or plus.
        components.percentEncodedPath += "/props"
        components.queryItems = [URLQueryItem(name: "model", value: modelID)]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = APIAuthorization.bearerHeaderValue(apiKey: apiKey, for: url) {
            request.setValue(token, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func fetchProperties(modelID: String) async throws -> ModelCapabilities {
        let request = try makePropertiesRequest(modelID: modelID)
        let session = TLSSessionFactory.makeSession(policy: tlsPolicy)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await APIResponseReader.data(
            for: request, session: session, maximumByteCount: 2 * 1_024 * 1_024
        )
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch response.statusCode {
        case 200..<300:
            return try JSONDecoder().decode(LlamaModelProperties.self, from: data).capabilities
        case 404, 405, 501:
            // A compatible server without /props should not be probed on every visit.
            return ModelCapabilities()
        default:
            throw APIStreamError.providerFailure(statusCode: response.statusCode)
        }
    }
}
