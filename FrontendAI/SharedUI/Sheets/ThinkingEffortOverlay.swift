import SwiftUI

/// A floating control with blur confined to the area around its source row.
struct ThinkingEffortOverlay: View {
    @Binding var selection: APIThinkingEffort
    let sourceY: CGFloat
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .body) private var backdropHeight = 280.0
    @State private var hasAppeared = false

    var body: some View {
        GeometryReader { geometry in
            let height = min(backdropHeight, geometry.size.height)
            let centerY = min(max(sourceY, height / 2), geometry.size.height - height / 2)

            ZStack(alignment: .topLeading) {
                Button(action: onDismiss) {
                    Color.clear
                        .contentShape(.rect)
                        .ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss thinking effort")
                .accessibilityIdentifier("character.thinking-effort-dismiss")

                Group {
                    if reduceTransparency {
                        Color(.systemBackground)
                            .onAppear(perform: revealControls)
                    } else {
                        ThinkingEffortBackdrop(
                            onCapture: { hasAppeared = false },
                            onReady: revealControls
                        )
                    }
                }
                    .frame(width: geometry.size.width, height: height)
                    .position(x: geometry.size.width / 2, y: centerY)
                    .opacity(hasAppeared ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                ThinkingEffortSlider(selection: $selection)
                    .padding(.horizontal, 32)
                    .frame(width: min(480, geometry.size.width))
                    .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.94)
                    .opacity(hasAppeared ? 1 : 0)
                    .position(x: geometry.size.width / 2, y: centerY)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDismiss)
    }

    private func revealControls() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.25)) {
            hasAppeared = true
        }
    }
}
