import SwiftData
import SwiftUI

struct OpenRouterSettingsBalanceRow: View {
    let server: APIServer
    let cache: OpenRouterBalanceCache
    let record: OpenRouterBalanceRecord

    @Environment(\.modelContext) private var modelContext
    @State private var resolvedRecord: OpenRouterBalanceRecord?
    @State private var missingKey = false

    private var currentRecord: OpenRouterBalanceRecord { resolvedRecord ?? record }

    private var state: OpenRouterBalanceState {
        if missingKey { return .missingKey }
        if let snapshot = currentRecord.snapshot {
            if let message = currentRecord.errorMessage { return .refreshFailed(snapshot, message) }
            return .loaded(snapshot)
        }
        if let message = currentRecord.errorMessage { return .failed(message) }
        return .loading
    }

    var body: some View {
        OpenRouterBalancePanel(
            state: state,
            lastUpdated: currentRecord.lastUpdated,
            isRefreshing: currentRecord.isRefreshing,
            refreshRevision: currentRecord.refreshRevision,
            load: { await refresh(force: false) }
        ) {
            await refresh(force: true)
        }
    }

    private func refresh(force: Bool) async {
        guard !Task.isCancelled else { return }
        if server.migrateAPIKeyToKeychainIfNeeded() {
            try? modelContext.save()
        }
        guard let apiKey = server.apiKey, !apiKey.isEmpty else {
            missingKey = true
            return
        }
        missingKey = false
        let baseURL = server.baseURL
        let policy = server.tlsPolicy
        let account = cache.record(serverID: server.uuid, baseURL: baseURL, apiKey: apiKey, tlsPolicy: policy)
        resolvedRecord = account
        await account.refresh(force: force) {
            try await OpenRouterBalanceService.fetchBalance(baseURL: baseURL, apiKey: apiKey, tlsPolicy: policy)
        }
    }
}
