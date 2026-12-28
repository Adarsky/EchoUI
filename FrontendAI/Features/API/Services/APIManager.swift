import Foundation
import SwiftData
import SwiftUI

@MainActor
class APIManager: ObservableObject {
    let balanceCache = OpenRouterBalanceCache()
    let characterModelCatalog: CharacterModelCatalog
    let modelCapabilities: ModelCapabilitiesStore
    let replySessions: ChatReplySessions
    let compactor: ChatCompactor

    @Published var selectedServer: APIServer? {
        didSet {
            if oldValue !== selectedServer { characterModelCatalog.reset() }
            selectedServerUUID = selectedServer?.uuid.uuidString ?? ""
        }
    }

    @AppStorage("selectedServerUUID") private var selectedServerUUID: String = ""

    init(
        defaults: UserDefaults = .standard,
        replySessions: ChatReplySessions? = nil,
        compactor: ChatCompactor = ChatCompactor(),
        fetchProperties: @escaping (APIModelCatalogRequest, String) async throws -> ModelCapabilities = {
            try await $0.fetchProperties(modelID: $1)
        },
        fetchModels: @escaping (APIModelCatalogRequest) async throws -> [OpenRouterModel] = { try await $0.fetchModels() }
    ) {
        self.replySessions = replySessions ?? ChatReplySessions()
        self.compactor = compactor
        _selectedServerUUID = AppStorage(wrappedValue: "", "selectedServerUUID", store: defaults)
        characterModelCatalog = CharacterModelCatalog(defaults: defaults, fetch: fetchModels)
        modelCapabilities = ModelCapabilitiesStore(defaults: defaults, fetchProperties: fetchProperties, fetchModels: fetchModels)
    }

    func restoreLastSelectedServer(from servers: [APIServer]) {
        guard let uuid = UUID(uuidString: selectedServerUUID) else { return }
        if let server = servers.first(where: { $0.uuid == uuid }) {
            selectedServer = server
        }
    }

    func ping(server: APIServer, modelContext: ModelContext) async {
        let status = await Self.evaluateConnectionStatus(for: server)
        server.updateConnectionStatus(status)
        try? modelContext.save()
    }

    static func evaluateConnectionStatus(for server: APIServer) async -> APIConnectionStatus {
        _ = server.migrateAPIKeyToKeychainIfNeeded()
        let endpoint = server.type.endpoint(baseURL: server.baseURL, path: "models")
        
        guard let url = URL(string: endpoint) else { return .offline }
        
        var request = URLRequest(url: url)

        if server.type == .openrouter {
            request.applyOpenRouterAttributionHeaders()
        }
        
        if let bearerToken = APIAuthorization.bearerHeaderValue(apiKey: server.apiKey, for: url) {
            request.addValue(bearerToken, forHTTPHeaderField: "Authorization")
        }
        
        do {
            let session = TLSSessionFactory.makeSession(policy: server.tlsPolicy)
            defer { session.invalidateAndCancel() }
            // A status probe only needs the headers, not the entire model list.
            let (stream, response) = try await session.bytes(for: request)
            defer { stream.task.cancel() }
            guard let httpResponse = response as? HTTPURLResponse else {
                return .offline
            }
            return APIConnectionStatusMapper.status(forHTTPStatusCode: httpResponse.statusCode)
        } catch {
            return .offline
        }
    }
}
