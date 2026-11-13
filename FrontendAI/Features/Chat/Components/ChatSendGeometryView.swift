import UIKit

final class ChatSendGeometryView: UIView {
    var onChange: ((ChatSendGeometry) -> Void)?
    private var lastGeometry: ChatSendGeometry?

    override func layoutSubviews() {
        super.layoutSubviews()
        reportGeometry()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        reportGeometry()
    }

    func reportGeometry() {
        guard let window else { return }
        let geometry = ChatSendGeometry(frame: convert(bounds, to: window), windowID: ObjectIdentifier(window))
        guard geometry.isValid, geometry != lastGeometry else { return }
        lastGeometry = geometry
        // Geometry callbacks must not mutate SwiftUI state during its layout pass.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lastGeometry == geometry, self.window === window else { return }
            self.onChange?(geometry)
        }
    }
}
