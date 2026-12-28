import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct StoreBackupCleanupTests {
    @Test func deletingOneBackupKeepsActiveFilesAndTheOtherBackup() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = try fixture.backup("First")
        let other = try fixture.backup("Other", valid: true)

        try StoreBackupCleanup.delete(first, storeURL: fixture.storeURL, defaults: fixture.defaults)

        #expect(!FileManager.default.fileExists(atPath: first.url.path))
        #expect(FileManager.default.fileExists(atPath: other.url.path))
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func deletingTheOnlyCompatibleBackupIsRejected() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let valid = try fixture.backup("Valid", valid: true)
        let damaged = try fixture.backup("Damaged")
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.delete(valid, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        #expect(FileManager.default.fileExists(atPath: valid.url.path))
        #expect(FileManager.default.fileExists(atPath: damaged.url.path))
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func lastBackupAndScheduledRestoreCannotBeDeleted() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = try fixture.backup("First")
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.delete(first, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        _ = try fixture.backup("Other")
        StoreRecoveryManager.scheduleRestore(first, defaults: fixture.defaults)
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.delete(first, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        #expect(FileManager.default.fileExists(atPath: first.url.path))
        #expect(StoreRecoveryManager.recoverySnapshot(storeURL: fixture.storeURL, defaults: fixture.defaults).pendingRestoreBackupName == first.name)
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func cleanupPreservesNewestCompatibleBackupNewerDamagedCopiesAndPendingRestore() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let old = try fixture.backup("Old", date: 1)
        let pending = try fixture.backup("Pending", date: 2)
        let retained = try fixture.backup("Retained", valid: true, date: 3)
        let newerDamaged = try fixture.backup("NewerDamaged", date: 4)
        StoreRecoveryManager.scheduleRestore(pending, defaults: fixture.defaults)

        let plan = try StoreBackupCleanup.makePlan(storeURL: fixture.storeURL, defaults: fixture.defaults)

        #expect(plan.backups.map(\.name) == [old.name])
        #expect(plan.retainedBackup.name == retained.name)
        #expect(plan.totalByteCount == old.totalByteCount)
        let plannedByteCount = plan.totalByteCount
        try StoreBackupCleanup.execute(plan, storeURL: fixture.storeURL, defaults: fixture.defaults)
        #expect(!FileManager.default.fileExists(atPath: old.url.path))
        #expect(plan.totalByteCount == plannedByteCount)
        for backup in [pending, retained, newerDamaged] {
            #expect(FileManager.default.fileExists(atPath: backup.url.path))
        }
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func cleanupWithoutACompatibleRetainedBackupRemovesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = try fixture.backup("First")
        let second = try fixture.backup("Second")
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.makePlan(storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        #expect(FileManager.default.fileExists(atPath: first.url.path))
        #expect(FileManager.default.fileExists(atPath: second.url.path))
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func changedRestoreRequestAbortsTheEntireCleanup() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = try fixture.backup("First", date: 1)
        let second = try fixture.backup("Second", date: 2)
        _ = try fixture.backup("Retained", valid: true, date: 3)
        let plan = try StoreBackupCleanup.makePlan(storeURL: fixture.storeURL, defaults: fixture.defaults)
        StoreRecoveryManager.scheduleRestore(first, defaults: fixture.defaults)

        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.execute(plan, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        #expect(FileManager.default.fileExists(atPath: first.url.path))
        #expect(FileManager.default.fileExists(atPath: second.url.path))
    }

    @Test func missingRetainedBackupPreventsCleanup() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let old = try fixture.backup("Old", date: 1)
        let retained = try fixture.backup("Retained", valid: true, date: 2)
        let plan = try StoreBackupCleanup.makePlan(storeURL: fixture.storeURL, defaults: fixture.defaults)
        try FileManager.default.removeItem(at: retained.url)

        #expect(throws: (any Error).self) {
            try StoreBackupCleanup.execute(plan, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        #expect(FileManager.default.fileExists(atPath: old.url.path))
    }

    @Test func outsideAndActiveDirectoriesCannotBeDeleted() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.backup("Keep")
        for url in [fixture.directory, fixture.directory.appendingPathComponent("StoreBackups")] {
            let forged = StoreBackupSnapshot(url: url, files: [])
            #expect(throws: StoreBackupCleanupError.self) {
                try StoreBackupCleanup.delete(forged, storeURL: fixture.storeURL, defaults: fixture.defaults)
            }
        }
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func backupDirectoryAndFileSymlinksCannotBeDeleted() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.backup("Keep")
        let root = StoreBackupManager.backupsRootURL(for: fixture.storeURL)
        let link = root.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixture.directory)
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.delete(.init(url: link, files: []), storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        let backup = try fixture.backup("LinkedFile")
        let file = backup.url.appendingPathComponent("FrontendAI.store")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: fixture.storeURL)
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.delete(backup, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        try fixture.expectActiveFilesUnchanged()
    }

    @Test func symlinkedBackupRootCannotBeUsedForDeletion() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let backup = try fixture.backup("Backup")
        _ = try fixture.backup("Keep")
        let root = StoreBackupManager.backupsRootURL(for: fixture.storeURL)
        let moved = fixture.directory.appendingPathComponent("Moved")
        try FileManager.default.moveItem(at: root, to: moved)
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: moved)
        #expect(throws: StoreBackupCleanupError.self) {
            try StoreBackupCleanup.delete(backup, storeURL: fixture.storeURL, defaults: fixture.defaults)
        }
        #expect(FileManager.default.fileExists(atPath: backup.url.path))
    }

    @Test func unexpectedFilesAndNestedDirectoriesAreNeverRecursivelyRemoved() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.backup("Keep")
        for isDirectory in [false, true] {
            let backup = try fixture.backup(isDirectory ? "NestedDirectory" : "UnexpectedFile")
            let extra = backup.url.appendingPathComponent("Unrelated")
            if isDirectory {
                try FileManager.default.createDirectory(at: extra, withIntermediateDirectories: true)
            } else {
                try Data("not a backup".utf8).write(to: extra)
            }
            #expect(throws: StoreBackupCleanupError.self) {
                try StoreBackupCleanup.delete(backup, storeURL: fixture.storeURL, defaults: fixture.defaults)
            }
            #expect(FileManager.default.fileExists(atPath: extra.path))
        }
    }

    @Test func unsafeDraftDirectoriesAreExcludedFromRestoreAndCleanup() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let manager = FileManager.default
        let linked = try fixture.backup("LinkedDrafts", valid: true)
        try manager.createSymbolicLink(at: ChatDraftStore.directory(in: linked.url), withDestinationURL: fixture.directory)
        let invalid = try fixture.backup("UnexpectedFile", valid: true)
        let drafts = ChatDraftStore.directory(in: invalid.url)
        try manager.createDirectory(at: drafts, withIntermediateDirectories: false)
        try Data().write(to: drafts.appendingPathComponent("Unknown.draft"))
        let linkedFile = try fixture.backup("LinkedFile", valid: true)
        let linkedDirectory = ChatDraftStore.directory(in: linkedFile.url)
        try manager.createDirectory(at: linkedDirectory, withIntermediateDirectories: false)
        try manager.createSymbolicLink(
            at: ChatDraftStore.draftFileURL(for: UUID(), storageDirectoryURL: linkedDirectory),
            withDestinationURL: fixture.storeURL
        )
        _ = try fixture.backup("Keep", valid: true)
        for backup in [linked, invalid, linkedFile] {
            #expect(throws: StoreBackupCleanupError.self) {
                try StoreBackupCleanup.delete(backup, storeURL: fixture.storeURL, defaults: fixture.defaults)
            }
            StoreRecoveryManager.scheduleRestore(backup, defaults: fixture.defaults)
            #expect(throws: StoreBackupCleanupError.self) {
                try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: fixture.storeURL, defaults: fixture.defaults)
            }
            #expect(manager.fileExists(atPath: backup.url.path))
            try fixture.expectActiveFilesUnchanged()
        }
    }

    private struct Fixture {
        let directory: URL
        let storeURL: URL
        let defaults: UserDefaults
        let suite: String
        let activeBytes = Data("active files must stay unchanged".utf8)

        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("BackupCleanup-\(UUID().uuidString)", isDirectory: true)
            storeURL = directory.appendingPathComponent("FrontendAI.store")
            suite = "StoreBackupCleanupTests.\(UUID().uuidString)"
            defaults = try #require(UserDefaults(suiteName: suite))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for file in StoreBackupManager.storeFileURLs(for: storeURL) {
                try activeBytes.write(to: file)
            }
        }

        func backup(_ name: String, valid: Bool = false, date: TimeInterval = 1) throws -> StoreBackupSnapshot {
            let url = StoreBackupManager.backupsRootURL(for: storeURL).appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let file = url.appendingPathComponent(storeURL.lastPathComponent)
            if valid {
                try compatibleStoreData().write(to: file)
            } else {
                try Data("unreadable recovery copy".utf8).write(to: file)
            }
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: date)], ofItemAtPath: url.path)
            return StoreBackupSnapshot(url: url, files: StoreBackupManager.storeFileURLs(for: file).map(StoreRecoveryFileSnapshot.init).filter(\.exists))
        }

        private func compatibleStoreData() throws -> Data {
            let file = directory.appendingPathComponent("Fixture-\(UUID().uuidString).store")
            defer {
                for url in StoreBackupManager.storeFileURLs(for: file) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            let schema = StoreSchema.make()
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: file, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            context.insert(BotModel(name: "Retained", subtitle: "", date: "", avatarSystemName: "person", iconColorName: "blue", isPinned: false, greeting: "Hello"))
            try context.save()
            return try SQLiteStoreSnapshot.makeSnapshotData(from: file, maximumByteCount: 16 * 1_024 * 1_024)
        }

        func expectActiveFilesUnchanged() throws {
            for file in StoreBackupManager.storeFileURLs(for: storeURL) {
                #expect(try Data(contentsOf: file) == activeBytes)
            }
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
    }
}
