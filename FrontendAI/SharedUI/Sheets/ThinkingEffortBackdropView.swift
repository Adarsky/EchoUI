import UIKit

/// Public UIKit snapshotting is needed because the profile's List is UIKit-backed.
/// No private backdrop filters or live full-screen effects are used.
final class ThinkingEffortBackdropView: UIView {
    var onCapture: () -> Void = { }
    var onReady: () -> Void = { }

    private let imageView = UIImageView()
    private var capturedSize = CGSize.zero
    private var captureTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        imageView.contentMode = .scaleToFill
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        guard window != nil, bounds.width > 0, bounds.height > 0,
              capturedSize != bounds.size else { return }
        capturedSize = bounds.size
        captureTask?.cancel()
        captureTask = Task { @MainActor [weak self] in
            // Let SwiftUI finish layout and hide the controls before taking the crop.
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            self.onCapture()
            await Task.yield()
            guard !Task.isCancelled, let window = self.window else { return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = self.traitCollection.displayScale
            format.opaque = true
            let region = self.convert(self.bounds, to: window)
            self.imageView.isHidden = true
            let snapshot = UIGraphicsImageRenderer(size: self.bounds.size, format: format).image { context in
                context.cgContext.translateBy(x: -region.minX, y: -region.minY)
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            self.imageView.isHidden = false
            guard let input = snapshot.cgImage else {
                self.onReady()
                return
            }
            let scale = format.scale
            let renderTask = Task.detached(priority: .userInitiated) {
                ThinkingEffortBlurRenderer.render(input, scale: scale)
            }
            let output = await renderTask.value
            guard !Task.isCancelled else { return }
            self.imageView.image = output.map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
            self.onReady()
        }
    }

    func cancelCapture() {
        captureTask?.cancel()
        captureTask = nil
    }
}
