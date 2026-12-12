import Foundation

enum OpenRouterBalanceState {
    case noActiveOpenRouter
    case missingKey
    case loading
    case loaded(OpenRouterBalanceSnapshot)
    case failed(String)
    case refreshFailed(OpenRouterBalanceSnapshot, String)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    var snapshot: OpenRouterBalanceSnapshot? {
        switch self {
        case .loaded(let snapshot), .refreshFailed(let snapshot, _): snapshot
        default: nil
        }
    }

    var detailMessage: String? {
        switch self {
        case .noActiveOpenRouter: "Select an OpenRouter server in Manage API Servers."
        case .missingKey: "Add an API key in Manage API Servers to check your balance."
        case .loading: "Checking balance…"
        case .loaded(let snapshot): snapshot.balance == nil ? "Remaining balance unavailable." : nil
        case .failed(let message), .refreshFailed(_, let message): message
        }
    }

    var canRefresh: Bool {
        switch self {
        case .loaded, .failed, .refreshFailed: true
        default: false
        }
    }
}
