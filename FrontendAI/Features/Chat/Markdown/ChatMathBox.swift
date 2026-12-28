import UIKit

/// A measured fragment with the origin on its baseline. Nested fractions,
/// scripts and arrays are composed without allocating intermediate bitmaps.
@MainActor
struct ChatMathBox {
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    let draw: (CGPoint) -> Void

    static func space(_ width: CGFloat) -> Self {
        Self(width: width, ascent: 0, descent: 0) { _ in }
    }

    private struct Glyph: Hashable {
        let scalar: Unicode.Scalar
        let size: CGFloat
        let italic: Bool
        let bold: Bool
    }
    private static var glyphs: [Glyph: Self] = [:]

    static func text(_ string: String, size: CGFloat, italic: Bool = false, bold: Bool = false) -> Self {
        // Digits, operators and variables repeat across otherwise unique formulas.
        // Keep only single glyphs. The drawing context supplies the current color.
        guard let scalar = Unicode.Scalar(string) else {
            return makeText(string, size: size, italic: italic, bold: bold)
        }
        let key = Glyph(scalar: scalar, size: size, italic: italic, bold: bold)
        if let box = glyphs[key] { return box }
        let box = makeText(string, size: size, italic: italic, bold: bold)
        if glyphs.count >= 256 { glyphs.removeAll(keepingCapacity: true) }
        glyphs[key] = box
        return box
    }

