import Foundation

/// Capture everything affecting a request before suspending the editor.
struct APIModelCatalogRequest: Equatable, Sendable {
    let type: APIType
    let baseURL: String
    let apiKey: String
    let tlsPolicy: TLSPolicy

    func hasSameEndpoint(as other: Self) -> Bool {
        type == other.type && type.canonicalBaseURL(baseURL) == other.type.canonicalBaseURL(other.baseURL)
    }

    var canAutomaticallyRefresh: Bool {
        guard let url = URL(string: type.endpoint(baseURL: baseURL, path: "models")),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return false }
        return !tlsPolicy.allowInsecureTLS || tlsPolicy.customCACertificateData?.isEmpty == false
    }

    @MainActor
    static func saved(_ server: APIServer) throws -> Self {
        let officialRouter = server.type.requiresHTTPSForOfficialOpenRouter(baseURL: server.baseURL)
        return Self(
            type: server.type,
            baseURL: server.type.canonicalBaseURL(server.baseURL),
            apiKey: try server.readAPIKeyFromKeychain() ?? "",
            tlsPolicy: officialRouter ? .strict : server.tlsPolicy
        )
    }

    func makeOpenAIModelsRequest() throws -> URLRequest {
        let endpoint = type.endpoint(baseURL: baseURL, path: "models")
        guard let url = URL(string: endpoint), type.isSecureTransportURL(url, baseURL: baseURL) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let token = APIAuthorization.bearerHeaderValue(apiKey: apiKey, for: url) {
            request.setValue(token, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func fetchOpenAIModels() async throws -> [String] {
        try await fetchModels().map(\.id)
    }

    func fetchModels() async throws -> [OpenRouterModel] {
        if type == .openrouter {
            return try await OpenRouterModelCatalogService.fetchModels(
                baseURL: baseURL, apiKey: apiKey, tlsPolicy: tlsPolicy
            )
        }
        let request = try makeOpenAIModelsRequest()
        let session = TLSSessionFactory.makeSession(policy: tlsPolicy)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await APIResponseReader.data(
            for: request, session: session, maximumByteCount: 16 * 1_024 * 1_024
        )
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else {
            throw APIStreamError.providerFailure(statusCode: (response as? HTTPURLResponse)?.statusCode)
        }

        return try JSONDecoder().decode(OpenRouterModelList.self, from: data).data
    }
}
