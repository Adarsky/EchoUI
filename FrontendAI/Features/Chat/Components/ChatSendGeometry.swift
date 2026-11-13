import UIKit

/// Window coordinates remain consistent across navigation and hosting boundaries.
struct ChatSendGeometry: Equatable {
    let frame: CGRect
    let windowID: ObjectIdentifier

    var isValid: Bool {
        [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite)
            && frame.width > 0 && frame.height > 0
    }
}
