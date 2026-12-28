import SwiftUI

extension View {
    func thinkingEffortFeedback(_ feedback: ThinkingEffortFeedback) -> some View {
        modifier(ThinkingEffortFeedbackModifier(feedback: feedback))
    }
}

private struct ThinkingEffortFeedbackModifier: ViewModifier {
    let feedback: ThinkingEffortFeedback
    @State private var rebound = 0.0
    @State private var reboundTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: feedback) { _, event in event.impact }
            .sensoryFeedback(trigger: rebound) { _, strength in
                strength > 0 ? .impact(flexibility: .soft, intensity: strength) : nil
            }
            .onChange(of: feedback, playRebound)
            .onDisappear { reboundTask?.cancel() }
    }

    private func playRebound() {
        reboundTask?.cancel()
        rebound = 0
        let strength = feedback.springStrength
        guard strength > 0 else { return }
        reboundTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(64))
                rebound = strength * 0.52
                try await Task.sleep(for: .milliseconds(48))
                rebound = strength * 0.24
            } catch {
                // A new stop or dismissing the control cuts off the previous spring.
                return
            }
        }
    }
}
