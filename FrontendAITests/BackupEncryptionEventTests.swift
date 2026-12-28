import Foundation
import SQLite3
import Synchronization
import Testing
@testable import FrontendAI

struct BackupEncryptionEventTests {
    @Test func payloadBlocksStartAtOneAndRespectFileBoundaries() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let mib = 1_024 * 1_024
        let files = [
            ("FrontendAI.store", mib + 5),
            ("Preferences.plist", 10),
            ("ChatAppearance/Wallpapers/\(UUID()).jpg", mib),
            ("ChatDrafts/\(UUID()).draft", 8)
        ]
        for (path, size) in files {
            let file = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 65, count: size).write(to: file)
        }
        let events = Mutex<[BackupEncryptionEvent]>([])
        let fractions = Mutex<[Double]>([])
        let total = Int64(2 * mib + 23)
        let archive = directory.appendingPathComponent("encrypted")
        try BackupArchive.write(
            from: directory, paths: files.map(\.0), to: archive, password: "example",
            encryptionEvent: { event in events.withLock { $0.append(event) } },
            progress: { fraction in fractions.withLock { $0.append(fraction) } }
        )
        let expected: [BackupEncryptionEvent] = [
            .derivingKey, .manifest,
            .block(kind: .database, number: 1, count: 5, completedBytes: 0, totalBytes: total),
            .block(kind: .database, number: 2, count: 5, completedBytes: Int64(mib), totalBytes: total),
            .block(kind: .preferences, number: 3, count: 5, completedBytes: Int64(mib + 5), totalBytes: total),
            .block(kind: .wallpaper, number: 4, count: 5, completedBytes: Int64(mib + 15), totalBytes: total),
            .block(kind: .draft, number: 5, count: 5, completedBytes: total - 8, totalBytes: total),
            .syncing(count: 5, totalBytes: total), .ready(count: 5, totalBytes: total)
        ]
        #expect(events.withLock { $0 } == expected)
        #expect(fractions.withLock { $0.count } == 5)
        #expect(fractions.withLock { $0.last } == 1)

        try BackupArchive.write(
            from: directory, paths: files.map(\.0), to: directory.appendingPathComponent("plain"), password: nil,
            encryptionEvent: { event in events.withLock { $0.append(event) } }
        )
        #expect(events.withLock { $0 } == expected)
    }

    @Test func workerReportsPreparationBeforeEncryption() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        var db: OpaquePointer?
        try #require(sqlite3_open(store.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try #require(sqlite3_exec(db, "CREATE TABLE sample(value TEXT)", nil, nil, nil) == SQLITE_OK)
        let events = Mutex<[BackupEncryptionEvent]>([])
        let document = try await StoreBackupWorker.shared.export(
            files: [.init(url: store)], snapshotLiveStore: true, password: "example",
            encryptionEvent: { event in events.withLock { $0.append(event) } }
        )
        defer { document.removeTemporaryFile() }
        let reported = events.withLock { $0 }
        #expect(Array(reported.prefix(4)) == [.collecting, .snapshot, .derivingKey, .manifest])
        guard case let .ready(count, bytes) = reported.last else {
            Issue.record("Expected a synchronized encrypted backup")
            return
        }
        #expect(count == 1)
        #expect(bytes > 0)
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
        return directory
    }
}
