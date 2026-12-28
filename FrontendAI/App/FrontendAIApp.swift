import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
#endif

@main
struct FrontendAIApp: App {

    @StateObject private var apiManager = APIManager()
    @State private var personaManager = PersonaManager()
    @State private var storeBootstrap: StoreBootstrapResult = .loading
    @State private var isBootstrapping = false

    var body: some Scene {
        WindowGroup {
            Group {
                switch storeBootstrap {
                case .loading:
                    LoadScreen()
                case let .ready(container, recoveryNotice):
                    FrontendAIAppRoot(
                        modelContainer: container,
                        recoveryNotice: recoveryNotice,
                        personaManager: personaManager
                    )
                    .environmentObject(apiManager)
                    .environment(personaManager)
                    .modifier(LaunchReveal(enabled: recoveryNotice == nil))
                case let .failed(failure):
                    StoreStartupFailureView(failure: failure)
                case .protectedDataUnavailable:
                    LoadScreen(isWaitingForUnlock: true)
                        .onAppear(perform: retryStoreBootstrapIfProtectedDataIsAvailable)
                        .retryingWhenProtectedDataBecomesAvailable(retryStoreBootstrap)
                }
            }
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--loading-screen-ui-testing") { return }
                #endif
                if case .loading = storeBootstrap { retryStoreBootstrap() }
            }
        }
    }

    private func retryStoreBootstrapIfProtectedDataIsAvailable() {
        guard StoreBootstrap.isProtectedDataAvailable else { return }
        retryStoreBootstrap()
    }

    private func retryStoreBootstrap() {
        guard !isBootstrapping else { return }
        guard StoreBootstrap.isProtectedDataAvailable else {
            storeBootstrap = .protectedDataUnavailable
            return
        }
        isBootstrapping = true
        storeBootstrap = .loading
        Task {
            let result = await StoreBootstrapWorker.shared.bootstrap()
            if case let .ready(_, notice) = result, notice?.didRestoreBackup == true {
                // Preferences may have changed since the app initialized.
                personaManager = PersonaManager()
            }
            // The device may have locked while file access or migration was in progress.
            storeBootstrap = StoreBootstrap.isProtectedDataAvailable ? result : .protectedDataUnavailable
            isBootstrapping = false
        }
    }
}

private struct FrontendAIAppRoot: View {
    let modelContainer: ModelContainer
    let personaManager: PersonaManager
    @State private var recoveryNotice: StoreRecoveryNotice?

    init(
        modelContainer: ModelContainer,
        recoveryNotice: StoreRecoveryNotice?,
        personaManager: PersonaManager
    ) {
        self.modelContainer = modelContainer
        self.personaManager = personaManager
        self._recoveryNotice = State(initialValue: recoveryNotice)
    }

    var body: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--stories-ui-testing") {
                StoriesUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--character-editor-ui-testing") {
                CharacterEditorUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--personas-ui-testing") {
                PersonasUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--folder-paging-ui-testing") {
                FolderPagingUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--chat-archive-ui-testing") {
                ChatArchiveUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--character-profile-ui-testing") {
                CharacterProfileUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--streaming-chat-ui-testing") {
                StreamingChatUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--branching-chat-ui-testing") {
                BranchingChatUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--markdown-ui-testing") {
                MarkdownUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--message-editor-ui-testing") {
                MessageEditorUITestHost()
            } else if ProcessInfo.processInfo.arguments.contains("--backup-export-ui-testing") {
                BackupExportUITestHost()
            } else {
                MainPage()
            }
            #else
            MainPage()
            #endif
        }
            .modifier(ChatBranchMenuHost())
            .environment(personaManager)
            .modelContainer(modelContainer)
            .onAppear {
                Task {
                    let descriptor = FetchDescriptor<PersonaModel>()
                    let context = ModelContext(modelContainer)
                    let allPersonas = try? context.fetch(descriptor)
                    personaManager.restoreActivePersona(from: allPersonas ?? [])
                }
            }
            .alert(
                "Local Data Store Recovered",
                isPresented: Binding(
                    get: { recoveryNotice != nil },
                    set: { isPresented in
                        if !isPresented {
                            recoveryNotice = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    recoveryNotice = nil
                }
            } message: {
                Text(recoveryNotice?.message ?? "")
            }
    }
}

@MainActor
private enum StoreBootstrap {
    static var isProtectedDataAvailable: Bool {
        #if os(iOS)
        UIApplication.shared.isProtectedDataAvailable
        #else
        true
        #endif
    }
}

