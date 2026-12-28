import Foundation

/// A preview of an explicit cleanup. Execution rechecks the files and the restore request.
struct StoreBackupCleanupPlan: Sendable {
    let backups: [StoreBackupSnapshot]
    let retainedBackup: StoreBackupSnapshot
    let totalByteCount: Int64

    init(backups: [StoreBackupSnapshot], retainedBackup: StoreBackupSnapshot) {
        self.backups = backups
        self.retainedBackup = retainedBackup
        self.totalByteCount = backups.reduce(0) { $0 + $1.totalByteCount }
    }
}

enum StoreBackupCleanup {
    /// Keep the newest compatible backup, every newer potentially recoverable copy,
    /// and the backup selected for restoration. Never prune automatically at startup.
    static func makePlan(
        storeURL: URL = StoreRecoveryManager.defaultStoreURL(),
        defaults: UserDefaults = .standard
    ) throws -> StoreBackupCleanupPlan {
        let snapshot = StoreRecoveryManager.recoverySnapshot(storeURL: storeURL, defaults: defaults)
        for (index, backup) in snapshot.backupDirectories.enumerated() {
            try Task.checkCancellation()
            do {
                try validateDirectory(backup.url, storeURL: storeURL)
                try StoreBackupValidation.validate(backup.url.appendingPathComponent(storeURL.lastPathComponent))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }

            let candidates = snapshot.backupDirectories.dropFirst(index + 1).filter {
                $0.name != snapshot.pendingRestoreBackupName
            }
            // Unexpected contents and links are not eligible for recursive removal.
            let backups = candidates.filter {
                (try? validateDirectory($0.url, storeURL: storeURL)) != nil
            }
            return StoreBackupCleanupPlan(backups: backups, retainedBackup: backup)
        }
        throw StoreBackupCleanupError.noValidatedBackup
    }

