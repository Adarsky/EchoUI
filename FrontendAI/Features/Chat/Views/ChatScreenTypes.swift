import SwiftUI

struct ChatJump: Equatable {
    let id = UUID()
    let messageID: UUID

    static func target(_ destination: StoryDestination?, in messages: [ChatMessageModel]) -> Self? {
        guard let id = destination?.messageID, let message = messages.first(where: { $0.id == id }) else { return nil }
        if !message.isStreaming, let index = destination?.variant, (0..<message.variantCount).contains(index) {
            message.currentIndex = index
        }
        return Self(messageID: id)
    }
}

struct ChatScreenModel {
    let messages: [ChatMessageModel]
    let botName: String
    let appearance: ChatAppearanceSnapshot
    let composer: Composer
    var completedResponseCount = 0
    var historyID: UUID?
    var branch: ChatBranchMarker?
    var jump: ChatJump?

    struct Composer {
        let isGenerating: Bool
        let isThinking: Bool
        let placeholder: String
        var attachments: ChatAttachmentDraft?
    }
}

struct ChatScreenBindings {
    @Binding var inputText: String
    @Binding var selectedMessageIDs: Set<UUID>?
}

struct ChatScreenActions {
    let messages: Messages
    let composer: Composer
    var openParentChat: () -> Void = {}

    struct Messages {
        let regenerate: (ChatMessageModel) -> Void
        let switchVariant: (UUID, Int) -> Void
        let edit: (UUID) -> Void
        let delete: (Set<UUID>) -> Bool
        let branch: (UUID) -> Void
        var bookmark: ((ChatMessageModel) -> Void)?
        var isBookmarked: (UUID) -> Bool = { _ in false }
    }

    struct Composer {
        let send: () -> Void
        let stop: () -> Void
        var generateResponse: (() -> Void)?
    }
}
