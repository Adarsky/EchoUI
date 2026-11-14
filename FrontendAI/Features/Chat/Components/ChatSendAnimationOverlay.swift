import SwiftUI

struct ChatSendAnimationOverlay: View {
    let coordinator: ChatSendAnimationCoordinator

    var body: some View {
        GeometryReader { _ in
            if let viewport = coordinator.viewport {
                if let flight = coordinator.flight {
                    ChatSendFlightView(flight: flight, viewport: viewport,
                                      releaseHistory: coordinator.releaseHistory,
                                      releaseComposer: coordinator.releaseComposer, completion: coordinator.finish)
                        .id(flight.id)
                } else if let source = coordinator.source {
                    // The input clears before the lazy row has a destination. Keep its text
                    // visible immediately, then transfer this identical layout into the flight.
                    ChatSendSourceView(source: source)
                        .offset(x: source.geometry.frame.minX - viewport.frame.minX,
                                y: source.geometry.frame.minY - viewport.frame.minY)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
