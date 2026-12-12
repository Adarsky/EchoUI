import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct LocalStoreBackupTests {
    @Test func localBackupIncludesCommittedWALAndCanBeRestoredWithoutChangingActiveData() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let active = try applicationContainer(at: store)
        active.mainContext.autosaveEnabled = false
        active.mainContext.insert(ChatMessageEntity(text: "Saved private conversation", isUser: true, index: 0))
        try active.mainContext.save()
        let files = StoreBackupManager.storeFileURLs(for: store).map(StoreRecoveryFileSnapshot.init).filter(\.exists)
        #expect(files.contains { $0.name == "FrontendAI.store-wal" && $0.byteCount > 0 })
        let persistentFiles = files.filter { $0.name != "FrontendAI.store-shm" }
        let originalData = try persistentFiles.map { try Data(contentsOf: $0.url) }

        let backup = try LocalStoreBackup.create(from: files, storeURL: store)

        #expect(try persistentFiles.map { try Data(contentsOf: $0.url) } == originalData)
        #expect(try active.mainContext.fetch(FetchDescriptor<ChatMessageEntity>()).map(\.text) == ["Saved private conversation"])
        let recovery = StoreRecoveryManager.recoverySnapshot(storeURL: store)
        #expect(recovery.backupDirectories.map(\.url) == [backup.url])
        let entries = try FileManager.default.contentsOfDirectory(at: backup.url, includingPropertiesForKeys: nil)
        #expect(entries.map(\.lastPathComponent) == ["FrontendAI.store"])
        #expect(try backup.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try backupEntries(for: store) == [backup.url])

        let prepared = try StoreBackupValidation.preparedCopy(of: backup.files[0].url)
        defer { try? FileManager.default.removeItem(at: prepared.deletingLastPathComponent()) }
        let restored = try applicationContainer(at: prepared)
        #expect(try restored.mainContext.fetch(FetchDescriptor<ChatMessageEntity>()).map(\.text) == ["Saved private conversation"])
    }

    @Test func canceledCreationDoesNotPublishOrLeaveAPartialBackup() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let container = try applicationContainer(at: store)
        container.mainContext.insert(ChatMessageEntity(text: "Keep this message", isUser: true, index: 0))
        try container.mainContext.save()
        let files = StoreBackupManager.storeFileURLs(for: store).map(StoreRecoveryFileSnapshot.init)
        let task = Task { try LocalStoreBackup.create(from: files, storeURL: store) }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Canceled local backup unexpectedly succeeded")
        } catch {
            #expect(error is CancellationError)
        }
        #expect(try backupEntries(for: store).isEmpty)
        #expect(try container.mainContext.fetch(FetchDescriptor<ChatMessageEntity>()).map(\.text) == ["Keep this message"])
    }

    @Test func failedSnapshotRemovesStagingAndLeavesActiveFileUntouched() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let original = Data("This is not a SQLite database".utf8)
        try original.write(to: store)

        #expect(throws: PortableStoreBackupError.self) {
            try LocalStoreBackup.create(from: [StoreRecoveryFileSnapshot(url: store)], storeURL: store)
        }

        #expect(try backupEntries(for: store).isEmpty)
        #expect(try Data(contentsOf: store) == original)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalStoreBackupTests-\(UUID().uuidString)", isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
        return directory
    }

    private func applicationContainer(at store: URL) throws -> ModelContainer {
        let schema = StoreSchema.make()
        return try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: store, cloudKitDatabase: .none)
        ])
    }

    private func backupEntries(for store: URL) throws -> [URL] {
        let root = StoreBackupManager.backupsRootURL(for: store)
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    }
}
