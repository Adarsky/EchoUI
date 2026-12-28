import Foundation
import SQLite3
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
@Suite(.serialized)
struct PortableStoreFileBackupTests {
    @Test func largeStoreExportsImportsAndRestoresWithoutLegacySizeLimit() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        try seedApplicationStore(at: store, largeMessageCount: 100)

        let exported = try PortableStoreBackup.makeBackupFile(from: files(at: store), snapshotLiveStore: true)
        defer { FrontendAIBackupDocument(url: exported).removeTemporaryFile() }
        #expect(StoreRecoveryFileSnapshot(url: exported).byteCount > 96 * 1_024 * 1_024)
        #expect(try readHeader(at: exported) == Data("SQLite format 3\0".utf8))
        let exportedFiles = try FileManager.default.contentsOfDirectory(at: exported.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .map(\.lastPathComponent).sorted()
        #expect(exportedFiles == [exported.lastPathComponent])

        let imported = try PortableStoreBackup.importBackupFile(at: exported, storeURL: store)
        let prepared = try StoreBackupValidation.preparedCopy(of: imported.url.appendingPathComponent("FrontendAI.store"))
        defer { try? FileManager.default.removeItem(at: prepared.deletingLastPathComponent()) }
        let container = try applicationContainer(at: prepared)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ChatMessageEntity>()) == 101)
        let saved = try container.mainContext.fetch(FetchDescriptor<ChatMessageEntity>(predicate: #Predicate { $0.index == 0 }))
        #expect(saved.map(\.text) == ["Durable private conversation"])
    }

    // Opt in with RUN_LARGE_BACKUP_TEST=1 on a simulator with 20 GiB free.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_LARGE_BACKUP_TEST"] == "1"))
    func fiveGiBEncryptedFullBackupRestoresAllMessages() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaultsName = "FiveGiBBackup.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let count = 5 * 1024
        try autoreleasepool {
            let container = try applicationContainer(at: store)
            for index in 0..<count {
                container.mainContext.insert(ChatMessageEntity(text: "seed", isUser: true, index: index))
            }
            try container.mainContext.save()
        }

        // Grow real message rows in SQLite, keeping the fixture out of the Swift heap.
        var db: OpaquePointer?
        try #require(sqlite3_open(store.path, &db) == SQLITE_OK)
        do {
            defer { sqlite3_close(db) }
            try execute("PRAGMA journal_mode=DELETE; UPDATE ZCHATMESSAGEENTITY SET ZTEXT=hex(zeroblob(524288))", in: db)
        }
        let password = "Large backup test"
        let progress = BackupEncryptionProgress()
        let archive = try PortableStoreBackup.makeBackupFile(
            from: files(at: store), snapshotLiveStore: true, includeAppData: true,
            password: password, defaults: defaults, encryptionEvent: { progress.record($0) }
        )
        defer { FrontendAIBackupDocument(url: archive).removeTemporaryFile() }
        let blocks = try #require(progress.sample.blocks)
        #expect(progress.sample.finishedAt != nil)
        #expect(blocks.number == blocks.count)
        #expect(blocks.number > Int64(count))
        #expect(blocks.completed > Int64(count) * 1024 * 1024)
        #expect(blocks.fraction == 1)
        let size = StoreRecoveryFileSnapshot(url: archive).byteCount
        try #require(size > Int64(count) * 1024 * 1024)
        print("Encrypted archive bytes: \(size)")
        let backup = try PortableStoreBackup.importBackupFile(at: archive, storeURL: store, password: password)
        StoreRecoveryManager.scheduleRestore(backup, defaults: defaults)
        try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: store, defaults: defaults)
        let restored = try applicationContainer(at: store)
        #expect(try restored.mainContext.fetchCount(FetchDescriptor<ChatMessageEntity>()) == count)
        let last = FetchDescriptor<ChatMessageEntity>(predicate: #Predicate { $0.index == 5119 })
        #expect(try restored.mainContext.fetch(last).first?.text.utf8.count == 1_048_576)
    }

    @Test func savedBackupExportIncludesWALWithoutChangingRecoveryFiles() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        var database: OpaquePointer?
        #expect(sqlite3_open(store.path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        try execute("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE sample(value TEXT); INSERT INTO sample VALUES ('committed in WAL');", in: database)
        let originals = files(at: store)
        #expect(originals.contains { $0.name == "FrontendAI.store-wal" && $0.byteCount > 0 })
        let before = try originals.map { try Data(contentsOf: $0.url) }

        let exported = try PortableStoreBackup.makeBackupFile(from: originals)
        defer { FrontendAIBackupDocument(url: exported).removeTemporaryFile() }
        #expect(try originals.map { try Data(contentsOf: $0.url) } == before)

        var snapshot: OpaquePointer?
        #expect(sqlite3_open_v2(exported.path, &snapshot, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        defer { sqlite3_close(snapshot) }
        var statement: OpaquePointer?
        #expect(sqlite3_prepare_v2(snapshot, "SELECT value FROM sample", -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        #expect(sqlite3_step(statement) == SQLITE_ROW)
        let value = try #require(sqlite3_column_text(statement, 0))
        #expect(String(cString: value) == "committed in WAL")
    }

    @Test func legacyJSONFileStillImportsThroughFileBasedEntryPoint() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        try seedApplicationStore(at: store)
        let archive = directory.appendingPathComponent("Legacy.frontendai-backup")
        try PortableStoreBackup.makeBackupData(from: files(at: store), snapshotLiveStore: true).write(to: archive)
        let imported = try PortableStoreBackup.importBackupFile(at: archive, storeURL: store)
        let prepared = try StoreBackupValidation.preparedCopy(of: imported.url.appendingPathComponent("FrontendAI.store"))
        defer { try? FileManager.default.removeItem(at: prepared.deletingLastPathComponent()) }
        let container = try applicationContainer(at: prepared)
        #expect(try container.mainContext.fetch(FetchDescriptor<ChatMessageEntity>()).map(\.text) == ["Durable private conversation"])
    }

    @Test func multiGigabyteStoresAreRepresentableAndExplicitCopyLimitsStillApply() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = directory.appendingPathComponent("Large.frontendai-backup")
        let destination = directory.appendingPathComponent("Copy.store")
        let size = 5 * 1_024 * 1_024 * 1_024
        #expect(PortableStoreBackup.maximumStoreByteCount >= size)
        try Data("SQLite format 3\0".utf8).write(to: archive)
        let handle = try FileHandle(forWritingTo: archive)
        try handle.truncate(atOffset: UInt64(size))
        try handle.close()
        #expect(throws: PortableStoreBackupError.self) {
            try PortableStoreBackup.copyBoundedFile(from: archive, to: destination, maximumByteCount: 4096)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func truncatedAndForeignSQLiteImportsLeaveActiveDataUntouched() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let original = Data("untouched active store".utf8)
        try original.write(to: store)
        let truncated = directory.appendingPathComponent("Truncated.frontendai-backup")
        try Data("SQLite format 3\0invalid".utf8).write(to: truncated)
        let foreign = directory.appendingPathComponent("Foreign.frontendai-backup")
        var database: OpaquePointer?
        #expect(sqlite3_open(foreign.path, &database) == SQLITE_OK)
        try execute("CREATE TABLE example(value TEXT)", in: database)
        sqlite3_close(database)
        for archive in [truncated, foreign] {
            #expect(throws: (any Error).self) {
                try PortableStoreBackup.importBackupFile(at: archive, storeURL: store)
            }
            #expect(backupDirectories(for: store).isEmpty)
            #expect(try Data(contentsOf: store) == original)
        }
    }

    @Test func snapshotLimitRemovesItsPartialFile() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        var database: OpaquePointer?
        #expect(sqlite3_open(store.path, &database) == SQLITE_OK)
        try execute("CREATE TABLE example(value BLOB); INSERT INTO example VALUES (zeroblob(16384));", in: database)
        sqlite3_close(database)
        let destination = directory.appendingPathComponent("Snapshot.store")
        #expect(throws: PortableStoreBackupError.self) {
            try SQLiteStoreSnapshot.writeSnapshot(from: store, to: destination, maximumByteCount: 4_096)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: destination.path + "-journal"))
    }

    @Test func canceledImportDoesNotLeaveANewRecoveryPoint() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        try seedApplicationStore(at: store)
        let exported = try PortableStoreBackup.makeBackupFile(from: files(at: store), snapshotLiveStore: true)
        defer { FrontendAIBackupDocument(url: exported).removeTemporaryFile() }
        let task = Task { try PortableStoreBackup.importBackupFile(at: exported, storeURL: store) }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Canceled import unexpectedly succeeded")
        } catch {
            #expect(error is CancellationError)
        }
        #expect(backupDirectories(for: store).isEmpty)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PortableFileBackupTests-\(UUID().uuidString)", isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
        return directory
    }

    private func files(at store: URL) -> [StoreRecoveryFileSnapshot] {
        StoreBackupManager.storeFileURLs(for: store).map(StoreRecoveryFileSnapshot.init).filter(\.exists)
    }

    private func applicationContainer(at store: URL) throws -> ModelContainer {
        let schema = StoreSchema.make()
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: store, cloudKitDatabase: .none)])
    }

    private func seedApplicationStore(at store: URL, largeMessageCount: Int = 0) throws {
        let container = try applicationContainer(at: store)
        container.mainContext.autosaveEnabled = false
        container.mainContext.insert(ChatMessageEntity(text: "Durable private conversation", isUser: true, index: 0))
        let text = String(repeating: "x", count: 1_024 * 1_024)
        for index in 0..<largeMessageCount {
            container.mainContext.insert(ChatMessageEntity(text: text, isUser: false, index: index + 1))
        }
        try container.mainContext.save()
    }

    private func backupDirectories(for store: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: StoreBackupManager.backupsRootURL(for: store), includingPropertiesForKeys: nil)) ?? []
    }

    private func readHeader(at url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: 16) ?? Data()
    }

    private func execute(_ sql: String, in database: OpaquePointer?) throws {
        let result = sqlite3_exec(database, sql, nil, nil, nil)
        #expect(result == SQLITE_OK)
        guard result == SQLITE_OK else { throw PortableStoreBackupError.invalidStoreFile }
    }
}
