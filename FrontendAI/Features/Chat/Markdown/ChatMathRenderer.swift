import UIKit

/// Reserve the final size synchronously. Measuring an inline formula should
/// neither allocate a bitmap nor typeset it again when TextKit asks for ink.
@MainActor
enum ChatMathRenderer {
    struct Formula {
        let image: UIImage
        let descent: CGFloat
    }

    private struct Layout {
        let box: ChatMathBox
        let bounds: CGSize
        let origin: CGPoint
        let descent: CGFloat
    }

    private final class Entry {
        let width: CGFloat?
        var pending: Layout?
        var formula: Formula?
        var color: UIColor?

        init(_ layout: Layout?) {
            width = layout?.bounds.width
            pending = layout
        }
    }

    // NSArray hashes by count. Using the full key keeps unrelated equations
    // out of the same bucket as the cache fills during a long scroll.
    private final class Key: NSObject {
        let expression: ChatMathExpression
        let size, scale: CGFloat

        init?(_ expression: ChatMathExpression, size: CGFloat, scale: CGFloat) {
            guard !expression.source.isEmpty, expression.source.utf8.count <= 4096,
                  size.isFinite, size > 0, size <= 512, scale.isFinite else { return nil }
            self.expression = expression
            self.size = size
            self.scale = min(max(scale, 1), 3)
        }

        override var hash: Int { expression.hashValue ^ size.hashValue ^ scale.hashValue }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return size == other.size && scale == other.scale && expression == other.expression
        }
    }

    private static let cache: NSCache<Key, Entry> = {
        let cache = NSCache<Key, Entry>()
        cache.countLimit = 128
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    static func width(_ expression: ChatMathExpression, size: CGFloat, scale: CGFloat) -> CGFloat? {
        guard let key = Key(expression, size: size, scale: scale) else { return nil }
        if let hit = cache.object(forKey: key) { return hit.width }
        let entry = Entry(layout(expression, size: size, scale: key.scale))
        // Charge pending draw instructions until they are replaced by the image.
        cache.setObject(entry, forKey: key, cost: expression.source.utf8.count * 256)
        return entry.width
    }

    static func render(_ expression: ChatMathExpression, size: CGFloat, color: UIColor, scale: CGFloat) -> Formula? {
        guard let key = Key(expression, size: size, scale: scale) else { return nil }
        let scale = key.scale
        let entry = cache.object(forKey: key) ?? Entry(layout(expression, size: size, scale: scale))
        if entry.width == nil {
            cache.setObject(entry, forKey: key)
            return nil
        }
        if entry.color == color, let formula = entry.formula { return formula }
        guard let layout = entry.pending ?? layout(expression, size: size, scale: scale) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: layout.bounds, format: format).image { _ in
            color.set()
            layout.box.draw(layout.origin)
        }
        let result = Formula(image: image, descent: layout.descent)
        entry.pending = nil
        entry.formula = result
        entry.color = color
        let cost = image.cgImage.map { $0.height * $0.bytesPerRow } ?? 0
        cache.setObject(entry, forKey: key, cost: cost)
        return result
    }

    private static func layout(_ expression: ChatMathExpression, size: CGFloat, scale: CGFloat) -> Layout? {
        var typesetter = ChatMathTypesetter(expression)
        guard let box = try? typesetter.layout(size: expression.isDisplay ? size * 1.15 : size) else { return nil }
        let inset = max(1, ceil(size * 0.08))
        let ascent = ceil(box.ascent) + inset
        let descent = ceil(box.descent) + inset
        let bounds = CGSize(width: ceil(box.width) + inset * 2, height: ascent + descent)
        guard bounds.width * scale <= 16384, bounds.height * scale <= 4096,
              bounds.width * bounds.height * scale * scale <= 1_500_000 else { return nil }
        return Layout(box: box, bounds: bounds, origin: CGPoint(x: inset, y: ascent), descent: descent)
    }
}
