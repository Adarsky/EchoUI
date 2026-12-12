import SwiftUI

/// The row always keeps its final layout; only a separate, clipped overlay moves.
struct ChatMessageSendEffect: ViewModifier {
    let message: ChatMessageModel
    @Environment(\.chatSendAnimation) private var coordinator

    func body(content: Content) -> some View {
        content
            .background {
                if coordinator?.needsGeometry(for: message) == true {
                    // A scroll can move this row inside its window without laying out its UIKit subviews.
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { geometry in
                            geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace))
                        } action: { frame in
                            guard let coordinator, let viewport = coordinator.viewport else { return }
                            let windowFrame = frame.offsetBy(dx: viewport.frame.minX, dy: viewport.frame.minY)
                            coordinator.measure(message, at: ChatSendGeometry(frame: windowFrame, windowID: viewport.windowID))
                        }
                }
            }
            .opacity(coordinator?.hides(message) == true ? 0 : 1)
            .animation(nil, value: coordinator?.hides(message) == true)
            .onAppear {
                if coordinator == nil { _ = message.consumeSendAnimation() }
            }
    }
}
