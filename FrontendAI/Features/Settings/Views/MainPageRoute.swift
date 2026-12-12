import Foundation

enum MainPageRoute: Hashable {
    case archive(ChatArchiveScope)
    case chat(botID: UUID)
    case editCharacter(botID: UUID)
    case createCharacter
    case personas
}