    private static func makeText(_ string: String, size: CGFloat, italic: Bool, bold: Bool) -> Self {
        let face = bold ? "TimesNewRomanPS-BoldMT" : italic ? "TimesNewRomanPS-ItalicMT" : "TimesNewRomanPSMT"
        let font = UIFont(name: face, size: size) ?? .systemFont(ofSize: size)
        let text = NSAttributedString(string: string, attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ])
        let line = CTLineCreateWithAttributedString(text)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let left = max(0, -ink.minX)
        let width = max(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), ink.maxX) + left
        return Self(width: width, ascent: max(size * 0.48, ink.maxY), descent: max(0, -ink.minY)) { point in
            guard let context = UIGraphicsGetCurrentContext() else { return }
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: point.x + left, y: point.y)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }

    static func row(_ parts: [Self]) -> Self {
        Self(width: parts.reduce(0) { $0 + $1.width }, ascent: parts.map(\.ascent).max() ?? 0,
             descent: parts.map(\.descent).max() ?? 0) { point in
            var origin = point
            for part in parts {
                part.draw(origin)
                origin.x += part.width
            }
        }
    }

    static func fraction(_ top: Self, _ bottom: Self, size: CGFloat, rule: Bool) -> Self {
        let width = max(top.width, bottom.width) + 0.32 * size
        let axis = 0.25 * size
        let gap = size * (rule ? 0.18 : 0.12)
        let above = axis + gap + top.descent
        let below = bottom.ascent + gap - axis
        return Self(width: width, ascent: top.ascent + above, descent: bottom.descent + below) { point in
            top.draw(CGPoint(x: point.x + (width - top.width) / 2, y: point.y - above))
            bottom.draw(CGPoint(x: point.x + (width - bottom.width) / 2, y: point.y + below))
            if rule {
                UIRectFill(CGRect(x: point.x, y: point.y - axis - size * 0.026, width: width, height: size * 0.052))
            }
        }
    }

    func scripts(upper: Self?, lower: Self?, size: CGFloat, limits: Bool) -> Self {
        let top = upper ?? .space(0)
        let bottom = lower ?? .space(0)
        let margin = size * 0.09
        let above = limits ? ascent + top.descent + margin : max(ascent * 0.65, size * 0.4 + top.descent)
        let below = limits ? descent + bottom.ascent + margin : max(descent + size * 0.17, bottom.ascent - size * 0.22)
        let extra = max(top.width, bottom.width)
        let span = limits ? max(width, extra) : width + margin + extra
        return Self(width: span, ascent: upper == nil ? ascent : max(ascent, above + top.ascent),
                    descent: lower == nil ? descent : max(descent, below + bottom.descent)) { point in
            let x = point.x + width + margin
            draw(CGPoint(x: limits ? point.x + (span - width) / 2 : point.x, y: point.y))
            top.draw(CGPoint(x: limits ? point.x + (span - top.width) / 2 : x, y: point.y - above))
            bottom.draw(CGPoint(x: limits ? point.x + (span - bottom.width) / 2 : x, y: point.y + below))
        }
    }

    func radical(index: Self?, size: CGFloat) -> Self {
        let margin = size * 0.12
        let rise = ascent + margin
        let lead = max(0, (index?.width ?? 0) - size * 0.26)
        let hook = size * 0.66
        return Self(width: lead + hook + width + margin,
                    ascent: max(rise + margin, (index?.ascent ?? 0) + rise * 0.55), descent: descent + margin) { point in
            index?.draw(CGPoint(x: point.x, y: point.y - rise * 0.55))
            let x = point.x + lead
            let bottom = point.y + descent
            let path = UIBezierPath()
            path.lineWidth = size * 0.055
            path.move(to: CGPoint(x: x, y: bottom - size * 0.34))
            path.addLine(to: CGPoint(x: x + size * 0.14, y: bottom - size * 0.43))
            path.addLine(to: CGPoint(x: x + size * 0.32, y: bottom))
            path.addLine(to: CGPoint(x: x + hook, y: point.y - rise))
            path.addLine(to: CGPoint(x: x + hook + width + margin, y: point.y - rise))
            path.stroke()
            draw(CGPoint(x: x + hook + margin * 0.5, y: point.y))
        }
    }

    func fenced(_ left: String, _ right: String, size: CGFloat) -> Self {
        func delimiter(_ string: String) -> Self {
            guard !string.isEmpty, string != "." else { return .space(0) }
            let glyph = Self.text(string, size: size)
            let height = max(size, ascent + descent + size * 0.14)
            let scale = height / max(glyph.ascent + glyph.descent, 1)
            let above = (height + ascent - descent) / 2
            return Self(width: glyph.width + size * 0.1, ascent: above, descent: height - above) { point in
                guard let context = UIGraphicsGetCurrentContext() else { return }
                context.saveGState()
                context.translateBy(x: point.x + size * 0.05, y: point.y - above)
                context.scaleBy(x: 1, y: scale)
                glyph.draw(CGPoint(x: 0, y: glyph.ascent))
                context.restoreGState()
            }
        }
        return .row([delimiter(left), self, delimiter(right)])
    }

    static func grid(_ rows: [[Self]], size: CGFloat, aligned: Bool, leftJustified: Bool) -> Self {
        let columns = rows.map(\.count).max() ?? 0
        var widths = [CGFloat](repeating: 0, count: columns)
        for row in rows {
            for (i, cell) in row.enumerated() { widths[i] = max(widths[i], cell.width) }
        }
        let ascents = rows.map { $0.map(\.ascent).max() ?? 0 }
        let descents = rows.map { $0.map(\.descent).max() ?? 0 }
        let gap = size * 0.45
        let spacing = size * (aligned ? 0.12 : 0.85)
        let height = ascents.reduce(0, +) + descents.reduce(0, +) + CGFloat(rows.count - 1) * gap
        let width = widths.reduce(0, +) + CGFloat(columns - 1) * spacing
        let above = height / 2 + size * 0.25
        return Self(width: width, ascent: above, descent: height - above) { point in
            var y = point.y - above
            for (rowIndex, row) in rows.enumerated() {
                y += ascents[rowIndex]
                var x = point.x
                for (i, cell) in row.enumerated() {
                    let alignment: CGFloat = aligned ? (i.isMultiple(of: 2) ? 1 : 0) : (leftJustified ? 0 : 0.5)
                    cell.draw(CGPoint(x: x + (widths[i] - cell.width) * alignment, y: y))
                    x += widths[i] + spacing
                }
                y += descents[rowIndex] + gap
            }
        }
    }
}

extension ChatMathBox {
    func boxed(size: CGFloat) -> Self {
        let inset = size * 0.28
        let span = width + 2 * inset
        return Self(width: span, ascent: ascent + inset, descent: descent + inset) { point in
            let rect = CGRect(x: point.x, y: point.y - ascent - inset,
                              width: span, height: ascent + descent + 2 * inset)
            let border = UIBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = size * 0.045
            border.stroke()
            draw(CGPoint(x: point.x + inset, y: point.y))
        }
    }

    func accent(_ mark: Self?, size: CGFloat) -> Self {
        let margin = size * 0.1
        let span = max(width, mark?.width ?? 0)
        let rise = ascent + margin + (mark?.descent ?? 0)
        return Self(width: span, ascent: rise + (mark?.ascent ?? margin), descent: descent) { point in
            draw(CGPoint(x: point.x + (span - width) / 2, y: point.y))
            if let mark {
                mark.draw(CGPoint(x: point.x + (span - mark.width) / 2, y: point.y - rise))
            } else {
                UIRectFill(CGRect(x: point.x, y: point.y - rise, width: width, height: size * 0.05))
            }
        }
    }
}
