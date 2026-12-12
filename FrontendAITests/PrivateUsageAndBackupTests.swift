import Foundation
import SQLite3
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct PrivateUsageAndBackupTests {
    @Test func lockedUsageExcludesPrivateAndOrphanedHistories() throws {
        let publicBot = makeBot("Public")
        let privateBot = makeBot("Private")
        let orphanBot = makeBot("Deleted private")
        let folder = ChatFolder(name: "Private", botIDStrings: [privateBot.id, orphanBot.id].map(ChatFolder.storageID))
        let histories = [publicBot, privateBot, orphanBot].map {
            ChatHistory(messages: [ChatMessageEntity(text: "Saved content", isUser: true, index: 0)], bot: $0)
        }
        let visible = PrivateChatVisibility.visibleHistories(from: histories, folders: [folder], isUnlocked: false)
        #expect(visible.map(\.botID) == [publicBot.id])
        #expect(CacheRow.makeRows(bots: [publicBot], histories: visible).map(\.id) == [publicBot.id])
        #expect(TokenUsageRow.makeRows(bots: [publicBot], histories: visible).map(\.id) == [publicBot.id])
        #expect(CharacterStatsRow.makeRows(bots: [publicBot], histories: visible).map(\.id) == [publicBot.id])
        #expect(!PrivateChatVisibility.canAccess(botID: orphanBot.id, folders: [folder], isUnlocked: false))
        #expect(PrivateChatVisibility.visibleHistories(from: histories, folders: [folder], isUnlocked: true).count == 3)
    }

    @Test func forgedSQLiteHeaderIsRejectedWithoutCreatingABackup() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FrontendAI.store")
        let data = try archive(Data("SQLite format 3\0not a database".utf8))
        #expect(throws: (any Error).self) {
            try PortableStoreBackup.importBackupData(data, storeURL: storeURL)
        }
        let children = (try? FileManager.default.contentsOfDirectory(at: StoreBackupManager.backupsRootURL(for: storeURL), includingPropertiesForKeys: nil)) ?? []
        #expect(children.isEmpty)
    }

    @Test func unrelatedSQLiteDatabaseIsRejected() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("foreign.sqlite")
        var database: OpaquePointer?
        #expect(sqlite3_open(file.path, &database) == SQLITE_OK)
        #expect(sqlite3_exec(database, "CREATE TABLE example(value TEXT)", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(database)
        let data = try archive(Data(contentsOf: file))
        #expect(throws: (any Error).self) {
            try PortableStoreBackup.importBackupData(data, storeURL: directory.appendingPathComponent("FrontendAI.store"))
        }
    }

    @Test func realApplicationBackupRemainsReadableAfterValidation() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("FrontendAI.store")
        let schema = StoreSchema.make()
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        let bot = makeBot("Backup character")
        #expect(!bot.isArchived)
        bot.isArchived = true
        container.mainContext.insert(bot)
        let history = ChatHistory(messages: [ChatMessageEntity(text: "Durable backup text", isUser: true, index: 0)], bot: bot)
        container.mainContext.insert(history)
        try container.mainContext.save()
        let bytes = try PortableStoreBackup.makeBackupData(from: StoreBackupManager.storeFileURLs(for: url).map(StoreRecoveryFileSnapshot.init), snapshotLiveStore: true)
        let imported = try PortableStoreBackup.importBackupData(bytes, storeURL: url)
        let validated = try StoreBackupValidation.preparedCopy(of: imported.url.appendingPathComponent("FrontendAI.store"))
        defer { try? FileManager.default.removeItem(at: validated.deletingLastPathComponent()) }
        let restored = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: validated, cloudKitDatabase: .none)])
        #expect(try restored.mainContext.fetch(FetchDescriptor<ChatMessageEntity>()).map(\.text) == ["Durable backup text"])
        let restoredBot = try #require(restored.mainContext.fetch(FetchDescriptor<BotModel>()).first)
        #expect(restoredBot.id == bot.id)
        #expect(restoredBot.isArchived)
    }

    @Test func invalidScheduledRestoreLeavesActiveFilesUntouched() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("FrontendAI.store")
        let original = Data("existing store bytes must be retained".utf8)
        try original.write(to: url)
        let backupDirectory = StoreBackupManager.backupsRootURL(for: url).appendingPathComponent("Invalid", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let badStore = backupDirectory.appendingPathComponent("FrontendAI.store")
        try Data("SQLite format 3\0invalid".utf8).write(to: badStore)
        let suite = "PrivateUsageAndBackupTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        StoreRecoveryManager.scheduleRestore(StoreBackupSnapshot(url: backupDirectory, files: [.init(url: badStore)]), defaults: defaults)
        #expect(throws: (any Error).self) { try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: url, defaults: defaults) }
        #expect(try Data(contentsOf: url) == original)
        #expect(try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: url, defaults: defaults) == nil)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BackupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func archive(_ data: Data) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["format": "frontendai-store-backup-v1", "createdAt": "2026-11-13T00:00:00Z",
            "files": [["name": "FrontendAI.store", "data": data.base64EncodedString(), "modifiedAt": "2026-11-13T00:00:00Z"]]])
    }

    private func makeBot(_ name: String) -> BotModel {
        BotModel(name: name, subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "Hello")
    }
}
