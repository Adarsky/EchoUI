import SwiftUI

struct TypingIndicator: View {
    var startedAt: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ThinkingStatusTimeline(startedAt: startedAt) { phrase in
            HStack(spacing: 8) {
                dot
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Generating response")
                    .accessibilityValue(phrase ?? "")
                    .accessibilityIdentifier("chat.typing")

                if let phrase {
                    Text(phrase)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var dot: some View {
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
    }
}

#Preview("Pulsing") {
    TypingIndicator()
        .padding()
}
