import Foundation

enum MainPageRoute: Hashable {
    case archive(ChatArchiveScope)
    case chat(PreparedChat)
    case editCharacter(botID: UUID)
    case createCharacter
    case personas
}
