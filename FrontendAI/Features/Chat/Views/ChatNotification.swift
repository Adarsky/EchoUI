import Foundation
import Observation

struct ChatNotification: Identifiable, Equatable {
    enum Kind {
        case success
        case error
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let message: String?
    let symbolName: String

    static var copied: Self {
        Self(kind: .success, title: "Copied to clipboard", message: nil, symbolName: "checkmark")
    }

    static var newChat: Self {
        Self(kind: .success, title: "New chat started", message: nil, symbolName: "square.and.pencil")
    }

    static var branched: Self {
        Self(kind: .success, title: "Chat branched", message: nil, symbolName: "arrow.triangle.branch")
    }

    static func error(_ title: String, message: String) -> Self {
        Self(kind: .error, title: title, message: message, symbolName: "exclamationmark")
    }
}

/// Local to a single chat or sheet. Bursts of confirmations must never evict a save error.
@MainActor
@Observable
final class ChatToasts {
    private(set) var items: [ChatNotification] = []

    func show(_ toast: ChatNotification) {
        items.removeAll {
            $0.id == toast.id || (toast.kind == .error && $0.kind == .error
                && $0.title == toast.title && $0.message == toast.message)
        }
        items.insert(toast, at: 0)
        if items.lazy.filter({ $0.kind == .success }).count > 3,
           let oldest = items.lastIndex(where: { $0.kind == .success }) {
            items.remove(at: oldest)
        }
    }

    func dismiss(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    func dismissConfirmations() {
        items.removeAll { $0.kind == .success }
    }

    func clear() {
        items.removeAll()
    }
}