private actor StoreBootstrapWorker {
    static let shared = StoreBootstrapWorker()

    func bootstrap() -> StoreBootstrapResult {
        let schema = StoreSchema.make()

        let modelConfiguration = ModelConfiguration(
            "FrontendAI",
            schema: schema,
            isStoredInMemoryOnly: false
        )
        let storeURL = modelConfiguration.url

        let restoreNotice: StoreRecoveryNotice?
        do {
            restoreNotice = try StoreRecoveryManager.performPendingRestoreIfNeeded(storeURL: storeURL)
        } catch {
            return .failed(
                StoreStartupFailure(
                    title: "Could Not Restore Local Data",
                    message: "The app could not restore the selected local data backup. No fresh store was created.\n\n\(error.localizedDescription)"
                )
            )
        }

        do {
            try StoreFileProtectionManager.protectStoreDirectory(for: storeURL)
            let container = try ModelContainer(for: schema, configurations: [modelConfiguration])
            try StoreFileProtectionManager.protectStoreFiles(for: storeURL)
            try? StoreFileProtectionManager.protectExistingStoreBackups(near: storeURL)
            return .ready(container, recoveryNotice: restoreNotice)
        } catch {
            print("SwiftData store open failed. No automatic recovery was performed: \(error)")
            return .failed(
                StoreStartupFailure(
                    title: "Could Not Open Local Data",
                    message: "The app could not open the local data store. No reset was performed, and no store files were moved.\n\n\(error.localizedDescription)"
                )
            )
        }
    }

}

private enum StoreBootstrapResult: Sendable {
    case loading
    case ready(ModelContainer, recoveryNotice: StoreRecoveryNotice?)
    case failed(StoreStartupFailure)
    case protectedDataUnavailable
}

struct StoreRecoveryNotice: Identifiable, Sendable {
    let id = UUID()
    let backupDirectory: URL
    let originalErrorDescription: String
    var didRestoreBackup = false

    var message: String {
        if didRestoreBackup {
            return "The selected local data backup was restored.\n\nBackup:\n\(backupDirectory.path)"
        }

        return "The previous local data store could not be opened, so it was moved to a backup and a fresh store was created.\n\nBackup:\n\(backupDirectory.path)"
    }
}

struct StoreStartupFailure: Sendable {
    let title: String
    let message: String
}

enum StoreBackupManager {
    static func storeFileURLs(for storeURL: URL) -> [URL] {
        [
            storeURL,
            URL(fileURLWithPath: storeURL.path + "-shm"),
            URL(fileURLWithPath: storeURL.path + "-wal")
        ]
    }

    static func backupsRootURL(for storeURL: URL) -> URL {
        storeURL
            .deletingLastPathComponent()
            .appendingPathComponent("StoreBackups", isDirectory: true)
    }

    static func backupStoreFiles(
        at storeURL: URL, date: Date = Date(), preferences: BackupPreferences? = nil
    ) throws -> URL {
        let fileManager = FileManager.default
        let backupsRoot = backupsRootURL(for: storeURL)
        let root = storeURL.deletingLastPathComponent()
        let drafts = ChatDraftStore.directory(in: root)
        var folders: [URL] = []
        if fileManager.fileExists(atPath: drafts.path) {
            _ = try ChatDraftStore.validatedFiles(in: drafts)
            folders.append(drafts)
        }
        if preferences != nil, fileManager.fileExists(atPath: AppBackupFiles.appearance(in: root).path) {
            _ = try AppBackupFiles.wallpaperPaths(in: root)
            folders.append(AppBackupFiles.appearance(in: root))
        }

        try StoreFileProtectionManager.protectDirectory(backupsRoot, excludeFromDeviceBackup: true)

        let backupDirectory = backupsRoot.appendingPathComponent(
            "FrontendAI-\(backupTimestamp(for: date))-\(String(UUID().uuidString.prefix(8)))",
            isDirectory: true
        )
        try StoreFileProtectionManager.protectDirectory(backupDirectory, excludeFromDeviceBackup: true)

        let originals = storeFileURLs(for: storeURL).filter { fileManager.fileExists(atPath: $0.path) }
        // Complete the backup before removing any original file. If the process dies
        // midway through removal, one directory still contains the complete old store.
        do {
            if let preferences { try AppBackupFiles.write(preferences, in: backupDirectory) }
            for sourceURL in originals {
                let destinationURL = backupDirectory.appendingPathComponent(sourceURL.lastPathComponent)
                try PortableStoreBackup.copyStoreFile(from: sourceURL, to: destinationURL)
            }
        } catch {
            try? fileManager.removeItem(at: backupDirectory)
            throw error
        }
        do {
            for folder in folders {
                let archived = backupDirectory.appendingPathComponent(folder.lastPathComponent)
                try fileManager.moveItem(at: folder, to: archived)
                try StoreFileProtectionManager.protectContentsRecursively(at: archived)
            }
            for sourceURL in originals { try fileManager.removeItem(at: sourceURL) }
        } catch {
            for sourceURL in originals where !fileManager.fileExists(atPath: sourceURL.path) {
                try fileManager.copyItem(at: backupDirectory.appendingPathComponent(sourceURL.lastPathComponent), to: sourceURL)
            }
            for folder in folders where !fileManager.fileExists(atPath: folder.path) {
                try fileManager.moveItem(at: backupDirectory.appendingPathComponent(folder.lastPathComponent), to: folder)
            }
            throw error
        }

        return backupDirectory
    }

