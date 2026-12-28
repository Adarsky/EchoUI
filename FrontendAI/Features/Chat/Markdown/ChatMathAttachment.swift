import UIKit

final class ChatMathAttachment: NSTextAttachment {
    // The full-size scrollable version is used when a wide formula is revealed.
    // Concealed attachments still have to fit under the spoiler mask.
    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
        textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint
    ) -> CGRect {
        fittedBounds(textContainer, fragment: proposedLineFragment)
    }

    override func attachmentBounds(
        for textContainer: NSTextContainer?, proposedLineFragment: CGRect,
        glyphPosition: CGPoint, characterIndex: Int
    ) -> CGRect {
        fittedBounds(textContainer, fragment: proposedLineFragment)
    }

    private func fittedBounds(_ container: NSTextContainer?, fragment: CGRect) -> CGRect {
        let available = container?.size.width ?? 0
        let width = available > 0 ? available : fragment.width
        guard width > 0, bounds.width > width else { return bounds }
        let ratio = width / bounds.width
        return bounds.applying(CGAffineTransform(scaleX: ratio, y: ratio))
    }
}
