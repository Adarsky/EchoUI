import SwiftUI

struct ChatSendHistoryEffect: ViewModifier {
    let startY: CGFloat?
    nonisolated static let viewportSpace = "chat.send-scroll"
    nonisolated static let contentSpace = "chat.message-content"

    func body(content: Content) -> some View {
        content.visualEffect { content, geometry in
            guard let startY else { return content.offset(y: 0) }
            let viewportY = geometry.frame(in: .named(Self.viewportSpace)).minY
            let contentY = geometry.frame(in: .named(Self.contentSpace)).minY
            // Subtract the row's local position to get the top of the entire history.
            return content.offset(y: startY - (viewportY - contentY))
        }
    }
}