    private static func backupTimestamp(for date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
            .string(from: date)
            .replacingOccurrences(of: ":", with: "-")
    }
}

enum StoreRecoveryManager {
    private static let pendingRestoreBackupNameKey = "pendingStoreBackupRestoreName"

    static func defaultStoreURL() -> URL {
        let schema = StoreSchema.make()
        return ModelConfiguration(
            "FrontendAI",
            schema: schema,
            isStoredInMemoryOnly: false
        ).url
    }

    static func recoverySnapshot(
        storeURL: URL = defaultStoreURL(),
        defaults: UserDefaults = .standard
    ) -> StoreRecoverySnapshot {
        let fileManager = FileManager.default

        let activeFiles = StoreBackupManager.storeFileURLs(for: storeURL)
            .map { StoreRecoveryFileSnapshot(url: $0) }
            .filter(\.exists)

        let backupsRootURL = StoreBackupManager.backupsRootURL(for: storeURL)
        let backupDirectories = backupDirectories(in: backupsRootURL, fileManager: fileManager)
            .map { backupSnapshot(in: $0, storeURL: storeURL) }
            .filter { !$0.files.isEmpty }

        return StoreRecoverySnapshot(
            activeFiles: activeFiles,
            backupDirectories: backupDirectories.sorted { lhs, rhs in
                if lhs.modifiedAt == rhs.modifiedAt { return lhs.name > rhs.name }
                return lhs.modifiedAt > rhs.modifiedAt
            },
            pendingRestoreBackupName: defaults.string(forKey: pendingRestoreBackupNameKey)
        )
    }

    static func scheduleRestore(_ backup: StoreBackupSnapshot, defaults: UserDefaults = .standard) {
        defaults.set(backup.url.lastPathComponent, forKey: pendingRestoreBackupNameKey)
    }

    static func backupSnapshot(in directory: URL, storeURL: URL) -> StoreBackupSnapshot {
        let drafts = (try? ChatDraftStore.validatedFiles(in: ChatDraftStore.directory(in: directory))) ?? []
        let preferences = StoreRecoveryFileSnapshot(url: directory.appendingPathComponent(AppBackupFiles.preferencesName))
        let wallpapers = (try? AppBackupFiles.wallpaperPaths(in: directory)) ?? []
        return StoreBackupSnapshot(
            url: directory,
            files: StoreBackupManager.storeFileURLs(for: storeURL)
                .map { directory.appendingPathComponent($0.lastPathComponent) }
                .map { StoreRecoveryFileSnapshot(url: $0) }
                .filter(\.exists),
            draftByteCount: drafts.reduce(0) { $0 + StoreRecoveryFileSnapshot(url: $1).byteCount },
            appDataByteCount: preferences.exists ? wallpapers.reduce(preferences.byteCount) {
                $0 + StoreRecoveryFileSnapshot(url: directory.appendingPathComponent($1)).byteCount
            } : nil
        )
    }

