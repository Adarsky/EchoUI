import Foundation

/// Capture selection by value so a changed variant invalidates the lazy stack,
/// even though the observable message object itself keeps the same identity.
struct ChatMessageRowSnapshot: Identifiable {
    let id: ChatMessageScrollTarget
    let message: ChatMessageModel

    init(_ message: ChatMessageModel) {
        self.message = message
        id = message.scrollTarget
    }
}
