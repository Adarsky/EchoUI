import Foundation

enum ChatArchiveScope: Hashable {
    case regular
    case privateFolder(UUID)

    func archivedBots(
        from bots: [BotModel],
        folders: [ChatFolder],
        isPrivateAccessUnlocked: Bool
    ) -> [BotModel] {
        switch self {
        case .regular:
            // Folder visibility settings should not hide archived chats, but
            // the public archive must never reveal even the names of private chats.
            PrivateChatVisibility.visibleBots(
                from: bots.filter(\.isArchived),
                folders: folders,
                foldersEnabled: false,
                selectedFolderID: ChatFolder.allFolderID,
                unlockedPrivateFolderID: nil
            )
        case let .privateFolder(id):
            if isPrivateAccessUnlocked, let folder = folders.first(where: { $0.id == id && $0.isPrivate }) {
                bots.filter { $0.isArchived && folder.contains(botID: $0.id) }
            } else {
                []
            }
        }
    }
}
