import SwiftUI

/// The glyph and glass circle use the same metrics for every response action.
struct ChatMessageActionButton: View {
    static let minimumHitDiameter: CGFloat = 44

    let title: String
    let symbol: String
    let diameter: CGFloat
    var rotation: Double = 0
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var glyphSize = 14.0

    var body: some View {
        let hitDiameter = max(Self.minimumHitDiameter, diameter)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .semibold))
                .rotationEffect(.degrees(rotation))
                .frame(width: diameter, height: diameter)
                .glassEffect(.regular.interactive(), in: .circle)
                .frame(width: hitDiameter, height: hitDiameter)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(title)
    }
}
