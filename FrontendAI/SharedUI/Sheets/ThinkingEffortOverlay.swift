import SwiftUI

/// A floating control with blur confined to the area around its source row.
struct ThinkingEffortOverlay: View {
    @Binding var selection: APIThinkingEffort
    let efforts: [APIThinkingEffort]
    let sourceY: CGFloat
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .body) private var backdropHeight = 280.0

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

                ZStack {
                    if reduceTransparency {
                        Color(.systemBackground)
                    } else {
                        // Give the label contrast from the first frame, even on a cold CIContext.
                        LinearGradient(
                            colors: [.clear, Color(.systemGroupedBackground), Color(.systemGroupedBackground), .clear],
                            startPoint: .top, endPoint: .bottom
                        )
                        // Exclude the scroll indicator from the last committed frame.
                        ThinkingEffortBackdrop()
                            .padding(.horizontal, 10)
                            .mask {
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .black, location: 0.12),
                                        .init(color: .black, location: 0.88),
                                        .init(color: .clear, location: 1)
                                    ],
                                    startPoint: .top, endPoint: .bottom
                                )
                            }
                    }
                }
                .frame(width: geometry.size.width, height: height)
                .position(x: geometry.size.width / 2, y: centerY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                ThinkingEffortSlider(selection: $selection, efforts: efforts)
                    .padding(.horizontal, 32)
                    .frame(width: min(480, geometry.size.width))
                    .position(x: geometry.size.width / 2, y: centerY)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDismiss)
    }
}
