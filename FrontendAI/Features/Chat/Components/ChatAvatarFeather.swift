import SwiftUI

struct ChatAvatarFeather: ViewModifier {
    let shape: ChatAvatarGlassShape

    func body(content: Content) -> some View {
        let stops = (0...32).map { index in
            let turn = Double(index) / 32
            let expansion = shape.radialOffset(at: turn * 2 * .pi)
            let opacity = min(1, max(0, expansion / 2.4))
            return Gradient.Stop(color: .white.opacity(opacity), location: turn)
        }
        let edge = AngularGradient(stops: stops, center: .center)
            .mask {
                RadialGradient(colors: [.clear, .white], center: .center,
                               startRadius: 10, endRadius: 16)
            }

        // Crossfade the feathered pixels into the sharp photo only along the expanding rim.
        ZStack {
            content
                .overlay { edge.blendMode(.destinationOut) }
                .compositingGroup()
            content
                .blur(radius: 2)
                .mask { edge }
                .blendMode(.plusLighter)
        }
        .compositingGroup()
    }
}
