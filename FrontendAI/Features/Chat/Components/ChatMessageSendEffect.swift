import SwiftUI

/// The row always keeps its final layout; only a separate, clipped overlay moves.
struct ChatMessageSendEffect: ViewModifier {
    let message: ChatMessageModel
    @Environment(\.chatSendAnimation) private var coordinator

    func body(content: Content) -> some View {
        content
            .background {
                if coordinator?.needsGeometry(for: message) == true {
                    ChatSendGeometryReader { geometry in coordinator?.measure(message, at: geometry) }
                }
            }
            .opacity(coordinator?.hides(message) == true ? 0 : 1)
            .animation(nil, value: coordinator?.hides(message) == true)
            .onAppear {
                if coordinator == nil { _ = message.consumeSendAnimation() }
            }
    }
}
