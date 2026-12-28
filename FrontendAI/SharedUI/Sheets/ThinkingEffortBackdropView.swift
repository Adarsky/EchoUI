import UIKit

/// Snapshot only the strip behind the picker. The SwiftUI List is UIKit-backed.
final class ThinkingEffortBackdropView: UIView {
    private var capturedSize: CGSize?
    private var captureTask: Task<Void, Never>?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        if let capturedSize {
            // A second snapshot would include the slider. Keep the gradient
            // backdrop alone if the window changes size during presentation.
            if capturedSize != bounds.size { cancelCapture() }
            return
        }
        capturedSize = bounds.size

        // Read the previous committed frame during the very first layout.
        // Waiting for screen updates here would capture the overlay itself.
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(1.5, traitCollection.displayScale)
        format.opaque = true
        let region = convert(bounds, to: window)
        var captured = false
        let snapshot = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            context.cgContext.translateBy(x: -region.minX, y: -region.minY)
            captured = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard captured, let input = snapshot.cgImage else { return }
        let scale = format.scale
        let render = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil as CGImage? }
            return ThinkingEffortBlurRenderer.render(input, scale: scale)
        }
        captureTask = Task { @MainActor [weak self] in
            let output = await withTaskCancellationHandler {
                await render.value
            } onCancel: {
                render.cancel()
            }
            guard !Task.isCancelled, let self, let output else { return }
            self.layer.contents = output
        }
    }

    func cancelCapture() {
        captureTask?.cancel()
        captureTask = nil
        layer.contents = nil
    }
}
