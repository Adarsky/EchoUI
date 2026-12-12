import CryptoKit
import Foundation
import Observation

@MainActor
final class OpenRouterBalanceCache {
    private struct Identity: Equatable {
        let baseURL: String
        let keyDigest: SHA256.Digest
        let allowsCustomTLS: Bool
        let customCA: Data?

        init(baseURL: String, apiKey: String, tlsPolicy: TLSPolicy) {
            self.baseURL = baseURL
            keyDigest = SHA256.hash(data: Data(apiKey.utf8))
            allowsCustomTLS = tlsPolicy.allowInsecureTLS
            customCA = tlsPolicy.customCACertificateData
        }
    }

    private var records: [UUID: (identity: Identity, record: OpenRouterBalanceRecord)] = [:]

    func record(serverID: UUID, baseURL: String, apiKey: String, tlsPolicy: TLSPolicy) -> OpenRouterBalanceRecord {
        let identity = Identity(baseURL: baseURL, apiKey: apiKey, tlsPolicy: tlsPolicy)
        if let existing = records[serverID], existing.identity == identity {
            return existing.record
        }
        let record = OpenRouterBalanceRecord()
        records[serverID] = (identity, record)
        return record
    }
}

@MainActor
@Observable
final class OpenRouterBalanceRecord {
    private(set) var snapshot: OpenRouterBalanceSnapshot?
    private(set) var lastUpdated: Date?
    private(set) var errorMessage: String?
    private(set) var refreshRevision = 0
    private var retryAfter: Date?
    private var request: Task<Void, Never>?

    var isRefreshing: Bool { request != nil }

    func refresh(
        force: Bool = false,
        now: @escaping () -> Date = Date.init,
        fetch: @escaping @MainActor () async throws -> OpenRouterBalanceSnapshot
    ) async {
        if let request {
            await request.value
            return
        }
        if !force, let retryAfter, now() < retryAfter { return }

        refreshRevision += 1
        let request = Task {
            do {
                snapshot = try await fetch()
                let checked = now()
                lastUpdated = checked
                retryAfter = checked.addingTimeInterval(5 * 60)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
                retryAfter = now().addingTimeInterval(30)
            }
            self.request = nil
        }
        self.request = request
        await request.value
    }
}
