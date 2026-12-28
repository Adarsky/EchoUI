import Foundation
import SwiftData
import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct FullBackupTests {
    @Test func encryptedFullRestoreKeepsPrivateDataAndCanBeReversed() throws {
        let source = try Fixture()
        defer { source.remove() }
        let target = try Fixture()
        defer { target.remove() }
        let password = "Private copy 🔐"
        let archive = try source.export(password: password)
        defer { FrontendAIBackupDocument(url: archive).removeTemporaryFile() }
        let backup = try PortableStoreBackup.importBackupFile(at: archive, storeURL: target.store, password: password)
        #expect(backup.includesAppData)
        let snapshots = StoreRecoveryManager.recoverySnapshot(storeURL: target.store, defaults: target.defaults)
        #expect(snapshots.backupDirectories.first?.includesAppData == true)
        #expect(backup.totalByteCount > backup.files.reduce(Int64.zero) { $0 + $1.byteCount })
        try target.expectData(from: target)

        try target.restore(backup)
        try target.expectData(from: source)
        #expect(!FileManager.default.fileExists(atPath: target.wallpaper.path))
        #expect(target.draft(for: target.botID) == nil)
        #expect(target.defaults.string(forKey: "apiKey") == target.localValue)
        #expect(target.defaults.bool(forKey: "apiKeys.unboundMigrationDisabled"))

        let recovery = StoreRecoveryManager.recoverySnapshot(storeURL: target.store, defaults: target.defaults)
        let previous = try #require(recovery.backupDirectories.first { $0.name != backup.name })
        #expect(previous.includesAppData)
        try target.restore(previous)
        try target.expectData(from: target)
        #expect(target.draft(for: source.botID) == nil)
    }

    @Test func reexportOfSavedCopyUsesItsOwnThemesWallpapersAndDrafts() throws {
        let source = try Fixture()
        defer { source.remove() }
        let target = try Fixture()
        defer { target.remove() }
        let archive = try source.export()
        defer { FrontendAIBackupDocument(url: archive).removeTemporaryFile() }
        #expect(try Data(contentsOf: archive).range(of: Data(source.localValue.utf8)) == nil)
        let backup = try PortableStoreBackup.importBackupFile(at: archive, storeURL: target.store)
        let reexport = try PortableStoreBackup.makeBackupFile(
            from: backup.files, includeAppData: true, defaults: target.defaults
        )
        defer { FrontendAIBackupDocument(url: reexport).removeTemporaryFile() }
        let imported = try PortableStoreBackup.importBackupFile(at: reexport, storeURL: target.store)
        try target.restore(imported)
        try target.expectData(from: source)
        #expect(target.draft(for: target.botID) == nil)
    }

    @Test func corruptPreferencesAndLinkedWallpaperCannotReplaceActiveData() throws {
        let source = try Fixture()
        defer { source.remove() }
        let target = try Fixture()
        defer { target.remove() }
        let archive = try source.export()
        defer { FrontendAIBackupDocument(url: archive).removeTemporaryFile() }
        let backup = try PortableStoreBackup.importBackupFile(at: archive, storeURL: target.store)
        let preferences = backup.url.appendingPathComponent("Preferences.plist")
        let original = try Data(contentsOf: preferences)
        try Data("invalid settings".utf8).write(to: preferences)
        #expect(throws: (any Error).self) { try target.restore(backup) }
        try target.expectData(from: target)

        try original.write(to: preferences)
        let file = backup.url.appendingPathComponent("ChatAppearance/Wallpapers/\(source.wallpaper.lastPathComponent)")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target.wallpaper)
        #expect(throws: (any Error).self) { try target.restore(backup) }
        try target.expectData(from: target)
    }

    @Test func encryptedStoreOnlyExportOmitsAppData() throws {
        let source = try Fixture()
        defer { source.remove() }
        let target = try Fixture()
        defer { target.remove() }
        let password = "Store only"
        let archive = try source.export(includeAppData: false, password: password)
        defer { FrontendAIBackupDocument(url: archive).removeTemporaryFile() }
        let backup = try PortableStoreBackup.importBackupFile(at: archive, storeURL: target.store, password: password)
        #expect(!backup.includesAppData)
        try target.restore(backup)
        try target.expectDatabase(from: source)
        #expect(target.draft(for: source.botID) == nil)
        #expect(target.defaults.string(forKey: "activePersonaID") == target.personaID.uuidString)
        #expect(try Data(contentsOf: target.wallpaper) == target.image)
    }

    @MainActor
    private struct Fixture {
        let suite = "FullBackupTests.\(UUID())"
        let defaults: UserDefaults
        let botID = UUID()
        let personaID = UUID()
        let localValue = "Device-only-\(UUID())"
        let directory: URL
        let image: Data
        var store: URL { directory.appendingPathComponent("FrontendAI.store") }
        var wallpaper: URL { directory.appendingPathComponent("ChatAppearance/Wallpapers/\(botID).jpg") }
        var drafts: URL { ChatDraftStore.directory(in: directory) }

        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
            defaults = try #require(UserDefaults(suiteName: suite))
            image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).jpegData(withCompressionQuality: 0.9) {
                UIColor.blue.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            }
            try FileManager.default.createDirectory(at: wallpaper.deletingLastPathComponent(), withIntermediateDirectories: true)
            try image.write(to: wallpaper)
            #expect(ChatDraftStore.saveDraft("Draft \(botID)", for: botID, storageDirectoryURL: drafts))
            var appearance = ChatAppearanceSnapshot.defaultValue
            appearance.wallpaperPath = "local://chat_wallpaper/\(wallpaper.lastPathComponent)"
            let themes = ChatAppearancePresetStore.savePreset(named: "Ocean", appearance: appearance, defaults: defaults)
            let theme = try #require(themes.first)
            ChatAppearancePresetStore.apply(theme, to: .bot, botID: botID, chatID: nil, defaults: defaults)
            defaults.set(personaID.uuidString, forKey: "activePersonaID")
            defaults.set(localValue, forKey: "apiKey")

            // Seed from a separate container so the active file is closed during a simulated restart.
            let seed = directory.appendingPathComponent("Seed.store")
            let container = try container(at: seed)
            let context = container.mainContext
            let bot = BotModel(id: botID, name: "Bot", subtitle: "", date: "", avatarSystemName: "person",
                               iconColorName: "blue", isPinned: true, avatarData: image, greeting: "Hello")
            context.insert(bot)
            context.insert(PersonaModel(id: personaID, name: "Persona", systemPrompt: "", avatarSystemName: "star",
                                        iconColorName: "green", avatarData: image))
            context.insert(ChatFolder(name: "Private", botIDStrings: [ChatFolder.storageID(for: botID)]))
            let message = ChatMessageEntity(text: "Private \(botID)", isUser: true, index: 0)
            let history = ChatHistory(messages: [message], bot: bot, personaID: personaID)
            let original = ChatMessageModel(id: message.id, content: message.text, isUser: true)
            let checkpoint = ChatContextMemory.Checkpoint(through: 1,
                signature: ChatContextMemory.signature([original][...]), text: "Summary \(botID)",
                model: "Summarizer", date: Date())
            history.contextMemoryData = try JSONEncoder().encode(ChatContextMemory(
                scope: Data(botID.uuidString.utf8), modelOverride: "Summarizer",
                automatic: true, checkpoint: checkpoint, pinned: [message.id]))
            context.insert(history)
            try context.save()
            try SQLiteStoreSnapshot.writeSnapshot(from: seed, to: store, maximumByteCount: 1_024 * 1_024)
        }

        func remove() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }

        func export(includeAppData: Bool = true, password: String? = nil) throws -> URL {
            try PortableStoreBackup.makeBackupFile(
                from: [.init(url: store)], snapshotLiveStore: true, includeAppData: includeAppData,
                password: password, defaults: defaults
            )
        }

        func restore(_ backup: StoreBackupSnapshot) throws {
            StoreRecoveryManager.scheduleRestore(backup, defaults: defaults)
            try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: store, defaults: defaults)
        }

        func draft(for id: UUID) -> String? {
            ChatDraftStore.loadDraft(for: id, storageDirectoryURL: drafts)
        }

        func expectData(from source: Fixture) throws {
            try expectDatabase(from: source)
            #expect(draft(for: source.botID) == "Draft \(source.botID)")
            #expect(defaults.string(forKey: "activePersonaID") == source.personaID.uuidString)
            let appearance = ChatAppearanceStore.resolved(botID: source.botID, chatID: nil, defaults: defaults)
            #expect(appearance.wallpaperPath == "local://chat_wallpaper/\(source.wallpaper.lastPathComponent)")
            let file = wallpaper.deletingLastPathComponent().appendingPathComponent(source.wallpaper.lastPathComponent)
            #expect(try Data(contentsOf: file) == source.image)
        }

        func expectDatabase(from source: Fixture) throws {
            let copy = try StoreBackupValidation.preparedCopy(of: store)
            defer { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
            let container = try container(at: copy)
            let context = container.mainContext
            let history = try #require(context.fetch(FetchDescriptor<ChatHistory>()).first)
            #expect(history.bot.id == source.botID)
            #expect(history.bot.avatarData == source.image)
            #expect(history.messages.map(\.text) == ["Private \(source.botID)"])
            let memory = try #require(history.contextMemory(for: Data(source.botID.uuidString.utf8)))
            let message = try #require(history.messages.first)
            let original = ChatMessageModel(id: message.id, content: message.text, isUser: true)
            #expect(memory.validCheckpoint(in: [original][...])?.text == "Summary \(source.botID)")
            #expect(memory.modelOverride == "Summarizer" && memory.automatic)
            #expect(memory.pinned == [message.id])
            let persona = try #require(context.fetch(FetchDescriptor<PersonaModel>()).first)
            #expect(persona.id == source.personaID)
            #expect(persona.avatarData == source.image)
            let folders = try context.fetch(FetchDescriptor<ChatFolder>())
            #expect(!PrivateChatVisibility.canAccess(botID: source.botID, folders: folders, isUnlocked: false))
        }

        private func container(at url: URL) throws -> ModelContainer {
            let schema = StoreSchema.make()
            return try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            ])
        }
    }
}