    @discardableResult
    static func performPendingRestoreIfNeeded(storeURL: URL, defaults: UserDefaults = .standard) throws -> StoreRecoveryNotice? {
        guard let backupName = defaults.string(forKey: pendingRestoreBackupNameKey) else {
            return nil
        }

        defer { defaults.removeObject(forKey: pendingRestoreBackupNameKey) }
        guard backupName == URL(fileURLWithPath: backupName).lastPathComponent,
              backupName != ".", backupName != ".." else {
            throw StoreRecoveryError.backupNotFound(backupName)
        }
        let fileManager = FileManager.default
        let backupsRootURL = StoreBackupManager.backupsRootURL(for: storeURL)
        let backupURL = backupsRootURL.appendingPathComponent(backupName, isDirectory: true)
        guard fileManager.fileExists(atPath: backupURL.path) else {
            throw StoreRecoveryError.backupNotFound(backupName)
        }

        try StoreBackupCleanup.validateDirectory(backupURL, storeURL: storeURL)
        let isFull = fileManager.fileExists(atPath: backupURL.appendingPathComponent(AppBackupFiles.preferencesName).path)
        let preferences = isFull ? try AppBackupFiles.preferences(in: backupURL) : nil
        let validatedStore = try StoreBackupValidation.preparedCopy(
            of: backupURL.appendingPathComponent(storeURL.lastPathComponent)
        )
        let staging = validatedStore.deletingLastPathComponent()
        defer { try? fileManager.removeItem(at: staging) }

        // Drafts belong to the exact database they were captured with. Full
        // backups also replace the wallpaper folder, even when it was empty.
        let root = storeURL.deletingLastPathComponent()
        var folders = [ChatDraftStore.directory(in: backupURL)]
        if isFull { folders.append(AppBackupFiles.appearance(in: backupURL)) }
        for source in folders where fileManager.fileExists(atPath: source.path) {
            let staged = staging.appendingPathComponent(source.lastPathComponent)
            try fileManager.copyItem(at: source, to: staged)
            try StoreFileProtectionManager.protectContentsRecursively(at: staged)
        }
        let currentBackupURL = try StoreBackupManager.backupStoreFiles(
            at: storeURL, preferences: isFull ? try BackupPreferences.capture(defaults: defaults) : nil
        )
        do {
            try fileManager.moveItem(at: validatedStore, to: storeURL)
            try StoreFileProtectionManager.protectItem(storeURL)
            for folder in folders {
                let staged = staging.appendingPathComponent(folder.lastPathComponent)
                if fileManager.fileExists(atPath: staged.path) {
                    try fileManager.moveItem(at: staged, to: root.appendingPathComponent(folder.lastPathComponent))
                }
            }
        } catch {
            // No SwiftData container is open. Put the original files back as
            // a set. Preferences are applied only after every move succeeds.
            for file in StoreBackupManager.storeFileURLs(for: storeURL) {
                if fileManager.fileExists(atPath: file.path) { try fileManager.removeItem(at: file) }
                let original = currentBackupURL.appendingPathComponent(file.lastPathComponent)
                if fileManager.fileExists(atPath: original.path) {
                    try PortableStoreBackup.copyStoreFile(from: original, to: file)
                }
            }
            for folder in folders {
                let active = root.appendingPathComponent(folder.lastPathComponent)
                let archived = currentBackupURL.appendingPathComponent(folder.lastPathComponent)
                if fileManager.fileExists(atPath: active.path) { try fileManager.removeItem(at: active) }
                if fileManager.fileExists(atPath: archived.path) { try fileManager.moveItem(at: archived, to: active) }
            }
            throw error
        }

        APIServer.disableUnboundKeychainMigration(defaults: defaults)
        preferences?.apply(to: defaults)

        return StoreRecoveryNotice(
            backupDirectory: backupURL,
            originalErrorDescription: "Previous active store was backed up at \(currentBackupURL.path)",
            didRestoreBackup: true
        )
    }

    private static func backupDirectories(in backupsRootURL: URL, fileManager: FileManager) -> [URL] {
        guard
            let urls = try? fileManager.contentsOfDirectory(
                at: backupsRootURL,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        else {
            return []
        }

        return urls.filter { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }
    }
}

struct StoreRecoverySnapshot: Sendable {
    let activeFiles: [StoreRecoveryFileSnapshot]
    let backupDirectories: [StoreBackupSnapshot]
    let pendingRestoreBackupName: String?

    var latestBackup: StoreBackupSnapshot? {
        backupDirectories.first
    }
}

struct StoreBackupSnapshot: Identifiable, Sendable {
    let url: URL
    let files: [StoreRecoveryFileSnapshot]
    var draftByteCount: Int64 = 0
    var appDataByteCount: Int64?
    var includesAppData: Bool { appDataByteCount != nil }

    var id: String {
        url.path
    }

