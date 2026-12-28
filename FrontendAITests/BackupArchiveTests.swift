import Foundation
import Testing
@testable import FrontendAI

struct BackupArchiveTests {
    @Test func encryptedRecordsRoundTripWithFreshSaltAndRejectWrongPasswords() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let name = "FrontendAI.store"
        let secret = Data("private message in the last block".utf8)
        let bytes = Data(repeating: 97, count: 2 * 1_024 * 1_024) + secret
        try bytes.write(to: directory.appendingPathComponent(name))
        let password = " café 🔒 "
        let first = directory.appendingPathComponent("first")
        let second = directory.appendingPathComponent("second")
        for file in [first, second] {
            try BackupArchive.write(from: directory, paths: [name], to: file, password: password)
        }
        let data = try Data(contentsOf: first)
        #expect(data != (try Data(contentsOf: second)))
        #expect(data.range(of: secret) == nil)
        #expect(data.range(of: Data(name.utf8)) == nil)
        #expect(data.range(of: Data(password.utf8)) == nil)
        let unpacked = directory.appendingPathComponent("contents", isDirectory: true)
        #expect(throws: BackupArchiveError.passwordRequired) {
            try BackupArchive.unpack(at: first, into: unpacked, password: nil)
        }
        #expect(throws: BackupArchiveError.authenticationFailed) {
            try BackupArchive.unpack(at: first, into: unpacked, password: "wrong")
        }
        #expect(!FileManager.default.fileExists(atPath: unpacked.path))
        try BackupArchive.unpack(at: first, into: unpacked, password: password.decomposedStringWithCanonicalMapping)
        #expect(try Data(contentsOf: unpacked.appendingPathComponent(name)) == bytes)
    }

    @Test(arguments: [false, true])
    func corruptedOrIncompleteFilesNeverPublishARecoveryPoint(encrypted: Bool) throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let bytes = Data(repeating: 42, count: 2 * 1_024 * 1_024 + 3)
        try bytes.write(to: store)
        let archive = directory.appendingPathComponent("archive")
        let password = encrypted ? "backup password" : nil
        try BackupArchive.write(from: directory, paths: [store.lastPathComponent], to: archive, password: password)
        let original = try Data(contentsOf: archive)
        var damaged = original
        damaged[damaged.count - 2] ^= 1
        var alteredHeader = original
        alteredHeader[BackupArchive.magic.count + 3] ^= 1
        let root = StoreBackupManager.backupsRootURL(for: store)
        for mutation in [damaged, alteredHeader, Data(original.dropLast()), original + Data([0])] {
            try mutation.write(to: archive)
            #expect(throws: BackupArchiveError.self) {
                try PortableStoreBackup.importBackupFile(at: archive, storeURL: store, password: password)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        }
        #expect(try Data(contentsOf: store) == bytes)
    }

    @Test func cancellationDuringExtractionLeavesNoRecoveryPoint() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("FrontendAI.store")
        let bytes = Data(repeating: 65, count: 2 * 1_024 * 1_024)
        try bytes.write(to: store)
        let archive = directory.appendingPathComponent("archive")
        try BackupArchive.write(from: directory, paths: [store.lastPathComponent], to: archive, password: "pass")
        let task = Task {
            try PortableStoreBackup.importBackupFile(at: archive, storeURL: store, password: "pass") { progress in
                if progress > 0 && progress < 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        let root = StoreBackupManager.backupsRootURL(for: store)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        #expect(try Data(contentsOf: store) == bytes)
    }

    @Test func manifestRejectsPathTraversalDuplicateNamesAndSizeOverflow() throws {
        let store = BackupArchive.Entry(path: "FrontendAI.store", size: 5 * 1024 * 1024 * 1024)
        let preferences = BackupArchive.Entry(path: "Preferences.plist", size: 100)
        let id = UUID().uuidString
        let draft = BackupArchive.Entry(path: "ChatDrafts/\(id).draft", size: 12)
        #expect(try BackupArchive.validate([store, preferences, draft]) == store.size + 112)
        let invalid: [[BackupArchive.Entry]] = [
            [store], [draft, .init(path: draft.path.lowercased(), size: 12)],
            [.init(path: "ChatDrafts/../FrontendAI.store", size: 10)],
            [.init(path: "/Preferences.plist", size: 10)],
            [.init(path: "ChatAppearance/Wallpapers/../\(id).jpg", size: 10)],
            [.init(path: "ChatAppearance/Wallpapers/\(id).jpg", size: .max)],
            [.init(path: draft.path, size: -1)],
            [.init(path: draft.path, size: Int64(ChatDraftStore.maximumDraftByteCount + 1))]
        ]
        for entries in invalid {
            #expect(throws: BackupArchiveError.corrupt) {
                try BackupArchive.validate([store, preferences] + entries)
            }
        }
        #expect(throws: BackupArchiveError.corrupt) { try BackupArchive.validate([store, draft]) }
        #expect(throws: BackupArchiveError.corrupt) { try BackupArchive.validate([preferences]) }
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(url, excludeFromDeviceBackup: true)
        return url
    }
}
