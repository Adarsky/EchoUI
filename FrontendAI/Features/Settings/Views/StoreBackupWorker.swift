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
        prefix: String = "FrontendAI"
    ) throws -> FrontendAIBackupDocument {
        try Task.checkCancellation()
        let url = try PortableStoreBackup.makeBackupFile(from: files, snapshotLiveStore: snapshotLiveStore)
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

    func importFile(at url: URL) throws -> StoreBackupSnapshot {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        return try PortableStoreBackup.importBackupFile(at: url)
    }

    func validate(_ backup: StoreBackupSnapshot) throws {
        try Task.checkCancellation()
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
