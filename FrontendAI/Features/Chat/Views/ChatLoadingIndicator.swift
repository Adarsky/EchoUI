import SwiftUI

struct ChatLoadingIndicator: View {
    @State private var isVisible = false

    var body: some View {
        ZStack {
            if isVisible {
                ProgressView()
                    .accessibilityLabel("Loading conversation")
                    .padding()
                    .glassEffect()
            }
        }
        .allowsHitTesting(false)
        .task {
            do {
                try await Task.sleep(for: .milliseconds(300))
                isVisible = true
            } catch {
                // The conversation was ready or the user navigated away.
            }
        }
    }
}