    static func delete(
        _ backup: StoreBackupSnapshot,
        storeURL: URL = StoreRecoveryManager.defaultStoreURL(),
        defaults: UserDefaults = .standard
    ) throws {
        try Task.checkCancellation()
        try validateDirectory(backup.url, storeURL: storeURL)
        let snapshot = StoreRecoveryManager.recoverySnapshot(storeURL: storeURL, defaults: defaults)
        guard backup.name != snapshot.pendingRestoreBackupName else {
            throw StoreBackupCleanupError.pendingRestore
        }
        let remaining = snapshot.backupDirectories.filter {
            $0.name != backup.name && (try? validateDirectory($0.url, storeURL: storeURL)) != nil
        }
        guard !remaining.isEmpty else { throw StoreBackupCleanupError.lastBackup }
        var hasCompatibleBackup = false
        for candidate in remaining {
            try Task.checkCancellation()
            do {
                try StoreBackupValidation.validate(candidate.url.appendingPathComponent(storeURL.lastPathComponent))
                hasCompatibleBackup = true
                break
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
        }
        guard hasCompatibleBackup else { throw StoreBackupCleanupError.noValidatedBackup }
        try Task.checkCancellation()
        try FileManager.default.removeItem(at: backup.url)
    }

    static func execute(
        _ plan: StoreBackupCleanupPlan,
        storeURL: URL = StoreRecoveryManager.defaultStoreURL(),
        defaults: UserDefaults = .standard
    ) throws {
        try Task.checkCancellation()
        try validateDirectory(plan.retainedBackup.url, storeURL: storeURL)
        try StoreBackupValidation.validate(plan.retainedBackup.url.appendingPathComponent(storeURL.lastPathComponent))
        let snapshot = StoreRecoveryManager.recoverySnapshot(storeURL: storeURL, defaults: defaults)
        let retainedIndex = snapshot.backupDirectories.firstIndex { $0.id == plan.retainedBackup.id }
        guard let retainedIndex else { throw StoreBackupCleanupError.backupsChanged }
        let olderIDs = Set(snapshot.backupDirectories.dropFirst(retainedIndex + 1).map(\.id))
        guard Set(plan.backups.map(\.id)).count == plan.backups.count else {
            throw StoreBackupCleanupError.backupsChanged
        }

        // Check the whole plan before removing anything. A changed restore request,
        // missing retained copy or newly added file must not cause partial cleanup.
        for backup in plan.backups {
            try Task.checkCancellation()
            guard olderIDs.contains(backup.id), backup.id != plan.retainedBackup.id else {
                throw StoreBackupCleanupError.backupsChanged
            }
            guard backup.name != snapshot.pendingRestoreBackupName else {
                throw StoreBackupCleanupError.pendingRestore
            }
            try validateDirectory(backup.url, storeURL: storeURL)
        }
        try Task.checkCancellation()
        for backup in plan.backups {
            try Task.checkCancellation()
            try FileManager.default.removeItem(at: backup.url)
        }
    }

    static func validateDirectory(_ url: URL, storeURL: URL) throws {
        let fileManager = FileManager.default
        let root = StoreBackupManager.backupsRootURL(for: storeURL).standardizedFileURL
        guard url.isFileURL,
              !url.pathComponents.contains(".."), !url.pathComponents.contains("."),
              url.standardizedFileURL.deletingLastPathComponent().path == root.path,
              try fileManager.attributesOfItem(atPath: root.path)[.type] as? FileAttributeType == .typeDirectory,
              try fileManager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory,
              url.resolvingSymlinksInPath().deletingLastPathComponent().path == root.resolvingSymlinksInPath().path else {
            throw StoreBackupCleanupError.unsafeDirectory
        }

        try validateContents(of: url, storeURL: storeURL)
    }

    static func validateContents(of url: URL, storeURL: URL) throws {
        let fileManager = FileManager.default
        let allowedNames = Set(StoreBackupManager.storeFileURLs(for: storeURL).map(\.lastPathComponent))
        let children = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        guard children.contains(where: { $0.lastPathComponent == storeURL.lastPathComponent }) else {
            throw StoreBackupCleanupError.unsafeDirectory
        }
        let isFull = children.contains { $0.lastPathComponent == AppBackupFiles.preferencesName }
        for child in children {
            if child.lastPathComponent == AppBackupFiles.preferencesName {
                _ = try AppBackupFiles.preferences(in: url)
                continue
            }
            if isFull && child.lastPathComponent == AppBackupFiles.appearanceName {
                guard try fileManager.attributesOfItem(atPath: child.path)[.type] as? FileAttributeType == .typeDirectory else {
                    throw StoreBackupCleanupError.unsafeDirectory
                }
                _ = try AppBackupFiles.wallpaperPaths(in: url)
                continue
            }
            if child.lastPathComponent == ChatDraftStore.directory(in: url).lastPathComponent {
                guard (try? ChatDraftStore.validatedFiles(in: child)) != nil else {
                    throw StoreBackupCleanupError.unsafeDirectory
                }
                continue
            }
            guard allowedNames.contains(child.lastPathComponent),
                  try fileManager.attributesOfItem(atPath: child.path)[.type] as? FileAttributeType == .typeRegular else {
                throw StoreBackupCleanupError.unsafeDirectory
            }
        }
    }
}

enum StoreBackupCleanupError: LocalizedError {
    case lastBackup
    case pendingRestore
    case noValidatedBackup
    case unsafeDirectory
    case backupsChanged

    var errorDescription: String? {
        switch self {
        case .lastBackup:
            "The last local backup is kept as a recovery option."
        case .pendingRestore:
            "This backup is scheduled for restoration and cannot be deleted."
        case .noValidatedBackup:
            "No compatible backup could be verified to keep for recovery. No cleanup was performed."
        case .unsafeDirectory:
            "This folder is not a regular local backup or contains unexpected files. Nothing in it was deleted."
        case .backupsChanged:
            "The backup list changed. Refresh it and review the cleanup again."
        }
    }
}
