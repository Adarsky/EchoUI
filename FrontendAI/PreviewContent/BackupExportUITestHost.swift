#if DEBUG
import SQLite3
import SwiftUI

/// Exercises the production exporter with a real large file, without device
/// authentication or access to the user's active database.
struct BackupExportUITestHost: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var document: FrontendAIBackupDocument?
    @State private var isShowingExporter = false
    @State private var status = "Preparing test backup"
    @State private var byteCount: Int64 = 0
    @State private var interactionCount = 0

    var body: some View {
        NavigationStack {
            Form {
                Text(status)
                    .accessibilityIdentifier("backup.status")
                Text(verbatim: String(byteCount))
                    .accessibilityIdentifier("backup.bytes")
                Button("Export Test Backup") {
                    isShowingExporter = true
                }
                .disabled(document == nil)
                Button("Check Responsiveness") {
                    interactionCount += 1
                }
                Text("Interactions: \(interactionCount)")
                    .accessibilityIdentifier("backup.interactions")
                Button("Finish Backup Test") {
                    document?.removeTemporaryFile()
                    document = nil
                    status = "Test Backup Removed"
                }
            }
            .navigationTitle("Backup Export Test")
        }
        .task {
            guard document == nil else { return }
            do {
                let prepared = try await BackupExportUITestFixture().prepare()
                guard !Task.isCancelled else {
                    prepared.removeTemporaryFile()
                    return
                }
                byteCount = StoreRecoveryFileSnapshot(url: prepared.url).byteCount
                document = prepared
                status = "Backup Ready"
            } catch {
                status = "Preparation Failed: \(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $isShowingExporter) {
            if let document {
                BackupFileExporter(document: document) { exported in
                    status = exported ? "Backup Exported" : "Export Canceled"
                    isShowingExporter = false
                }
            }
        }
        .onDisappear {
            isShowingExporter = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { isShowingExporter = false }
        }
    }
}

private actor BackupExportUITestFixture {
    func prepare() throws -> FrontendAIBackupDocument {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupExportUITest-\(UUID().uuidString)", isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("FrontendAI.store")
        var database: OpaquePointer?
        guard sqlite3_open(source.path, &database) == SQLITE_OK else {
            if let database { sqlite3_close(database) }
            throw PortableStoreBackupError.invalidStoreFile
        }
        defer { sqlite3_close(database) }
        // 110 actual MiB of SQLite pages: no giant Swift Data/String allocation.
        let sql = """
            CREATE TABLE payload(value BLOB);
            WITH RECURSIVE entries(number) AS (
                SELECT 1 UNION ALL SELECT number + 1 FROM entries WHERE number < 110
            ) INSERT INTO payload SELECT zeroblob(1048576) FROM entries;
            """
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw PortableStoreBackupError.invalidStoreFile
        }
        try Task.checkCancellation()
        let files = StoreBackupManager.storeFileURLs(for: source).map(StoreRecoveryFileSnapshot.init)
        return FrontendAIBackupDocument(url: try PortableStoreBackup.makeBackupFile(from: files, snapshotLiveStore: true))
    }
}
#endif
