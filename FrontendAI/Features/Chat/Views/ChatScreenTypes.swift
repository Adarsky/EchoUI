import SwiftUI

struct ChatScreenModel {
    let messages: [ChatMessageModel]
    let botName: String
    let appearance: ChatAppearanceSnapshot
    let composer: Composer
    var completedResponseCount = 0
    var historyID: UUID?
    var branch: ChatBranchMarker?

    struct Composer {
        let isGenerating: Bool
        let isThinking: Bool
        let sendButtonStyle: ChatInputBarSendButtonStyle
        let placeholder: String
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
    }

    struct Composer {
        let send: () -> Void
        let stop: () -> Void
        var generateResponse: (() -> Void)?
    }
}
