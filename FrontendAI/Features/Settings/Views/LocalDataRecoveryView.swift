import SwiftUI

struct LocalDataRecoveryView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var backupAccess = PrivateChatAccess()
    @State private var operationTask: Task<Void, Never>?
    @State private var operationID: UUID?
    @State private var snapshot = StoreRecoverySnapshot(activeFiles: [], backupDirectories: [], pendingRestoreBackupName: nil)
    @State private var backupPendingRestore: StoreBackupSnapshot?
    @State private var exportDocument = FrontendAIBackupDocument()
    @State private var exportFileName = PortableStoreBackup.defaultFileName()
    @State private var recoveryMessage: StoreRecoveryMessage?
    @State private var isShowingRestoreConfirmation = false
    @State private var isShowingRestartNotice = false
    @State private var isShowingExporter = false
    @State private var isShowingImporter = false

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

            Section("Backups") {
                if snapshot.backupDirectories.isEmpty {
                    ContentUnavailableView(
                        "No Backups Found",
                        systemImage: "tray",
                        description: Text("No StoreBackups folder with SwiftData store files was found.")
                    )
                } else {
                    ForEach(snapshot.backupDirectories) { backup in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(backup.name)
                                        .font(.headline)
                                        .lineLimit(2)
                                    Text(backup.modifiedAt, style: .date)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Self.byteString(backup.totalByteCount))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            ForEach(backup.files) { file in
                                StoreRecoveryFileRow(file: file)
                                    .font(.caption)
                            }

                            Button {
                                backupPendingRestore = backup
                                isShowingRestoreConfirmation = true
                            } label: {
                                Label("Restore This Backup", systemImage: "arrow.clockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                exportFiles(backup.files, prefix: backup.name)
                            } label: {
                                Label("Export This Backup", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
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
                ProgressView("Preparing backup…")
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .navigationTitle("Local Data Recovery")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $isShowingExporter,
            document: exportDocument,
            contentType: .frontendAIBackup,
            defaultFilename: exportFileName
        ) { result in
            exportDocument = FrontendAIBackupDocument()
            backupAccess.lock()
            guard scenePhase != .background else { return }
            switch result {
            case .success:
                recoveryMessage = StoreRecoveryMessage(
                    title: "Backup Exported",
                    message: "The portable backup file was saved."
                )
            case let .failure(error):
                recoveryMessage = StoreRecoveryMessage(
                    title: "Export Failed",
                    message: error.localizedDescription
                )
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
        isShowingExporter = false
        isShowingImporter = false
        exportDocument = FrontendAIBackupDocument()
        isShowingRestoreConfirmation = false
        backupPendingRestore = nil
    }

    private func performOperation(_ title: String, operation: @escaping @MainActor () async throws -> Void) {
        guard operationID == nil, scenePhase != .background else { return }
        let id = UUID()
        operationID = id
        operationTask = Task { @MainActor in
            defer {
                if operationID == id {
                    operationID = nil
                    operationTask = nil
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
            let data = try await StoreBackupWorker.shared.export(files: files, snapshotLiveStore: snapshotLiveStore)
            try Task.checkCancellation()
            guard backupAccess.isUnlocked, scenePhase != .background else { return }
            exportDocument = FrontendAIBackupDocument(data: data)
            exportFileName = PortableStoreBackup.defaultFileName(prefix: prefix)
            isShowingExporter = true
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
}

private struct StoreRecoveryMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

private struct StoreRecoveryFileRow: View {
    let file: StoreRecoveryFileSnapshot

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .lineLimit(1)
                Text(file.modifiedAt, style: .time)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: file.byteCount, countStyle: .file))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    NavigationStack {
        LocalDataRecoveryView()
    }
}
