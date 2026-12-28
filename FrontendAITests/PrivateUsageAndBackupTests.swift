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

    @Test func usageCountsStorageOncePerHistoryAndFiltersTrafficByMessageDate() throws {
        let now = Date.now
        let earlier = now.addingTimeInterval(-3600)
        let bot = makeBot("Current")
        let first = ChatHistory(messages: [
            ChatMessageEntity(text: "Old", isUser: true, index: 0, timestamp: earlier.addingTimeInterval(-1)),
            ChatMessageEntity(text: "Current", isUser: false, index: 1, timestamp: earlier)
        ], date: earlier, bot: bot)
        let second = ChatHistory(messages: [
            ChatMessageEntity(text: "Fallback", isUser: true, index: 0),
            ChatMessageEntity(text: "Future", isUser: false, index: 1, timestamp: now.addingTimeInterval(1))
        ], date: now, bot: bot)
        let orphan = ChatHistory(messages: [], bot: makeBot("Deleted"))
        let histories = [first, second, orphan]
        let rows = CacheRow.makeRows(bots: [bot], histories: histories)
        let expected = histories.reduce(0) { $0 + CacheEstimator.estimatedByteCount(for: $1) }
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.totalBytes == expected })
        #expect(rows.reduce(0) { $0 + $1.byteCount } == expected)
        #expect(rows.first?.histories.map(\.date) == [now, earlier])
        let points = DataUsagePoint.makePoints(bots: [bot], histories: histories, in: earlier...now)
        #expect(points.map(\.date) == [earlier, now])
    }

    @Test func restoringAnOlderPublicStoreIsolatesAndPreservesPrivateDrafts() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = "DraftRestore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let seed = directory.appendingPathComponent("Seed.store")
        let schema = StoreSchema.make()
        let container = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: seed, cloudKitDatabase: .none)
        ])
        let bot = makeBot("Initially public")
        let store = directory.appendingPathComponent("FrontendAI.store")
        let drafts = ChatDraftStore.directory(in: directory)
        let text = "Private draft \(UUID().uuidString)"
        container.mainContext.insert(bot)
        try container.mainContext.save()
        try SQLiteStoreSnapshot.makeSnapshotData(from: seed, maximumByteCount: 1_024 * 1_024).write(to: store)
        let publicBackup = try LocalStoreBackup.create(from: [.init(url: store)], storeURL: store)
        container.mainContext.insert(ChatFolder(name: "Private", botIDStrings: [ChatFolder.storageID(for: bot.id)]))
        try container.mainContext.save()
        try SQLiteStoreSnapshot.makeSnapshotData(from: seed, maximumByteCount: 1_024 * 1_024).write(to: store)
        #expect(ChatDraftStore.saveDraft(text, for: bot.id, storageDirectoryURL: drafts))

        StoreRecoveryManager.scheduleRestore(publicBackup, defaults: defaults)
        try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: store, defaults: defaults)
        #expect(ChatDraftStore.loadDraft(for: bot.id, storageDirectoryURL: drafts) == nil)
        let backups = StoreRecoveryManager.recoverySnapshot(storeURL: store, defaults: defaults).backupDirectories
        let privateBackup = try #require(backups.first { $0.name != publicBackup.name })
        let archivedDrafts = ChatDraftStore.directory(in: privateBackup.url)
        #expect(ChatDraftStore.loadDraft(for: bot.id, storageDirectoryURL: archivedDrafts) == text)
        #expect(privateBackup.draftByteCount == Int64(text.utf8.count))
        let exported = try PortableStoreBackup.makeBackupFile(from: privateBackup.files)
        defer { FrontendAIBackupDocument(url: exported).removeTemporaryFile() }
        #expect(try Data(contentsOf: exported).range(of: Data(text.utf8)) == nil)

        #expect(ChatDraftStore.saveDraft("New public draft", for: bot.id, storageDirectoryURL: drafts))
        StoreRecoveryManager.scheduleRestore(privateBackup, defaults: defaults)
        try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: store, defaults: defaults)
        #expect(ChatDraftStore.loadDraft(for: bot.id, storageDirectoryURL: drafts) == text)
        #expect(ChatDraftStore.loadDraft(for: bot.id, storageDirectoryURL: archivedDrafts) == text)
        try StoreBackupCleanup.delete(privateBackup, storeURL: store, defaults: defaults)
        #expect(!FileManager.default.fileExists(atPath: privateBackup.url.path))
        #expect(ChatDraftStore.loadDraft(for: bot.id, storageDirectoryURL: drafts) == text)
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
        let drafts = ChatDraftStore.directory(in: directory)
        let botID = UUID()
        #expect(ChatDraftStore.saveDraft("Unsent", for: botID, storageDirectoryURL: drafts))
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
        #expect(ChatDraftStore.loadDraft(for: botID, storageDirectoryURL: drafts) == "Unsent")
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
