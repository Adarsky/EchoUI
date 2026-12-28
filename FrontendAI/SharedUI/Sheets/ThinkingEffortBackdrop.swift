import SwiftUI

/// The controls are usable while this decorative layer renders.
struct ThinkingEffortBackdrop: UIViewRepresentable {
    func makeUIView(context: Context) -> ThinkingEffortBackdropView {
        ThinkingEffortBackdropView()
    }

    func updateUIView(_ view: ThinkingEffortBackdropView, context: Context) { }

    static func dismantleUIView(_ view: ThinkingEffortBackdropView, coordinator: ()) {
        view.cancelCapture()
    }
}
