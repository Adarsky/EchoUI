import SwiftUI
import Testing
@testable import FrontendAI

@MainActor
struct ChatMathRendererTests {
    private func render(_ source: String, display: Bool = false, size: CGFloat = 17,
                        color: UIColor = .black, scale: CGFloat = 3) -> ChatMathRenderer.Formula? {
        ChatMathRenderer.render(.init(source: source, isDisplay: display), size: size, color: color, scale: scale)
    }

    @Test(arguments: [
        #"x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}"#,
        #"\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}"#,
        #"\sum_{i=1}^{n} i = \frac{n(n+1)}{2}"#,
        #"\lim_{x\to 0}\frac{\sin x}{x}=1"#,
        #"\boxed{\frac{a}{b}+\sqrt{c}}"#,
        #"\left(\binom{n}{k}\right)^2"#,
        #"\forall x\in\mathbb{R}, \quad \sqrt[3]{x^3}=x"#,
        #"\begin{bmatrix}1 & 2 \\ 3 & 4\end{bmatrix}"#,
        #"\begin{aligned}y &= x^2 \\ z &= y+1\end{aligned}"#,
        #"\begin{cases}x & \text{if } x\ge 0 \\ -x & \text{otherwise}\end{cases}"#,
        #"\hat{x} + \bar{y} + \vec{z}"#
    ])
    func rendersEquationsWithBaselineAndVisibleInk(_ source: String) throws {
        for display in [false, true] {
            let formula = try #require(render(source, display: display))
            let image = try #require(formula.image.cgImage)
            #expect(image.width > 0 && image.height > 0)
            #expect(formula.descent > 0 && formula.descent < formula.image.size.height)
            let data = try #require(image.dataProvider?.data)
            let pixels = try #require(CFDataGetBytePtr(data))
            #expect(UnsafeBufferPointer(start: pixels, count: CFDataGetLength(data)).contains { $0 != 0 })
        }
    }

    @Test
    func avoidsRepeatedRasterizationAndRespectsChangesInStyle() throws {
        let expression = #"\frac{a}{b}"#
        let base = try #require(render(expression))
        let start = ContinuousClock.now
        for _ in 0..<10_000 {
            guard render(expression)?.image === base.image else {
                Issue.record("Re-rendered a previously cached equation")
                return
            }
        }
        print("LaTeX: 10,000 cache hits in \(ContinuousClock.now - start)")
        let large = try #require(render(expression, size: 34))
        let display = try #require(render(expression, display: true))
        let white = try #require(render(expression, color: .white))
        let retina = try #require(render(expression, scale: 2))
        #expect(large.image.size.height > base.image.size.height)
        #expect(display.image.size.height > base.image.size.height)
        #expect(white.image !== base.image)
        #expect(retina.image.scale == 2)
        #expect(retina.image.size == base.image.size)
    }

    @Test
    func measuringInlineMathPreservesCachedInkAcrossColorChanges() throws {
        let expression = ChatMathExpression(source: "x^2 + 7x", isDisplay: false)
        let width = try #require(ChatMathRenderer.width(expression, size: 19, scale: 2))
        for color in [UIColor.black, .white, .black] {
            let formula = try #require(render(expression.source, size: 19, color: color, scale: 2))
            #expect(formula.image.size.width == width)
            #expect(ChatMathRenderer.width(expression, size: 19, scale: 2) == width)
            let cached = try #require(render(expression.source, size: 19, color: color, scale: 2))
            #expect(cached.image === formula.image)

            // Normalize to premultiplied RGBA. A white glyph's RGB channels match
            // its alpha, including antialiased edges. Black ink has zero RGB.
            let image = try #require(cached.image.cgImage)
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            try pixels.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                ))
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            let ink = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0 + 3] > 0 }
            try #require(!ink.isEmpty)
            let matchesColor = ink.allSatisfy { offset in
                let expected = color == .white ? Int(pixels[offset + 3]) : 0
                return (0..<3).allSatisfy { abs(Int(pixels[offset + $0]) - expected) <= 1 }
            }
            #expect(matchesColor, "Incorrect glyph color for \(color)")
        }
    }

    @Test
    func rejectsUnsupportedAndExcessiveInputAndPreservesSource() throws {
        for source in ["", #"\frac{1}"#, #"x_{i"#, #"\notSupported{x}"#, #"\left(x"#,
                       #"\begin{matrix} x & y \end{cases}"#, String(repeating: "{", count: 100),
                       String(repeating: #"\sqrt"#, count: 60) + "x", String(repeating: "W", count: 1000),
                       String(repeating: "x", count: 100_000)] {
            #expect(render(source) == nil)
        }
        let text = try #require(ChatMarkdownParser.parse(#"Safe $\notSupported{x}$ text"#).first?.parts.first?.text)
        let native = ChatMarkdownLinkTextStyle.attributedText(text, environment: .init(), textColor: .primary)
        #expect(native.string == #"Safe \notSupported{x} text"#)
    }

    @Test
    func selectionAndConversationPreviewKeepReadableFormulas() throws {
        let source = #"🧭 $x^2$ and $\sqrt{x}$"#
        let text = try #require(ChatMarkdownParser.parse(source).first?.parts.first?.text)
        let view = ChatMarkdownParagraphView().textView
        view.attributedText = ChatMarkdownLinkTextStyle.attributedText(text, environment: .init(), textColor: .white)
        view.selectedRange = NSRange(location: 0, length: view.attributedText.length)
        #expect(view.selectionWithMathSource() == source)
        #expect(String(ChatMarkdownPreview.render(source).characters) == #"🧭 x^2 and \sqrt{x}"#)
        #expect(!String(ChatMarkdownPreview.render("<spoiler>$x^2$</spoiler>").characters).contains("x^2"))
    }
}
