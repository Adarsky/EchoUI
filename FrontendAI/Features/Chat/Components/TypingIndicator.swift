import SwiftUI

struct TypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if !reduceMotion && scenePhase == .active {
                // SwiftUI owns the loop's lifetime; no retained launch state can prevent a restart.
                PhaseAnimator([0.5, 1.0]) { phase in
                    Circle()
                        .fill(.gray.opacity(0.6))
                        .scaleEffect(phase)
                        .opacity(phase)
                } animation: { _ in
                    .easeInOut(duration: 0.6)
                }
            } else {
                Circle()
                    .fill(.gray.opacity(0.6))
            }
        }
        .frame(width: 12, height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Generating response")
    }
}

#Preview("Pulsing") {
    TypingIndicator()
        .padding()
}
