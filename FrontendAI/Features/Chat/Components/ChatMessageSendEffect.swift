import SwiftUI

/// A small lift and fade, independent of the scroll view's moving coordinates.
struct ChatMessageSendEffect: ViewModifier {
    let message: ChatMessageModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat

    init(message: ChatMessageModel) {
        self.message = message
        _progress = State(initialValue: message.sendAnimationPending ? 0 : 1)
    }

    func body(content: Content) -> some View {
        content
            .offset(y: reduceMotion ? 0 : 18 * (1 - progress))
            .opacity(progress)
            .onAppear {
                guard message.consumeSendAnimation() else { progress = 1; return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.32)) {
                    progress = 1
                }
            }
    }
}