    var name: String {
        url.lastPathComponent
    }

    var totalByteCount: Int64 {
        files.reduce(draftByteCount + (appDataByteCount ?? 0)) { $0 + $1.byteCount }
    }

    var modifiedAt: Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            ?? .distantPast
    }
}

struct StoreRecoveryFileSnapshot: Identifiable, Sendable {
    let url: URL

    var id: String {
        url.path
    }

    var name: String {
        url.lastPathComponent
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    var byteCount: Int64 {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let size = attributes[.size] as? NSNumber
        else {
            return 0
        }
        return size.int64Value
    }

    var modifiedAt: Date {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let date = attributes[.modificationDate] as? Date
        else {
            return .distantPast
        }
        return date
    }
}

enum StoreRecoveryError: LocalizedError {
    case backupNotFound(String)

    var errorDescription: String? {
        switch self {
        case let .backupNotFound(name):
            return "The selected backup folder could not be found: \(name)"
        }
    }
}

enum StoreFileProtectionManager {
    private static let protectionType = FileProtectionType.complete

    static func protectStoreDirectory(for storeURL: URL) throws {
        try protectDirectory(storeURL.deletingLastPathComponent(), excludeFromDeviceBackup: false)
    }

    static func protectStoreFiles(for storeURL: URL) throws {
        try protectStoreDirectory(for: storeURL)

        let fileManager = FileManager.default
        for fileURL in StoreBackupManager.storeFileURLs(for: storeURL)
        where fileManager.fileExists(atPath: fileURL.path) {
            try protectItem(fileURL)
        }
    }

    static func protectExistingStoreBackups(near storeURL: URL) throws {
        let backupsRoot = StoreBackupManager.backupsRootURL(for: storeURL)
        guard FileManager.default.fileExists(atPath: backupsRoot.path) else {
            return
        }

        try protectDirectory(backupsRoot, excludeFromDeviceBackup: true)
        try protectContentsRecursively(at: backupsRoot)
    }

    static func protectDirectory(_ directoryURL: URL, excludeFromDeviceBackup: Bool) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: protectionType]
        )
        try protectItem(directoryURL)

        if excludeFromDeviceBackup {
            var mutableURL = directoryURL
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try mutableURL.setResourceValues(resourceValues)
        }
    }

    static func protectContentsRecursively(at rootURL: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: rootURL.path) else {
            return
        }

        try protectItem(rootURL)

        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return
        }

        for case let itemURL as URL in enumerator {
            try protectItem(itemURL)
        }
    }

    static func protectItem(_ itemURL: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: protectionType],
            ofItemAtPath: itemURL.path
        )
    }

    static func isProtected(_ itemURL: URL) -> Bool {
        if let resourceValues = try? itemURL.resourceValues(forKeys: [.fileProtectionKey]),
           let protection = resourceValues.fileProtection {
            return protection == .complete
        }

        if let attributes = try? FileManager.default.attributesOfItem(atPath: itemURL.path),
           let value = attributes[.protectionKey] {
            if let protection = value as? FileProtectionType {
                return protection == protectionType
            }

            if let rawValue = value as? String {
                return rawValue == protectionType.rawValue
            }
        }

        return false
    }

    static func volumeSupportsFileProtection(at itemURL: URL) -> Bool {
        let resourceURL: URL
        if FileManager.default.fileExists(atPath: itemURL.path) {
            resourceURL = itemURL
        } else {
            resourceURL = itemURL.deletingLastPathComponent()
        }

        guard let resourceValues = try? resourceURL.resourceValues(
            forKeys: [.volumeSupportsFileProtectionKey]
        ) else {
            return true
        }

        return (resourceValues.allValues[.volumeSupportsFileProtectionKey] as? Bool) ?? true
    }
}

private struct StoreStartupFailureView: View {
    let failure: StoreStartupFailure
    @State private var isShowingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(.red)

            Text(failure.title)
                .font(.title2.weight(.semibold))

            Text(failure.message)
                .font(.body)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Button {
                isShowingRecovery = true
            } label: {
                Label("Open Recovery", systemImage: "externaldrive.badge.clock")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .sheet(isPresented: $isShowingRecovery) {
            NavigationStack {
                LocalDataRecoveryView()
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func retryingWhenProtectedDataBecomesAvailable(_ retry: @escaping () -> Void) -> some View {
        #if os(iOS)
        self.onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )
        ) { _ in
            retry()
        }
        #else
        self
        #endif
    }
}
