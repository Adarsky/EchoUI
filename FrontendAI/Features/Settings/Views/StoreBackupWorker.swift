import Foundation

/// File access, SQLite snapshots, migration, and JSON coding stay off the UI actor.
/// Only file URLs and immutable values cross the actor boundary.
actor StoreBackupWorker {
    static let shared = StoreBackupWorker()

    func snapshot() -> StoreRecoverySnapshot {
        StoreRecoveryManager.recoverySnapshot()
    }

    func export(
        files: [StoreRecoveryFileSnapshot],
        snapshotLiveStore: Bool,
        prefix: String = "FrontendAI",
        includeAppData: Bool = false,
        password: String? = nil,
        encryptionEvent: (@Sendable (BackupEncryptionEvent) -> Void)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> FrontendAIBackupDocument {
        try Task.checkCancellation()
        let url = try PortableStoreBackup.makeBackupFile(
            from: files, snapshotLiveStore: snapshotLiveStore,
            includeAppData: includeAppData, password: password,
            encryptionEvent: encryptionEvent, progress: progress
        )
        do {
            try Task.checkCancellation()
            let destination = url.deletingLastPathComponent()
                .appendingPathComponent(PortableStoreBackup.defaultFileName(prefix: prefix))
            try FileManager.default.moveItem(at: url, to: destination)
            return FrontendAIBackupDocument(url: destination)
        } catch {
            FrontendAIBackupDocument(url: url).removeTemporaryFile()
            throw error
        }
    }

    func removeExport(_ document: FrontendAIBackupDocument) {
        document.removeTemporaryFile()
    }

    func createLocalBackup(files: [StoreRecoveryFileSnapshot]) throws -> StoreBackupSnapshot {
        try LocalStoreBackup.create(from: files)
    }

    func importFile(
        at url: URL, password: String? = nil, progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> StoreBackupSnapshot {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        return try PortableStoreBackup.importBackupFile(at: url, password: password, progress: progress)
    }

    func validate(_ backup: StoreBackupSnapshot) throws {
        try Task.checkCancellation()
        try StoreBackupCleanup.validateDirectory(backup.url, storeURL: StoreRecoveryManager.defaultStoreURL())
        try StoreBackupValidation.validate(backup.url.appendingPathComponent("FrontendAI.store"))
        try Task.checkCancellation()
    }

    func prepareCleanup() throws -> StoreBackupCleanupPlan {
        try StoreBackupCleanup.makePlan()
    }

    func executeCleanup(_ plan: StoreBackupCleanupPlan) throws {
        try StoreBackupCleanup.execute(plan)
    }

    func deleteBackup(_ backup: StoreBackupSnapshot) throws {
        try StoreBackupCleanup.delete(backup)
    }
}
