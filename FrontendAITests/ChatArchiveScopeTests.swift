import Testing
@testable import FrontendAI

@MainActor
struct ChatArchiveScopeTests {
    @Test func regularArchiveIncludesHiddenFolderChatsButNeverPrivateChats() {
        let active = makeBot("Active", isArchived: false)
        let archived = makeBot("Archived")
        let hidden = makeBot("Hidden")
        let secret = makeBot("Secret")
        let hiddenFolder = ChatFolder(name: "Work", hidesFromAllChats: true)
        let privateFolder = ChatFolder(name: "Private")
        hiddenFolder.setContains(true, botID: hidden.id)
        hiddenFolder.setContains(true, botID: secret.id)
        privateFolder.setContains(true, botID: secret.id)
        let bots = [active, archived, hidden, secret]
        let folders = [hiddenFolder, privateFolder]

        for isUnlocked in [false, true] {
            #expect(ChatArchiveScope.regular.archivedBots(
                from: bots, folders: folders, isPrivateAccessUnlocked: isUnlocked
            ).map(\.id) == [archived.id, hidden.id])
        }
    }

    @Test func privateArchiveRequiresUnlockAndShowsOnlyThatFoldersArchivedChats() {
        let active = makeBot("Active", isArchived: false)
        let archived = makeBot("Public")
        let secret = makeBot("Secret")
        let privateFolder = ChatFolder(name: "Private")
        privateFolder.setContains(true, botID: secret.id)
        privateFolder.setContains(true, botID: active.id)
        let bots = [active, archived, secret]
        let scope = ChatArchiveScope.privateFolder(privateFolder.id)

        #expect(scope.archivedBots(from: bots, folders: [privateFolder], isPrivateAccessUnlocked: false).isEmpty)
        #expect(scope.archivedBots(
            from: bots, folders: [privateFolder], isPrivateAccessUnlocked: true
        ).map(\.id) == [secret.id])
        #expect(scope.archivedBots(from: bots, folders: [], isPrivateAccessUnlocked: true).isEmpty)
    }

    private func makeBot(_ name: String, isArchived: Bool = true) -> BotModel {
        let bot = BotModel(
            name: name, subtitle: "", date: "", avatarSystemName: "person",
            iconColorName: "blue", isPinned: false, greeting: "Hello"
        )
        bot.isArchived = isArchived
        return bot
    }
}
