import SwiftUI

struct ChatSendFlightView: View {
    let flight: ChatSendFlight
    let viewport: ChatSendGeometry
    let releaseHistory: (UUID) -> Void
    let releaseComposer: (UUID) -> Void
    let completion: (UUID) -> Void
    @Environment(\.chatAppearance) private var appearance
    @State private var progress: CGFloat = 0
    @State private var sourceOpacity = 1.0
    @State private var destinationOpacity = 0.0

    var body: some View {
        let source = flight.source.geometry.frame.offsetBy(dx: -viewport.frame.minX, dy: -viewport.frame.minY)
        let target = flight.destination.frame.offsetBy(dx: -viewport.frame.minX, dy: -viewport.frame.minY)
        let x = source.minX + (target.minX - source.minX) * progress
        let y = source.minY + (target.minY - source.minY) * progress
        let width = source.width + (target.width - source.width) * progress
        let height = source.height + (target.height - source.height) * progress
        let fullWidth = appearance.usesFullWidthLayout(isUser: true)
        let targetLeadingInset = fullWidth ? 0 : ChatMessageBubble.contentInset
        let targetRadius = fullWidth ? 0 : CGFloat(appearance.clampedUserMessageBubbleCornerRadius)
        let radius = flight.source.cornerRadius + (targetRadius - flight.source.cornerRadius) * progress
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        ZStack(alignment: .topLeading) {
            if !appearance.userBubbleTransparent && !fullWidth {
                shape.fill(ChatAppearanceColor.makeColor(
                    red: appearance.userBubbleRed, green: appearance.userBubbleGreen,
                    blue: appearance.userBubbleBlue, opacity: appearance.userBubbleOpacity
                ))
                .overlay { ChatMaterialBackground(material: appearance.messageMaterial, shape: shape) }
                .opacity(destinationOpacity)
            }

            // Keep both text layouts at their original size: glyphs never stretch or reflow in flight.
            ChatSendSourceView(source: flight.source)
                .opacity(sourceOpacity)

            ChatMessageBubble(message: flight.message, showsBackground: false)
                .frame(width: target.width, height: target.height, alignment: .topLeading)
                .offset(x: (flight.source.textLeadingInset - targetLeadingInset) * (1 - progress),
                        y: (flight.source.textVerticalInset - ChatMessageBubble.contentInset) * (1 - progress))
                .opacity(destinationOpacity)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(shape)
        .offset(x: x, y: y)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            // Install the source state before starting the visual transition.
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(ChatSendAnimationCoordinator.animation, completionCriteria: .removed) {
                progress = 1
                releaseHistory(flight.id)
            } completion: {
                completion(flight.id)
            }
            withAnimation(.easeOut(duration: 0.1), completionCriteria: .removed) {
                sourceOpacity = 0
            } completion: {
                releaseComposer(flight.id)
            }
            withAnimation(.easeIn(duration: 0.08)) { destinationOpacity = 1 }
        }
    }
}
