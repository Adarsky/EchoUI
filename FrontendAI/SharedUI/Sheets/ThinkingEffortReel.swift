import SwiftUI

/// Interpolate the reel position so a jump across several stops also rolls through the choices in between.
@Animatable
struct ThinkingEffortReel: View {
    let efforts: [APIThinkingEffort]
    var position: CGFloat

    var body: some View {
        ZStack {
            ForEach(efforts.enumerated(), id: \.element) { index, effort in
                let distance = CGFloat(index) - position
                let tilt = -min(1, max(-1, distance)) * 65
                Text(effort.displayName)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.vertical, 4)
                    .visualEffect { label, geometry in
                        label
                            .rotation3DEffect(.degrees(tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
                            .offset(y: distance * geometry.size.height)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
