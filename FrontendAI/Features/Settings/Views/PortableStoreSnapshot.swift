import Foundation
import SQLite3

/// Only portable copies are scrubbed. Never migrate credentials or open the live store for writing.
enum PortableStoreSnapshot {
    static func write(from source: URL, to destination: URL) throws {
        try Task.checkCancellation()
        let manager = FileManager.default
        let sidecars = ["-wal", "-shm", "-journal"].map { URL(fileURLWithPath: destination.path + $0) }
        let outputs = [destination] + sidecars
        guard !outputs.contains(where: { manager.fileExists(atPath: $0.path) }) else {
            throw CocoaError(.fileWriteFileExists)
        }
        var finished = false
        defer {
            if !finished {
                for url in outputs { try? manager.removeItem(at: url) }
            }
        }

        // VACUUM INTO reads a consistent snapshot including committed WAL pages. Rebuilding
        // the database also discards free space that may still hold previously migrated keys.
        // Apple SQLite requires a new file, inside the caller's protected staging directory.
        try withDatabase(at: source, mode: SQLITE_OPEN_READONLY) { db in
            try destination.path.withCString { path in
                let statement = try prepare("VACUUM INTO ?", in: db)
                defer { sqlite3_finalize(statement) }
                try check(sqlite3_bind_text(statement, 1, path, -1, nil))
                try check(sqlite3_step(statement), expecting: SQLITE_DONE)
            }
        }
        try StoreFileProtectionManager.protectItem(destination)
        try scrub(at: destination, sanitizeEndpoints: true)
        guard !sidecars.contains(where: { manager.fileExists(atPath: $0.path) }) else {
            throw PortableStoreBackupError.snapshotFailed("The portable snapshot still has a database journal.")
        }
        try Task.checkCancellation()
        finished = true
    }

    /// Call only on a disposable imported store, before SwiftData gets a chance to
    /// migrate an old plaintext key to the receiving device's Keychain.
    static func removeLegacyKeys(at url: URL) throws {
        try scrub(at: url, sanitizeEndpoints: false)
    }

    private static func scrub(at url: URL, sanitizeEndpoints: Bool) throws {
        try withDatabase(at: url, mode: SQLITE_OPEN_READWRITE) { db in
            let columns = try serverColumns(in: db)
            let keyColumns = ["ZAPIKEY", "ZLEGACYAPIKEYSTORAGE"].filter(columns.contains)
            var assignments = keyColumns.map { "\($0) = NULL" }
            var predicates = keyColumns.map { "\($0) IS NOT NULL" }
            if sanitizeEndpoints, columns.contains("ZBASEURL") {
                try registerEndpointFilter(in: db)
                assignments.append("ZBASEURL = portable_endpoint(ZBASEURL)")
                predicates.append("instr(ZBASEURL, '@') OR instr(ZBASEURL, '?')")
            }
            guard !assignments.isEmpty else { return }
            // Overwrite the bytes of active credentials as their rows are updated.
            let sql = """
                PRAGMA secure_delete = ON;
                UPDATE ZAPISERVER SET \(assignments.joined(separator: ", "))
                WHERE \(predicates.joined(separator: " OR "));
                """
            try check(sqlite3_exec(db, sql, nil, nil, nil))
        }
    }

    private static func serverColumns(in db: OpaquePointer) throws -> Set<String> {
        let statement = try prepare("PRAGMA table_info('ZAPISERVER')", in: db)
        defer { sqlite3_finalize(statement) }
        var columns: Set<String> = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            if let name = sqlite3_column_text(statement, 1) {
                columns.insert(String(cString: name).uppercased())
            }
            status = sqlite3_step(statement)
        }
        try check(status, expecting: SQLITE_DONE)
        return columns
    }

    // Keep endpoint paths and non-credential parameters (e.g. api-version) intact.
    private static func registerEndpointFilter(in db: OpaquePointer) throws {
        try check(sqlite3_create_function_v2(db, "portable_endpoint", 1, SQLITE_UTF8 | SQLITE_DIRECTONLY, nil, {
            context, _, values in
            guard let text = sqlite3_value_text(values?[0]) else {
                sqlite3_result_null(context)
                return
            }
            guard let filtered = PortableStoreSnapshot.filteredEndpoint(String(cString: text)) else {
                sqlite3_result_error(context, "Invalid server URL", -1)
                return
            }
            sqlite3_result_text(context, filtered, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }, nil, nil, nil))
    }

    private static func filteredEndpoint(_ raw: String) -> String? {
        let prefix = raw.contains("://") || raw.hasPrefix("//") ? "" : "//"
        guard var url = URLComponents(string: prefix + raw) else { return nil }
        let names: Set<String> = [
            "key", "apikey", "xapikey", "token", "accesstoken", "bearertoken", "authtoken",
            "authorization", "auth", "password", "secret", "clientsecret", "apisecret"
        ]
        let items = url.percentEncodedQueryItems ?? []
        let retained = items.filter { item in
            let name = (item.name.removingPercentEncoding ?? item.name).lowercased()
            return !names.contains(name.filter { $0 != "_" && $0 != "-" })
        }
        guard url.user != nil || url.password != nil || items.count != retained.count else { return raw }
        url.user = nil
        url.password = nil
        if items.count != retained.count {
            url.percentEncodedQueryItems = retained.isEmpty ? nil : retained
        }
        return url.string.map { String($0.dropFirst(prefix.count)) }
    }

    private static func withDatabase(at url: URL, mode: Int32, body: (OpaquePointer) throws -> Void) throws {
        try Task.checkCancellation()
        var connection: OpaquePointer?
        defer { if let connection { sqlite3_close(connection) } }
        let flags = mode | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_FILEPROTECTION_COMPLETE
        try check(sqlite3_open_v2(url.path, &connection, flags, nil))
        guard let db = connection else { throw PortableStoreBackupError.invalidStoreFile }
        sqlite3_busy_timeout(db, 5_000)
        sqlite3_progress_handler(db, 10_000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        try check(sqlite3_exec(db, "PRAGMA trusted_schema = OFF", nil, nil, nil))
        try body(db)
        try Task.checkCancellation()
    }

    private static func prepare(_ sql: String, in db: OpaquePointer) throws -> OpaquePointer {
        var statement: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &statement, nil))
        guard let statement else { throw PortableStoreBackupError.invalidStoreFile }
        return statement
    }

    private static func check(_ status: Int32, expecting expected: Int32 = SQLITE_OK) throws {
        guard status == expected else {
            try Task.checkCancellation()
            throw PortableStoreBackupError.snapshotFailed(String(cString: sqlite3_errstr(status)))
        }
    }
}
