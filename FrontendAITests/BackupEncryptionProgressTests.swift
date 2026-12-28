import SwiftUI
import Testing
import UIKit
@testable import FrontendAI

struct BackupEncryptionProgressTests {
    @Test func onlyCompletedBlocksContributeToPercentage() {
        let progress = BackupEncryptionProgress()
        progress.record(.snapshot)
        #expect(progress.sample.blocks == nil)
        progress.record(.block(kind: .database, number: 1, count: 2, completedBytes: 0, totalBytes: 12))
        #expect(progress.sample.blocks?.fraction == 0)
        progress.record(.block(kind: .draft, number: 2, count: 2, completedBytes: 9, totalBytes: 12))
        #expect(progress.sample.blocks?.number == 2)
        #expect(progress.sample.blocks?.fraction == 0.75)
        progress.record(.syncing(count: 2, totalBytes: 12))
        #expect(progress.sample.blocks?.fraction == 1)
        #expect(progress.sample.finishedAt == nil)
        progress.record(.ready(count: 2, totalBytes: 12))
        #expect(progress.sample.finishedAt != nil)
    }

    @Test @MainActor func terminalShowsLiveProgress() async throws {
        let progress = BackupEncryptionProgress()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: NavigationStack {
            List {
                Section("Portable Backup") {
                    Text("Export Full Backup")
                    Text("Export Active Store")
                    Text("Import Backup File")
                }
            }
            .overlay { BackupEncryptionTerminal(progress: progress, cancel: {}) }
            .navigationTitle("Local Data Recovery")
            .navigationBarTitleDisplayMode(.inline)
        })
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let mib: Int64 = 1024 * 1024
        progress.record(.snapshot)
        window.layoutIfNeeded()
        func capture(_ name: String) {
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).pngData { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            Attachment.record(image, named: "\(name).png")
        }
        try await Task.sleep(for: .milliseconds(350))
        capture("Snapshot")
        progress.record(.block(kind: .database, number: 1, count: 5120, completedBytes: 0, totalBytes: 5120 * mib))
        try await Task.sleep(for: .milliseconds(650))
        progress.record(.block(kind: .database, number: 2049, count: 5120, completedBytes: 2048 * mib, totalBytes: 5120 * mib))
        try await Task.sleep(for: .milliseconds(350))
        capture("Encrypting")
        progress.record(.ready(count: 5120, totalBytes: 5120 * mib))
        try await Task.sleep(for: .milliseconds(350))
        capture("Ready")
    }
}
