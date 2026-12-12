import Foundation

enum LocalStoreBackup {
    /// Publishes a complete recovery point without opening a document picker.
    /// The hidden staging directory keeps interrupted snapshots out of the backup list.
    static func create(
        from files: [StoreRecoveryFileSnapshot],
        storeURL: URL = StoreRecoveryManager.defaultStoreURL()
    ) throws -> StoreBackupSnapshot {
        try Task.checkCancellation()
        guard let source = files.first(where: { $0.exists && $0.name == "FrontendAI.store" }) else {
            throw PortableStoreBackupError.noStoreFile
        }

        let fileManager = FileManager.default
        let root = StoreBackupManager.backupsRootURL(for: storeURL)
        let identifier = UUID().uuidString
        let timestamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let staging = root.appendingPathComponent(".LocalBackup-\(identifier)", isDirectory: true)
        let destination = root.appendingPathComponent("Local-\(timestamp)-\(identifier)", isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(root, excludeFromDeviceBackup: true)
        defer { try? fileManager.removeItem(at: staging) }

        try StoreFileProtectionManager.protectDirectory(staging, excludeFromDeviceBackup: true)
        try SQLiteStoreSnapshot.writeSnapshot(
            from: source.url,
            to: staging.appendingPathComponent("FrontendAI.store"),
            maximumByteCount: PortableStoreBackup.maximumStoreByteCount
        )
        try Task.checkCancellation()
        // Rename on the same volume makes the completed backup visible all at once.
        try fileManager.moveItem(at: staging, to: destination)
        return StoreBackupSnapshot(
            url: destination,
            files: [StoreRecoveryFileSnapshot(url: destination.appendingPathComponent("FrontendAI.store"))]
        )
    }
}
