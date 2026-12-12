import SwiftUI

/// Interpolate from the row's previous viewport position to its live destination.
struct ChatMessageDeletionEffect: ViewModifier {
    let startFrame: CGRect?
    let progress: CGFloat

    func body(content: Content) -> some View {
        content.visualEffect { effect, geometry in
            guard let startFrame else { return effect.offset(y: 0) }
            let current = geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace))
            return effect.offset(y: (startFrame.minY - current.minY) * (1 - progress))
        }
    }
}
