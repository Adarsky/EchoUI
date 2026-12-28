//
//  LoadScreen.swift
//  FrontendAI
//
//  Created by macbook on 04.09.2026.
//

import SwiftUI
import UIKit

struct LoadScreen: View {
    static let markSize: CGFloat = 112
    var isWaitingForUnlock = false

    var body: some View {
        Image(.launchMark)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.primary)
            .frame(width: Self.markSize, height: Self.markSize)
            .accessibilityLabel("Echo UI")
            .accessibilityValue(isWaitingForUnlock ? Text("Waiting for unlock") : Text("Opening chats…"))
            .accessibilityIdentifier("launch.logo")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground))
            .ignoresSafeArea()
            .safeAreaInset(edge: .bottom) {
                if isWaitingForUnlock {
                    Label("Unlock to open chats", systemImage: "lock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                }
            }
    }
}

struct LaunchReveal: ViewModifier {
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finished = false

    func body(content: Content) -> some View {
        let shouldAnimate = enabled && !reduceMotion
        let isShowing = shouldAnimate && !finished
        content
            .accessibilityHidden(isShowing)
            .overlay {
                if isShowing {
                    LaunchAnimation { finished = true }
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: shouldAnimate, initial: true) { _, animate in
                if !animate { finished = true }
            }
    }
}

private struct LaunchAnimation: UIViewRepresentable {
    let completion: () -> Void

    func makeUIView(context: Context) -> LaunchView {
        let view = LaunchView()
        view.completion = completion
        return view
    }

    func updateUIView(_ uiView: LaunchView, context: Context) {}
}

private final class LaunchView: UIView {
    var completion: (() -> Void)?
    private let backdrop = CALayer()
    private let mark = CAShapeLayer()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let window, !bounds.isEmpty else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        backdrop.frame = bounds
        // Keep the paths in centered coordinates so a layout pass never restarts the zoom.
        mark.bounds = bounds.offsetBy(dx: -bounds.midX, dy: -bounds.midY)
        mark.position = CGPoint(x: bounds.midX, y: bounds.midY)
        guard mark.superlayer == nil else { return }

        clipsToBounds = true
        backdrop.backgroundColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        mark.fillColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        mark.contentsScale = window.traitCollection.displayScale
        layer.addSublayer(backdrop)
        layer.addSublayer(mark)

        // Submit the entire transition once, independently of SwiftUI's first chat list updates.
        let duration: TimeInterval = 0.6
        let zoom = CAKeyframeAnimation(keyPath: "path")
        let intervals = Int(duration * 120)
        zoom.values = (0...intervals).map { Self.path(at: CGFloat($0) / CGFloat(intervals)) }
        zoom.duration = duration
        if let screen = window.windowScene?.screen, screen.maximumFramesPerSecond > 60 {
            let maximum = Float(screen.maximumFramesPerSecond)
            zoom.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
        }

        func fade(_ layer: CALayer, startingAt fraction: Double) {
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.values = [1, 1, 0]
            animation.keyTimes = [0, NSNumber(value: fraction), 1]
            animation.timingFunctions = [.init(name: .linear), .init(name: .easeInEaseOut)]
            animation.duration = duration
            layer.opacity = 0
            layer.add(animation, forKey: "fade")
        }

        CATransaction.setCompletionBlock { [weak self] in self?.completion?() }
        mark.add(zoom, forKey: "zoom")
        fade(backdrop, startingAt: 0.72)
        fade(mark, startingAt: 0.89)
    }

    // Core Animation interpolates between matching Bezier points
    // inside one screen-sized layer, without upscaling an image or its backing store.
    private static func path(at progress: CGFloat) -> CGPath {
        let scale: CGFloat
        if progress <= 0.5 {
            // Hold the first pose until the system launch snapshot fades away.
            let remaining = min(1, (0.5 - progress) / 0.34)
            scale = 0.69 + 0.31 * remaining * remaining
        } else {
            // Ease into a continuous exponential zoom instead of stepping through scale stops.
            let t = (progress - 0.5) * 2
            scale = 0.69 * pow(128, t * t * (2 - t))
        }

        let factor = LoadScreen.markSize * scale / 1024
        // Ease the focal point into the gap as the two strokes move past the screen edges.
        let expansion = max(0, scale - 1)
        let travel = LoadScreen.markSize * expansion * expansion / scale
        let transform = CGAffineTransform(translationX: -0.04 * travel, y: 0.16 * travel)
            .scaledBy(x: factor, y: factor)
            .translatedBy(x: -512, y: -512)
        return outline.applying(transform).cgPath
    }

    // Same 1024-unit path as launch-mark.svg. Scaling the image itself magnifies its pixels.
    private static let outline = Path { path in
        path.move(to: CGPoint(x: 285, y: 286))
        path.addCurve(to: CGPoint(x: 384, y: 120), control1: CGPoint(x: 273, y: 170), control2: CGPoint(x: 320, y: 120))
        path.addCurve(to: CGPoint(x: 530, y: 522), control1: CGPoint(x: 489, y: 120), control2: CGPoint(x: 499, y: 238))
        path.addLine(to: CGPoint(x: 670, y: 132))
        path.addLine(to: CGPoint(x: 772, y: 132))
        path.addLine(to: CGPoint(x: 538, y: 574))
        path.addCurve(to: CGPoint(x: 461, y: 901), control1: CGPoint(x: 556, y: 755), control2: CGPoint(x: 552, y: 901))
        path.addCurve(to: CGPoint(x: 406, y: 836), control1: CGPoint(x: 426, y: 901), control2: CGPoint(x: 406, y: 877))
        path.addCurve(to: CGPoint(x: 509, y: 573), control1: CGPoint(x: 406, y: 767), control2: CGPoint(x: 465, y: 661))
        path.addCurve(to: CGPoint(x: 373, y: 204), control1: CGPoint(x: 469, y: 271), control2: CGPoint(x: 445, y: 204))
        path.addCurve(to: CGPoint(x: 306, y: 286), control1: CGPoint(x: 332, y: 204), control2: CGPoint(x: 313, y: 234))
        path.closeSubpath()
    }
}

#Preview {
    LoadScreen()
}
