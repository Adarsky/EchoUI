import Foundation
import SQLite3
import Testing
@testable import FrontendAI

struct SQLiteStoreSnapshotTests {
    @Test func snapshotFinishesWhileAnotherConnectionKeepsWriting() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("FrontendAI.store")
        let writer = try openDatabase(at: source)
        defer { sqlite3_close(writer) }
        try seedWALStore(in: writer)

        let destination = directory.appendingPathComponent("Snapshot.store")
        var remainingPages: [Int] = []
        var pageCounts: [Int] = []
        try SQLiteStoreSnapshot.writeSnapshot(
            from: source, to: destination, maximumByteCount: 8 * 1_024 * 1_024
        ) { remaining, total in
            remainingPages.append(remaining)
            pageCounts.append(total)
            // A regression must fail promptly instead of hanging the test runner.
            guard remainingPages.count <= (total + 255) / 256 else {
                throw PortableStoreBackupError.snapshotFailed("The backup restarted after a concurrent write.")
            }
            if remaining > 0 {
                try execute("UPDATE counter SET value = value + 1", in: writer)
            }
        }

        #expect(remainingPages.count > 1)
        #expect(remainingPages.last == 0)
        #expect(zip(remainingPages, remainingPages.dropFirst()).allSatisfy { $0.0 > $0.1 })
        #expect(Set(pageCounts).count == 1)
        let snapshot = try openDatabase(at: destination, readOnly: true)
        defer { sqlite3_close(snapshot) }
        #expect(try scalar("SELECT value FROM counter", in: snapshot) == 7)
        #expect(try scalar("SELECT value FROM counter", in: writer) == 7 + remainingPages.count - 1)
        // Finishing the export must release the pinned WAL read transaction.
        #expect(try scalar("PRAGMA wal_checkpoint(TRUNCATE)", in: writer) == 0)
    }

    @Test func interruptedSnapshotRemovesPartialFilesAndReleasesReadTransaction() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("FrontendAI.store")
        let writer = try openDatabase(at: source)
        defer { sqlite3_close(writer) }
        try seedWALStore(in: writer)

        let destination = directory.appendingPathComponent("Snapshot.store")
        #expect(throws: CancellationError.self) {
            try SQLiteStoreSnapshot.writeSnapshot(
                from: source, to: destination, maximumByteCount: 8 * 1_024 * 1_024
            ) { _, _ in
                throw CancellationError()
            }
        }
        for suffix in ["", "-wal", "-shm", "-journal"] {
            #expect(!FileManager.default.fileExists(atPath: destination.path + suffix))
        }
        try execute("UPDATE counter SET value = value + 1", in: writer)
        #expect(try scalar("PRAGMA wal_checkpoint(TRUNCATE)", in: writer) == 0)
        #expect(try scalar("SELECT value FROM counter", in: writer) == 8)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SQLiteSnapshotTests-\(UUID().uuidString)", isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
        return directory
    }

    private func openDatabase(at url: URL, readOnly: Bool = false) throws -> OpaquePointer {
        var database: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let status = sqlite3_open_v2(url.path, &database, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close(database) }
            throw PortableStoreBackupError.invalidStoreFile
        }
        return database
    }

    private func seedWALStore(in database: OpaquePointer) throws {
        try execute("""
            PRAGMA journal_mode=WAL;
            PRAGMA wal_autocheckpoint=0;
            CREATE TABLE payload(value BLOB);
            INSERT INTO payload VALUES (zeroblob(4194304));
            CREATE TABLE counter(value INTEGER);
            INSERT INTO counter VALUES (7);
            """, in: database)
    }

    private func execute(_ sql: String, in database: OpaquePointer) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw PortableStoreBackupError.snapshotFailed(String(cString: sqlite3_errmsg(database)))
        }
    }

    private func scalar(_ sql: String, in database: OpaquePointer) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw PortableStoreBackupError.invalidStoreFile
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw PortableStoreBackupError.invalidStoreFile
        }
        return Int(sqlite3_column_int64(statement, 0))
    }
}
