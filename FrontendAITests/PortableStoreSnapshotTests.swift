import Foundation
import SQLite3
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct PortableStoreSnapshotTests {
    @Test func exportScrubsLiveAndDeletedKeysButKeepsCommittedWALData() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("FrontendAI.store")
        let destination = directory.appendingPathComponent("User's copy.frontendai-backup")
        var db: OpaquePointer?
        try #require(sqlite3_open(source.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let fixture = """
            PRAGMA journal_mode = WAL;
            PRAGMA wal_autocheckpoint = 0;
            PRAGMA secure_delete = OFF;
            CREATE TABLE ZAPISERVER (ZAPIKEY TEXT, ZBASEURL TEXT);
            INSERT INTO ZAPISERVER VALUES ('old-deleted-credential', 'https://deleted.invalid');
            INSERT INTO ZAPISERVER VALUES ('live-key-in-wal', 'https://custom.invalid/base?api-version=3');
            DELETE FROM ZAPISERVER WHERE ZAPIKEY = 'old-deleted-credential';
            """
        try #require(sqlite3_exec(db, fixture, nil, nil, nil) == SQLITE_OK)
        let wal = URL(fileURLWithPath: source.path + "-wal")
        let before = try Data(contentsOf: wal)
        try #require(before.range(of: Data("old-deleted-credential".utf8)) != nil)
        try PortableStoreSnapshot.write(from: source, to: destination)

        #expect(try Data(contentsOf: wal) == before)
        let output = try Data(contentsOf: destination)
        #expect(output.range(of: Data("live-key-in-wal".utf8)) == nil)
        #expect(output.range(of: Data("old-deleted-credential".utf8)) == nil)
        #expect(output.range(of: Data("https://custom.invalid/base?api-version=3".utf8)) != nil)
        for suffix in ["-wal", "-shm", "-journal"] {
            #expect(!FileManager.default.fileExists(atPath: destination.path + suffix))
        }
    }

    @Test func swiftDataSnapshotPreservesServerSettingsAndExcludesCredentials() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seed = directory.appendingPathComponent("Seed.store")
        let source = directory.appendingPathComponent("FrontendAI.store")
        let export = directory.appendingPathComponent("Exported.store")
        let active = try container(at: seed)
        let url = "https://login:password-value@example.invalid/Team?api%5Fkey=query-value&api-version=3&access_token=oauth-value"
        let server = APIServer(name: "Saved server", baseURL: url, selectedModel: "my-model", type: .openai)
        active.mainContext.insert(server)
        try active.mainContext.save()
        try SQLiteStoreSnapshot.writeSnapshot(from: seed, to: source, maximumByteCount: Int.max)
        var db: OpaquePointer?
        try #require(sqlite3_open(source.path, &db) == SQLITE_OK)
        let sql = "UPDATE ZAPISERVER SET ZLEGACYAPIKEYSTORAGE = 'embedded-credential'"
        let status = sqlite3_exec(db, sql, nil, nil, nil)
        sqlite3_close(db)
        try #require(status == SQLITE_OK)

        let before = try Data(contentsOf: source)
        try #require(before.range(of: Data("embedded-credential".utf8)) != nil)
        try PortableStoreSnapshot.write(from: source, to: export)
        #expect(try Data(contentsOf: source) == before)
        let bytes = try Data(contentsOf: export)
        for value in ["embedded-credential", "login:", "password-value", "query-value", "oauth-value"] {
            #expect(bytes.range(of: Data(value.utf8)) == nil)
        }
        let restored = try container(at: export)
        let saved = try #require(try restored.mainContext.fetch(FetchDescriptor<APIServer>()).first)
        #expect(saved.uuid == server.uuid)
        #expect(saved.selectedModel == server.selectedModel)
        #expect(saved.baseURL == "https://example.invalid/Team?api-version=3")

        // A legacy import must not supply a key for migration to the local Keychain.
        try PortableStoreSnapshot.removeLegacyKeys(at: source)
        #expect(try Data(contentsOf: source).range(of: Data("embedded-credential".utf8)) == nil)
    }

    @Test func failedExportDoesNotLeaveAFileOrOverwriteExistingData() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Invalid.store")
        let destination = directory.appendingPathComponent("Snapshot.store")
        let bytes = Data("invalid store".utf8)
        try bytes.write(to: source)
        #expect(throws: (any Error).self) {
            try PortableStoreSnapshot.write(from: source, to: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(throws: (any Error).self) {
            try PortableStoreSnapshot.write(from: source, to: source)
        }
        #expect(try Data(contentsOf: source) == bytes)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(url, excludeFromDeviceBackup: true)
        return url
    }

    private func container(at url: URL) throws -> ModelContainer {
        let schema = StoreSchema.make()
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
