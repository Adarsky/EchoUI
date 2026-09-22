import Foundation

/// A replacement variant must not reuse a lazy row's previous height or scroll target.
struct ChatMessageScrollTarget: Hashable, Sendable {
    let messageID: UUID
    let variantIndex: Int

    init(_ message: ChatMessageModel) {
        messageID = message.id
        variantIndex = message.currentIndex
    }
}
