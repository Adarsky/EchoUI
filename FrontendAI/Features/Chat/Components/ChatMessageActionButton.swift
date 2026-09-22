import SwiftUI

/// The glyph and glass circle use the same metrics for every response action.
struct ChatMessageActionButton: View {
    let title: String
    let symbol: String
    var rotation: Double = 0
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var diameter = 32.0
    @ScaledMetric(relativeTo: .body) private var glyphSize = 14.0

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .semibold))
                .rotationEffect(.degrees(rotation))
                .frame(width: diameter, height: diameter)
                .glassEffect(.regular.interactive(), in: .circle)
                .frame(width: max(44, diameter), height: max(44, diameter))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(title)
    }
}
