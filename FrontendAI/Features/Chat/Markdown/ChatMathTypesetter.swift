import UIKit

/// A bounded math-mode grammar. Unknown commands and invalid grouping fail the
/// whole expression so the original input remains legible and can be copied.
@MainActor
struct ChatMathTypesetter {
    private typealias Box = ChatMathBox
    private enum Failure: Error { case unsupported }
    private let display: Bool
    private var tokens: ArraySlice<String>

    init(_ expression: ChatMathExpression) {
        display = expression.isDisplay
        var input = expression.source[...]
        var result: [String] = []
        while let character = input.popFirst() {
            if character == "\\", let next = input.first {
                let name = next.isLetter ? input.prefix(while: \.isLetter) : input.prefix(1)
                result.append("\\" + name)
                input = input[name.endIndex...]
            } else {
                result.append(String(character))
            }
        }
        tokens = result[...]
    }

    mutating func layout(size: CGFloat) throws -> ChatMathBox {
        guard tokens.count <= 1024 else { throw Failure.unsupported }
        let box = try row(size, depth: 0)
        guard tokens.isEmpty, box.width > 0 else { throw Failure.unsupported }
        return box
    }

    private mutating func skipSpaces() {
        while tokens.first?.first?.isWhitespace == true { tokens.removeFirst() }
    }

    private mutating func take(_ expected: String) -> Bool {
        guard tokens.first == expected else { return false }
        tokens.removeFirst()
        return true
    }

    private mutating func row(_ size: CGFloat, depth: Int, stop: String? = nil) throws -> Box {
        guard depth < 24 else { throw Failure.unsupported }
        var parts: [Box] = []
        skipSpaces()
        while let next = tokens.first, next != stop, !["}", "&", "\\\\", "\\end", "\\right"].contains(next) {
            var limits = display && depth == 0 && Self.limits.contains(next)
            let base = try atom(size, depth: depth)
            skipSpaces()
            if take("\\limits") { limits = true }
            if take("\\nolimits") { limits = false }
            var upper: Box?
            var lower: Box?
            while tokens.first == "^" || tokens.first == "_" {
                let isUpper = take("^")
                if !isUpper { tokens.removeFirst() }
                let script = try atom(max(size * 0.7, 7), depth: depth + 1)
                if isUpper && upper == nil { upper = script }
                else if !isUpper && lower == nil { lower = script }
                else { throw Failure.unsupported }
                skipSpaces()
            }
            parts.append(upper == nil && lower == nil ? base :
                            base.scripts(upper: upper, lower: lower, size: size, limits: limits))
        }
        return .row(parts)
    }

    private mutating func atom(_ size: CGFloat, depth: Int) throws -> Box {
        skipSpaces()
        guard depth < 24, let token = tokens.popFirst() else { throw Failure.unsupported }
        switch token {
        case "{":
            let body = try row(size, depth: depth + 1)
            guard take("}") else { throw Failure.unsupported }
            return body
        case "}", "^", "_", "&": throw Failure.unsupported
        case "\\frac", "\\dfrac", "\\tfrac", "\\binom":
            let large = token == "\\dfrac" || (display && depth == 0 && token != "\\tfrac")
            let subsize = max(7, size * (large ? 1 : 0.78))
            let top = try atom(subsize, depth: depth + 1)
            let bottom = try atom(subsize, depth: depth + 1)
            let fraction = Box.fraction(top, bottom, size: size, rule: token != "\\binom")
            return token == "\\binom" ? fraction.fenced("(", ")", size: size) : fraction
        case "\\sqrt":
            skipSpaces()
            var index: Box?
            if take("[") {
                index = try row(max(size * 0.55, 7), depth: depth + 1, stop: "]")
                guard take("]") else { throw Failure.unsupported }
            }
            return try atom(size, depth: depth + 1).radical(index: index, size: size)
        case "\\left":
            let left = try delimiter()
            let content = try row(size, depth: depth + 1)
            guard take("\\right") else { throw Failure.unsupported }
            return try content.fenced(left, delimiter(), size: size)
        case "\\begin":
            return try matrix(size, depth: depth + 1)
        case "\\boxed":
            return try atom(size, depth: depth + 1).boxed(size: size)
        case "\\text", "\\mathrm", "\\mathbf", "\\mathit", "\\operatorname", "\\textrm", "\\textbf", "\\textit":
            let text = try textGroup()
            return .text(text, size: size, italic: token.hasSuffix("it"), bold: token.hasSuffix("bf"))
        case "\\mathbb":
            let letters = try textGroup()
            guard let symbol = Self.blackboard[letters] else { throw Failure.unsupported }
            return .text(symbol, size: size)
        case "\\hat", "\\bar", "\\overline", "\\vec", "\\dot", "\\ddot", "\\tilde":
            let body = try atom(size, depth: depth + 1)
            let name = ["\\hat": "ˆ", "\\vec": "→", "\\dot": "˙", "\\ddot": "¨", "\\tilde": "˜"][token]
            let mark = name.map { Box.text($0, size: size * 0.8) }
            return body.accent(mark, size: size)
        case "\\displaystyle", "\\textstyle": return .space(0)
        default:
            if let spacing = Self.spacing[token] { return .space(size * spacing) }
            if Self.functions.contains(token) {
                return .row([.text(String(token.dropFirst()), size: size), .space(size * 0.1)])
            }
            let symbol = Self.symbols[token] ?? token
            guard !symbol.hasPrefix("\\") else { throw Failure.unsupported }
            let large = display && depth == 0 && Self.largeOperators.contains(token)
            let glyph = Box.text(symbol, size: large ? size * 1.4 : size,
                                 italic: token.first?.isLetter == true)
            if Self.operators.contains(symbol) {
                let gap = Box.space(size * 0.15)
                return .row([gap, glyph, gap])
            }
            return glyph
        }
    }

    private mutating func delimiter() throws -> String {
        skipSpaces()
        guard let token = tokens.popFirst() else { throw Failure.unsupported }
        let result = Self.symbols[token] ?? token
        guard result.count == 1, "()[]{}|‖.⟨⟩⌊⌋⌈⌉".contains(result) else { throw Failure.unsupported }
        return result
    }

    private mutating func textGroup() throws -> String {
        skipSpaces()
        guard take("{"), let end = tokens.firstIndex(of: "}"),
              !tokens[..<end].contains(where: { $0 == "{" || $0.hasPrefix("\\") }) else { throw Failure.unsupported }
        let value = tokens[..<end].joined()
        tokens = tokens[(end + 1)...]
        return value
    }

    private mutating func matrix(_ size: CGFloat, depth: Int) throws -> Box {
        let name = try textGroup()
        guard let fences = Self.matrices[name] else { throw Failure.unsupported }
        var rows: [[Box]] = []
        repeat {
            var cells: [Box] = []
            repeat {
                guard cells.count < 32, rows.count < 32 else { throw Failure.unsupported }
                cells.append(try row(size, depth: depth))
            } while take("&")
            rows.append(cells)
            skipSpaces()
        } while take("\\\\")
        guard take("\\end"), try textGroup() == name else { throw Failure.unsupported }
        let grid = Box.grid(rows, size: size, aligned: name.hasPrefix("align"), leftJustified: name == "cases")
        return grid.fenced(fences.0, fences.1, size: size)
    }
}
