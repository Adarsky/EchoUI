import SwiftUI

/// Hand the completed file to Files directly. CoreTransferable's item-provider
/// staging can stall before the save picker appears for large database files.
struct BackupFileExporter: UIViewControllerRepresentable {
    let document: FrontendAIBackupDocument
    let onCompletion: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [document.url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) { }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCompletion: onCompletion)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onCompletion: (Bool) -> Void
        private var didComplete = false

        init(onCompletion: @escaping (Bool) -> Void) {
            self.onCompletion = onCompletion
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            complete(!urls.isEmpty)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            complete(false)
        }

        private func complete(_ exported: Bool) {
            guard !didComplete else { return }
            didComplete = true
            onCompletion(exported)
        }
    }
}
