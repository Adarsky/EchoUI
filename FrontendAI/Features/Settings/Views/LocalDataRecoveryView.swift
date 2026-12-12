import SwiftUI

struct LocalDataRecoveryView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var backupAccess = PrivateChatAccess()
    @State private var operationTask: Task<Void, Never>?
    @State private var operationID: UUID?
    @State private var snapshot = StoreRecoverySnapshot(activeFiles: [], backupDirectories: [], pendingRestoreBackupName: nil)
    @State private var backupPendingRestore: StoreBackupSnapshot?
    @State private var exportDocument: FrontendAIBackupDocument?
    @State private var didExportBackup = false
    @State private var recoveryMessage: StoreRecoveryMessage?
    @State private var isShowingRestoreConfirmation = false
    @State private var isShowingRestartNotice = false
    @State private var isShowingExporter = false
    @State private var isShowingImporter = false
    @State private var cleanupPlan: StoreBackupCleanupPlan?
    @State private var isShowingCleanupConfirmation = false
    @State private var operationLabel = "Preparing backup…"

    var body: some View {
        List {
            Section {
                Button {
                    exportFiles(
                        snapshot.activeFiles,
                        prefix: "FrontendAI-active",
                        snapshotLiveStore: true
                    )
                } label: {
                    Label("Export Active Store", systemImage: "square.and.arrow.up")
                }
                .disabled(snapshot.activeFiles.isEmpty)

                Button {
                    isShowingImporter = true
                } label: {
                    Label("Import Backup File", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Portable Backup")
            } footer: {
                Text("Backup files contain all local chats, including private conversations. Export and restore require device authentication.")
            }

            Section {
                Button("Create Local Backup", systemImage: "externaldrive.badge.plus", action: createLocalBackup)
                    .disabled(snapshot.activeFiles.isEmpty)
            } footer: {
                Text("Save a recovery copy inside the app without opening Files. It appears under Backups below. This copy stays on this device and is removed if the app is deleted.")
            }

            Section("Active Store") {
                if snapshot.activeFiles.isEmpty {
                    ContentUnavailableView(
                        "No Active Store Files",
                        systemImage: "externaldrive.badge.questionmark",
                        description: Text("No SwiftData store files were found in Application Support.")
                    )
                } else {
                    ForEach(snapshot.activeFiles) { file in
                        StoreRecoveryFileRow(file: file)
                    }
                }
            }

            if !snapshot.backupDirectories.isEmpty {
                Section {
                    LabeledContent("Saved Backups", value: "\(snapshot.backupDirectories.count)")
                    LabeledContent("Backup Storage", value: Self.byteString(backupStorageByteCount))
                    Button("Clean Up Older Backups", systemImage: "trash", role: .destructive) {
                        prepareCleanup()
                    }
                    .disabled(snapshot.backupDirectories.count < 2)
                    .confirmationDialog(
                        "Delete \(cleanupPlan?.backups.count ?? 0) older backups?",
                        isPresented: $isShowingCleanupConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Delete Older Backups", role: .destructive, action: deleteOlderBackups)
                    } message: {
                        if let cleanupPlan {
                            Text("Free \(Self.byteString(cleanupPlan.totalByteCount)). Keep the newest verified backup and any backup scheduled for restore. Current chats stay on this device. Deleted backups cannot be recovered.")
                        }
                    }
                } header: {
                    Text("Backup Storage")
                } footer: {
                    Text("Cleanup keeps a verified recovery copy. Export any older versions you want to keep before deleting them.")
                }
            }

            Section("Backups") {
                if snapshot.backupDirectories.isEmpty {
                    ContentUnavailableView(
                        "No Backups Found",
                        systemImage: "tray",
                        description: Text("No StoreBackups folder with SwiftData store files was found.")
                    )
                } else {
                    ForEach(snapshot.backupDirectories) { backup in
                        StoreRecoveryBackupRow(
                            backup: backup,
                            isScheduledForRestore: snapshot.pendingRestoreBackupName == backup.name,
                            isLastBackup: snapshot.backupDirectories.count == 1,
                            restore: {
                                backupPendingRestore = backup
                                isShowingRestoreConfirmation = true
                            },
                            export: {
                                exportFiles(backup.files, prefix: backup.name)
                            },
                            delete: { deleteBackup(backup) }
                        )
                    }
                }
            }

            Section {
                Button {
                    refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            } footer: {
                Text("File details show names, sizes, and dates. Exported backups include conversation contents; store them privately.")
            }
        }
        .disabled(operationID != nil)
        .overlay {
            if operationID != nil {
                VStack(spacing: 16) {
                    ProgressView(operationLabel)
                    Button("Cancel", role: .cancel, action: cancelSensitiveOperation)
                }
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .navigationTitle("Local Data Recovery")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingExporter, onDismiss: finishExport) {
            if let exportDocument {
                BackupFileExporter(document: exportDocument) { exported in
                    didExportBackup = exported
                    isShowingExporter = false
                }
            }
        }
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.frontendAIBackup, .data],
            allowsMultipleSelection: false
        ) { result in
            importBackup(from: result)
        }
        .alert("Restore local data backup?", isPresented: $isShowingRestoreConfirmation) {
            Button("Restore", role: .destructive) {
                if let backupPendingRestore { scheduleRestore(backupPendingRestore) }
            }
            Button("Cancel", role: .cancel) {
                backupPendingRestore = nil
            }
        } message: {
            Text("The app will restore this backup on the next launch. The current active store will be backed up first.")
        }
        .alert("Restore Scheduled", isPresented: $isShowingRestartNotice) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Close FrontendAI from the app switcher, then open it again. The selected backup will be restored during startup.")
        }
        .alert(item: $recoveryMessage) { message in
            Alert(
                title: Text(message.title),
                message: Text(message.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .onAppear(perform: refresh)
        .onDisappear(perform: cancelSensitiveOperation)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { cancelSensitiveOperation() }
        }
    }

    private func cancelSensitiveOperation() {
        operationTask?.cancel()
        operationTask = nil
        operationID = nil
        backupAccess.lock()
        // Keep the source file alive until the picker has finished dismissing.
        // Deleting it while Files is copying can interrupt the export.
        if !isShowingExporter { clearExportDocument() }
        isShowingExporter = false
        didExportBackup = false
        isShowingImporter = false
        isShowingRestoreConfirmation = false
        backupPendingRestore = nil
        isShowingCleanupConfirmation = false
        cleanupPlan = nil
    }

    private func clearExportDocument() {
        guard let document = exportDocument else { return }
        exportDocument = nil
        Task { await StoreBackupWorker.shared.removeExport(document) }
    }

    private func finishExport() {
        clearExportDocument()
        backupAccess.lock()
        if didExportBackup, scenePhase != .background {
            recoveryMessage = StoreRecoveryMessage(
                title: "Backup Exported",
                message: "The portable backup file was saved."
            )
        }
        didExportBackup = false
    }

    private func performOperation(
        _ title: String,
        progress: String = "Preparing backup…",
        operation: @escaping @MainActor () async throws -> Void
    ) {
        guard operationID == nil, scenePhase != .background else { return }
        let id = UUID()
        operationLabel = progress
        operationID = id
        operationTask = Task { @MainActor in
            defer {
                if operationID == id {
                    operationID = nil
                    operationTask = nil
                    if !isShowingExporter { backupAccess.lock() }
                }
            }
            do {
                try await operation()
            } catch {
                guard !Task.isCancelled, operationID == id else { return }
                recoveryMessage = StoreRecoveryMessage(title: title, message: error.localizedDescription)
            }
        }
    }

    private func refresh() {
        performOperation("Could Not Refresh") {
            let result = await StoreBackupWorker.shared.snapshot()
            try Task.checkCancellation()
            snapshot = result
        }
    }

    private func exportFiles(
        _ files: [StoreRecoveryFileSnapshot],
        prefix: String,
        snapshotLiveStore: Bool = false
    ) {
        performOperation("Export Failed") {
            guard try await backupAccess.authorizeBackupAccess() else { return }
            let document = try await StoreBackupWorker.shared.export(
                files: files, snapshotLiveStore: snapshotLiveStore, prefix: prefix
            )
            guard !Task.isCancelled, backupAccess.isUnlocked, scenePhase != .background else {
                await StoreBackupWorker.shared.removeExport(document)
                return
            }
            clearExportDocument()
            exportDocument = document
            didExportBackup = false
            isShowingExporter = true
        }
    }

    private func createLocalBackup() {
        performOperation("Could Not Create Backup", progress: "Saving local backup…") {
            guard try await backupAccess.authorizeBackupAccess() else { return }
            _ = try await StoreBackupWorker.shared.createLocalBackup(files: snapshot.activeFiles)
            try Task.checkCancellation()
            snapshot = await StoreBackupWorker.shared.snapshot()
            try Task.checkCancellation()
            recoveryMessage = StoreRecoveryMessage(
                title: "Local Backup Created",
                message: "The recovery copy is listed under Backups. You can restore it here or export it later. It is stored only inside this app on this device."
            )
        }
    }

    private func importBackup(from result: Result<[URL], Error>) {
        performOperation("Import Failed") {
            guard let url = try result.get().first else { return }
            let backup = try await StoreBackupWorker.shared.importFile(at: url)
            try Task.checkCancellation()
            snapshot = await StoreBackupWorker.shared.snapshot()
            try Task.checkCancellation()
            backupPendingRestore = backup
            isShowingRestoreConfirmation = true
        }
    }

    private func scheduleRestore(_ backup: StoreBackupSnapshot) {
        performOperation("Could Not Restore Backup") {
            guard try await backupAccess.authorizeBackupAccess() else { return }
            try await StoreBackupWorker.shared.validate(backup)
            try Task.checkCancellation()
            guard backupAccess.isUnlocked, scenePhase != .background else { return }
            StoreRecoveryManager.scheduleRestore(backup)
            backupAccess.lock()
            snapshot = await StoreBackupWorker.shared.snapshot()
            try Task.checkCancellation()
            isShowingRestartNotice = true
        }
    }

    private static func byteString(_ byteCount: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }

    private var backupStorageByteCount: Int64 {
        snapshot.backupDirectories.reduce(0) { $0 + $1.totalByteCount }
    }

    private func prepareCleanup() {
        performOperation("Could Not Prepare Cleanup", progress: "Checking recovery copies…") {
            let plan = try await StoreBackupWorker.shared.prepareCleanup()
            try Task.checkCancellation()
            guard !plan.backups.isEmpty else {
                recoveryMessage = StoreRecoveryMessage(
                    title: "No Older Backups to Delete",
                    message: "The remaining copies are kept for recovery or a scheduled restore."
                )
                return
            }
            cleanupPlan = plan
            isShowingCleanupConfirmation = true
        }
    }

    private func deleteOlderBackups() {
        guard let cleanupPlan else { return }
        self.cleanupPlan = nil
        performOperation("Could Not Delete Backups", progress: "Cleaning up backups…") {
            do {
                try await StoreBackupWorker.shared.executeCleanup(cleanupPlan)
            } catch {
                snapshot = await StoreBackupWorker.shared.snapshot()
                throw error
            }
            snapshot = await StoreBackupWorker.shared.snapshot()
            try Task.checkCancellation()
            recoveryMessage = StoreRecoveryMessage(
                title: "Backups Deleted",
                message: "Deleted \(cleanupPlan.backups.count) older backups (\(Self.byteString(cleanupPlan.totalByteCount))). Current chats and the retained recovery copies are unchanged."
            )
        }
    }

    private func deleteBackup(_ backup: StoreBackupSnapshot) {
        performOperation("Could Not Delete Backup", progress: "Deleting backup…") {
            do {
                try await StoreBackupWorker.shared.deleteBackup(backup)
            } catch {
                snapshot = await StoreBackupWorker.shared.snapshot()
                throw error
            }
            snapshot = await StoreBackupWorker.shared.snapshot()
            try Task.checkCancellation()
        }
    }
}

private struct StoreRecoveryMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

#Preview {
    NavigationStack {
        LocalDataRecoveryView()
    }
}
