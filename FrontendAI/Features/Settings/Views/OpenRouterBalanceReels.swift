import SwiftUI

struct OpenRouterBalanceReels {
    let stationary: AttributedString
    let columns: [Column]
    var duration: TimeInterval? { columns.compactMap(\.end).max() }

    struct Column {
        let glyphs: [AttributedString]
        let initialDigit: Int
        let targetDigit: Int
        let speed: Double
        let release: TimeInterval?

        private var brakingDistance: Double {
            guard let release else { return 0 }
            let position = Double(initialDigit) + release * speed
            let difference = Double(targetDigit) - position
            let forward = difference - floor(difference / 10) * 10
            return forward < 1 ? forward + 10 : forward
        }

        var end: TimeInterval? {
            release.map { $0 + 2 * brakingDistance / speed }
        }

        func position(at time: TimeInterval) -> Double {
            let elapsed = max(0, time)
            guard let release, elapsed >= release, let end else {
                return Double(initialDigit) + elapsed * speed
            }
            let from = Double(initialDigit) + release * speed
            let distance = brakingDistance
            guard elapsed < end else { return (from + distance).rounded() }
            let remaining = (end - elapsed) / (end - release)
            return from + distance * (1 - remaining * remaining)
        }
    }

    init(amount: String, original: String, responseDelay: TimeInterval?) {
        let characters = Array(amount)
        let originalDigits = Array(original.compactMap(\.wholeNumberValue).reversed())
        var transparent = AttributeContainer()
        transparent.foregroundColor = .clear
        var stationary = AttributedString()
        var digits: [(offset: Int, value: Int, zero: UInt32)] = []
        for (offset, character) in characters.enumerated() {
            var segment = AttributedString(String(character))
            if let scalar = character.unicodeScalars.first, scalar.properties.generalCategory == .decimalNumber,
               let digit = character.wholeNumberValue {
                digits.append((offset, digit, scalar.value - UInt32(digit)))
                segment.foregroundColor = .clear
            }
            stationary += segment
        }
        self.stationary = stationary
        columns = digits.enumerated().map { index, digit in
            let place = digits.count - index - 1
            let prefix = AttributedString(String(characters[..<digit.offset]), attributes: transparent)
            let suffix = AttributedString(String(characters[(digit.offset + 1)...]), attributes: transparent)
            // Transparent neighbors keep each glyph at its native currency-layout position, including in RTL locales.
            let glyphs = (0..<10).map { number in
                let glyph = Unicode.Scalar(digit.zero + UInt32(number)).map(String.init) ?? String(number)
                return prefix + AttributedString(glyph) + suffix
            }
            return Column(
                glyphs: glyphs,
                initialDigit: originalDigits.indices.contains(place) ? originalDigits[place] : 0,
                targetDigit: digit.value,
                speed: 36 + Double(place % 3) * 3,
                release: responseDelay.map { max(0.13, $0) + Double(min(index, 5)) * 0.018 }
            )
        }
    }
}
