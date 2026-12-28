import Foundation

struct ChatPayloadMessage: Sendable {
    let role: String
    let content: String
    var references: [ChatMediaReference] = []
    var uploads: [ChatUpload] = []

    var requestContent: Any {
        guard role == "user", !uploads.isEmpty else { return content }
        var parts: [[String: Any]] = []
        if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(["type": "text", "text": content])
        }
        for upload in uploads {
            switch upload.file.kind {
            case .image:
                let url = "data:image/jpeg;base64," + upload.data.base64EncodedString()
                parts.append(["type": "image_url", "image_url": ["url": url]])
            case .pdf:
                let value = "data:application/pdf;base64," + upload.data.base64EncodedString()
                parts.append(["type": "file", "file": ["filename": upload.file.name, "file_data": value]])
            case .text:
                let text = String(decoding: upload.data, as: UTF8.self)
                parts.append(["type": "text", "text": "Attached file: \(upload.file.name)\n\n\(text)"])
            }
        }
        return parts
    }
}
