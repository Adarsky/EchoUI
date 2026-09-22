import SwiftUI

/// Captures only the control's backdrop once; dragging never re-renders the blur.
struct ThinkingEffortBackdrop: UIViewRepresentable {
    let onCapture: () -> Void
    let onReady: () -> Void

    func makeUIView(context: Context) -> ThinkingEffortBackdropView {
        let view = ThinkingEffortBackdropView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.onCapture = onCapture
        view.onReady = onReady
        return view
    }

    func updateUIView(_ view: ThinkingEffortBackdropView, context: Context) {
        view.onCapture = onCapture
        view.onReady = onReady
    }

    static func dismantleUIView(_ view: ThinkingEffortBackdropView, coordinator: ()) {
        view.cancelCapture()
    }
}
