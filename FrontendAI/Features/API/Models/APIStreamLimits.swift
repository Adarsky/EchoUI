import Foundation

/// Limits apply before collecting a line/event or forwarding text to the UI.
struct APIStreamLimits: Sendable {
    var lineBytes = 256 * 1_024
    var eventBytes = 512 * 1_024
    var eventLines = 1_024
    var responseBytes = 8 * 1_024 * 1_024
    var replyBytes = 2 * 1_024 * 1_024

    static let standard = APIStreamLimits()
}
