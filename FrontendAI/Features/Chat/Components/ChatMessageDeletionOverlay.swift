import SwiftUI

/// Holds departing messages at their recorded positions as the history closes the gaps.
struct ChatMessageDeletionOverlay: View {
    let deletion: ChatMessageDeletion
    let progress: CGFloat
    let viewportShift: CGFloat
    let availableWidth: CGFloat
    let botName: String
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace)).origin
            ForEach(deletion.departures) { departure in
                MessageRow(
                    msg: departure.message,
                    availableWidth: availableWidth,
                    botName: botName,
                    regenerate: { _ in },
                    switchVariant: { _, _ in },
                    onDelete: { _ in },
                    isSelected: deletion.wasSelecting ? true : nil,
                    deletionProgress: progress
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: departure.frame.width)
                .blur(radius: reduceMotion ? 0 : 8 * progress)
                .opacity(1 - progress)
                .offset(x: departure.frame.minX - origin.x, y: departure.frame.minY - origin.y + viewportShift)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
