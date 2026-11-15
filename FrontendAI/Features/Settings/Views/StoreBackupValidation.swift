import CoreData
import Foundation
import SQLite3
import SwiftData

enum StoreBackupValidation {
    /// Reads only the supplied backup. Migration and validation run on a disposable copy,
    /// so an incompatible store never replaces or modifies the active database.
    static func preparedCopy(of storeURL: URL) throws -> URL {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("ValidatedStore-\(UUID().uuidString)", isDirectory: true)
        let candidate = directory.appendingPathComponent("FrontendAI.store")
        do {
            try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
            guard fileManager.fileExists(atPath: storeURL.path) else { throw PortableStoreBackupError.noStoreFile }
            let originals = StoreBackupManager.storeFileURLs(for: storeURL)
            let destinations = StoreBackupManager.storeFileURLs(for: candidate)
            var remainingBytes = PortableStoreBackup.maximumStoreByteCount
            for (source, destination) in zip(originals, destinations) where fileManager.fileExists(atPath: source.path) {
                try Task.checkCancellation()
                remainingBytes -= try PortableStoreBackup.copyBoundedFile(
                    from: source, to: destination, maximumByteCount: remainingBytes
                )
            }
            try checkIntegrity(at: candidate)
            try checkSchemaAndMigrate(at: candidate)
            // Produce one self-contained file, including any additive migration in its WAL.
            let snapshot = directory.appendingPathComponent("Validated.store")
            try SQLiteStoreSnapshot.writeSnapshot(
                from: candidate, to: snapshot, maximumByteCount: PortableStoreBackup.maximumStoreByteCount
            )
            for file in destinations where fileManager.fileExists(atPath: file.path) {
                try fileManager.removeItem(at: file)
            }
            try fileManager.moveItem(at: snapshot, to: candidate)
            return candidate
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }

    static func validate(_ storeURL: URL) throws {
        let copy = try preparedCopy(of: storeURL)
        try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
    }

    private static func checkIntegrity(at url: URL) throws {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil)
        defer { if let database { sqlite3_close(database) } }
        guard status == SQLITE_OK, let database else { throw PortableStoreBackupError.invalidStoreFile }
        sqlite3_limit(database, SQLITE_LIMIT_LENGTH, 96 * 1_024 * 1_024)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA quick_check", -1, &statement, nil) == SQLITE_OK,
              let statement else { throw PortableStoreBackupError.invalidStoreFile }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let text = sqlite3_column_text(statement, 0), String(cString: text) == "ok",
              sqlite3_step(statement) == SQLITE_DONE else { throw PortableStoreBackupError.invalidStoreFile }
    }

    private static func checkSchemaAndMigrate(at url: URL) throws {
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: url, options: [NSReadOnlyPersistentStoreOption: true]
        )
        guard let hashes = metadata[NSStoreModelVersionHashesKey] as? [String: Data] else {
            throw PortableStoreBackupError.incompatibleStore
        }
        let names = Set(hashes.keys.map { $0.split(separator: ".").last.map(String.init) ?? $0 })
        guard Set(["BotModel", "APIServer", "ChatHistory", "ChatMessageEntity", "PersonaModel"]).isSubset(of: names) else {
            throw PortableStoreBackupError.incompatibleStore
        }
        let schema = StoreSchema.make()
        let configuration = ModelConfiguration("BackupValidation", schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        _ = try context.fetchCount(FetchDescriptor<BotModel>())
        _ = try context.fetchCount(FetchDescriptor<APIServer>())
        _ = try context.fetchCount(FetchDescriptor<ChatHistory>())
        _ = try context.fetchCount(FetchDescriptor<ChatMessageEntity>())
        _ = try context.fetchCount(FetchDescriptor<PersonaModel>())
        _ = try context.fetchCount(FetchDescriptor<ChatFolder>())
    }
}
