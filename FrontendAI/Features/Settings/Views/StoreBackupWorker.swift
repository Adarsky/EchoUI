import Foundation

/// File access, SQLite snapshots, migration, and JSON coding stay off the UI actor.
/// Only file URLs and immutable values cross the actor boundary.
actor StoreBackupWorker {
    static let shared = StoreBackupWorker()

    func snapshot() -> StoreRecoverySnapshot {
        StoreRecoveryManager.recoverySnapshot()
    }

    func export(files: [StoreRecoveryFileSnapshot], snapshotLiveStore: Bool) throws -> FrontendAIBackupDocument {
        try Task.checkCancellation()
        return FrontendAIBackupDocument(url: try PortableStoreBackup.makeBackupFile(from: files, snapshotLiveStore: snapshotLiveStore))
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
