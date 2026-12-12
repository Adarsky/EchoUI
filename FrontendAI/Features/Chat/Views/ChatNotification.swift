import Foundation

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
        Self(kind: .success, title: "New chat started", message: "You’re now in a new chat.", symbolName: "square.and.pencil")
    }

    static var branched: Self {
        Self(kind: .success, title: "Chat branched", message: "You’re now in a new chat.", symbolName: "arrow.triangle.branch")
    }

    static func error(_ title: String, message: String) -> Self {
        Self(kind: .error, title: title, message: message, symbolName: "exclamationmark")
    }
}
