import SwiftUI
import UIKit

/// A stack has a fixed footprint in the timeline, even while the top card moves.
struct MessagePhotoStack: View {
    let photos: [ChatMediaReference]
    let alignsTrailing: Bool

    @State private var index = 0
    @State private var translation: CGFloat = 0
    @State private var showingViewer = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    private var count: Int { photos.count }
    private var layers: CGFloat { CGFloat(min(2, count - 1)) }
    private var direction: CGFloat { layoutDirection == .leftToRight ? 1 : -1 }

    var body: some View {
        if photos.indices.contains(index) {
            let current = photos[index]
            Button { showingViewer = true } label: {
                ZStack {
                    ForEach(photos.indices, id: \.self) { position in
                        card(at: position)
                    }
                }
                .aspectRatio(1.18, contentMode: .fit)
                .frame(maxWidth: count == 1 ? 244 : 218)
                .padding(alignsTrailing ? .leading : .trailing, layers * 18)
                .padding(.top, layers * 18)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .gesture(PhotoStackPan(enabled: count > 1, move: drag, finish: endDrag))
            .accessibilityLabel("View Photo")
            .accessibilityIdentifier("message.file.\(current.id)")
            .accessibilityValue(count > 1 ? "\(index + 1) of \(count)" : "")
            .accessibilityActions {
                if count > 1 {
                    Button("Next photo") { turn(by: 1) }
                    Button("Previous photo") { turn(by: -1) }
                }
            }
            .fullScreenCover(isPresented: $showingViewer) {
                ChatMediaViewer(items: photos, initial: current) { id in
                    if let page = photos.firstIndex(where: { $0.id == id }) { index = page }
                }
            }
        }
    }

    private func card(at position: Int) -> some View {
        let step = direction * translation > 0 ? -1 : 1
        let depth = ((position - index) * step + count) % count
        let progress = min(abs(translation) / 100, 1)
        let lift = max(0, CGFloat(min(depth, 2)) - progress)
        let side = alignsTrailing ? -direction : direction
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        return ChatThumbnail(reference: photos[position], longestSide: 768)
            .background(Color(.secondarySystemBackground))
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(.white.opacity(0.25), lineWidth: 0.8)
            }
            .overlay(alignment: .topTrailing) {
                if depth == 0, count > 1 {
                    Text("\(index + 1) / \(count)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(9)
                }
            }
            .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
            .scaleEffect(1 - 0.025 * lift)
            .rotationEffect(.degrees(depth == 0 ? translation * 0.06 : side * lift * 4.5))
            .offset(x: depth == 0 ? translation : side * lift * 12, y: -lift * 12)
            .opacity(depth > 2 ? 0 : 1)
            .zIndex(-Double(depth))
    }

    private func drag(_ distance: CGFloat) {
        guard !reduceMotion else { return }
        translation = min(134, max(-134, distance))
    }

    private func endDrag(_ distance: CGFloat, velocity: CGFloat) {
        let projected = distance + velocity * 0.10
        let step = projected * direction < 0 ? 1 : -1
        turn(by: abs(projected) >= 44 ? step : 0)
    }

    private func turn(by step: Int) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
            index = (index + step + count) % count
            translation = 0
        }
    }
}

/// Reject vertical movement before recognition so dragging on a photo scrolls the chat.
private struct PhotoStackPan: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let move: (CGFloat) -> Void
    let finish: (CGFloat, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.isEnabled = enabled
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let distance = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: move(distance)
        case .ended: finish(distance, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: finish(0, 0)
        default: break
        }
    }
}
