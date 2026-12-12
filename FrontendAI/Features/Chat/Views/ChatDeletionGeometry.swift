import Foundation

/// Measurements are sampled on confirmation. Scrolling doesn't invalidate the chat.
final class ChatDeletionGeometry {
    var rowFrames: [ChatMessageScrollTarget: CGRect] = [:]
    var viewportHeight: CGFloat = 0
}
