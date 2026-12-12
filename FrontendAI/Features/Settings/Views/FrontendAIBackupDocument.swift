import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let frontendAIBackup = UTType(exportedAs: "app.echo-ui.frontendai.backup", conformingTo: .data)
}

/// A protected, completed snapshot. The document picker receives its URL directly.
struct FrontendAIBackupDocument: Sendable {
    let url: URL

    func removeTemporaryFile() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
