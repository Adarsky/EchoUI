import SwiftUI

struct MainPageDestinationView: View {
    let route: MainPageRoute

    let bots: [BotModel]
    let openChat: (UUID) -> Void

    var body: some View {
        Group {
            switch route {
            case let .archive(scope):
                ChatArchiveView(scope: scope, openChat: openChat)
            case let .chat(chat):
                if let bot = bot(withID: chat.botID) {
                    ChatView(bot: bot, prepared: chat)
                } else {
                    missingCharacterView
                }
            case let .editCharacter(botID):
                if let bot = bot(withID: botID) {
                    CharacterEditorView(bot: bot)
                } else {
                    missingCharacterView
                }
            case .createCharacter:
                CharacterEditorView()
            case .personas:
                PersonasPageView()
            }
        }
    }

    private func bot(withID botID: UUID) -> BotModel? {
        bots.first { $0.id == botID }
    }

    private var missingCharacterView: some View {
        ContentUnavailableView(
            "Character Unavailable",
            systemImage: "person.crop.circle.badge.questionmark",
            description: Text("This character is no longer in the local store.")
        )
    }
}
