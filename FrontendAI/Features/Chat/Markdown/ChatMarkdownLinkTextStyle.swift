import SwiftUI

extension NSAttributedString.Key {
    static let chatSpoilerID = NSAttributedString.Key("FrontendAI.ChatSpoilerID")
    static let chatMathSource = NSAttributedString.Key("FrontendAI.ChatMathSource")
}

@MainActor
enum ChatMarkdownLinkTextStyle {
    private static let stableWrapping: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakStrategy = []
        return style
    }()

    static func attributedText(_ text: AttributedString, environment: EnvironmentValues, textColor: Color) -> NSAttributedString {
        let text = ChatMarkdownInlineStyle.applyingEmphasisColor(to: text, textColor: textColor)
        let result = NSMutableAttributedString(string: "")
        let context = environment.fontResolutionContext
        var containsMath = false
        for run in text.runs {
            var font = run.font ?? environment.font ?? .body
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { font = font.bold() }
            if run.inlinePresentationIntent?.contains(.emphasized) == true { font = font.italic() }
            let resolved = font.resolve(in: context)
            var nativeFont = resolved.ctFont as UIFont
            if resolved.isMonospaced || run.inlinePresentationIntent?.contains(.code) == true,
               let descriptor = nativeFont.fontDescriptor.withDesign(.monospaced) {
                nativeFont = UIFont(descriptor: descriptor, size: resolved.pointSize)
            }
            let color = UIColor(cgColor: (run.foregroundColor ?? textColor).resolve(in: environment).cgColor)
            var attributes: [NSAttributedString.Key: Any] = [
                .font: nativeFont,
                .paragraphStyle: stableWrapping,
                .foregroundColor: color
            ]
            if let id = run[ChatSpoilerAttribute.self] { attributes[.chatSpoilerID] = id }
            if let link = run.link { attributes[.link] = link }
            if let background = run.backgroundColor {
                attributes[.backgroundColor] = UIColor(cgColor: background.resolve(in: environment).cgColor)
            }
            if run.inlinePresentationIntent?.contains(.strikethrough) == true {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            var string = String(text[run.range].characters)
            if let math = run[ChatMathAttribute.self] {
                if let formula = ChatMathRenderer.render(math, size: nativeFont.pointSize, color: color,
                                                         scale: environment.displayScale) {
                    let attachment = ChatMathAttachment()
                    attachment.image = formula.image
                    attachment.bounds = CGRect(origin: CGPoint(x: 0, y: -formula.descent), size: formula.image.size)
                    attachment.accessibilityLabel = math.source
                    attributes[.attachment] = attachment
                    attributes[.chatMathSource] = math.source
                    containsMath = true
                } else {
                    string = String(repeating: math.source, count: string.count)
                }
            }
            result.append(NSAttributedString(string: string, attributes: attributes))
        }
        if containsMath {
            // TextKit can revise soft breaks around a formula as it infers the
            // paragraph's language from later words. Keep mixed math neutral.
            result.addAttribute(.init(kCTLanguageAttributeName as String), value: "und",
                                range: NSRange(location: 0, length: result.length))
            // Keep the final glyph's advance unchanged when a new paragraph
            // arrives. Leave the font's kerning intact on all visible characters.
            for (index, unit) in result.string.utf16.enumerated() where unit == 10 {
                result.addAttribute(.kern, value: 0, range: NSRange(location: index, length: 1))
            }
        }
        return result
    }
}
