import CoreTransferable
import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let frontendAIBackup = UTType(exportedAs: "app.echo-ui.frontendai.backup", conformingTo: .data)
}

/// The exporter copies a protected file instead of materializing a base64 archive.
struct FrontendAIBackupDocument: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .frontendAIBackup) { document in
            SentTransferredFile(document.url, allowAccessingOriginalFile: false)
        }
    }

    func removeTemporaryFile() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
