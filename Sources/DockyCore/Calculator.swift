import Foundation

/// Rechnet Ausdrücke mit + − × ÷, Prozent und Klammern aus.
public enum Calculator {
    /// `nil`, wenn der Text keine Rechnung ist.
    public static func evaluate(_ text: String) -> Double? {
        var parser = Parser(text)
        guard let value = parser.expression(), parser.isAtEnd, parser.usedOperator, value.number.isFinite
        else { return nil }
        return value.number
    }

    /// Mit höchstens zehn Nachkommastellen, ohne Tausendertrennung, damit man es einsetzen kann.
    public static func format(_ value: Double, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 10
        if abs(value) >= 1e15 || (value != 0 && abs(value) < 1e-9) { formatter.numberStyle = .scientific }
        return formatter.string(from: NSNumber(value: value == 0 ? 0 : value)) ?? String(value)
    }

    private struct Value {
        var number: Double
        /// Steht für sich allein mit Prozentzeichen, etwa in „200 + 10 %“.
        var isPercent = false
    }

    private struct Parser {
        private let characters: [Character]
        private var position = 0
        private var depth = 0
        var usedOperator = false

        init(_ text: String) {
            characters = text.filter { !$0.isWhitespace }.map { character in
                switch character {
                case ",": "."
                case "×", "x", "·": "*"
                case "÷", ":": "/"
                case "−", "–": "-"
                default: character
                }
            }
        }

        var isAtEnd: Bool { position == characters.count }
        private var next: Character? { position < characters.count ? characters[position] : nil }

        private mutating func take(_ options: Set<Character>) -> Character? {
            guard let character = next, options.contains(character) else { return nil }
            position += 1
            return character
        }

        mutating func expression() -> Value? {
            guard var left = term() else { return nil }
            while let op = take(["+", "-"]) {
                usedOperator = true
                guard let right = term() else { return nil }
                // Wie am Taschenrechner: 200 + 10 % meint 10 % von 200.
                let amount = right.isPercent ? left.number * right.number : right.number
                left = Value(number: op == "+" ? left.number + amount : left.number - amount)
            }
            return left
        }

        private mutating func term() -> Value? {
            guard var left = factor() else { return nil }
            while let op = take(["*", "/"]) {
                usedOperator = true
                guard let right = factor() else { return nil }
                left = Value(number: op == "*" ? left.number * right.number : left.number / right.number)
            }
            return left
        }

        private mutating func factor() -> Value? {
            if let sign = take(["-", "+"]) {
                guard depth < 100 else { return nil }
                depth += 1
                defer { depth -= 1 }
                guard var value = factor() else { return nil }
                if sign == "-" { value.number.negate() }
                return value
            }
            var value: Value
            if take(["("]) != nil {
                guard depth < 100 else { return nil }
                depth += 1
                defer { depth -= 1 }
                guard let inner = expression(), take([")"]) != nil else { return nil }
                value = Value(number: inner.number)
            } else {
                var digits = ""
                while let digit = take(Set("0123456789.")) { digits.append(digit) }
                guard let number = Double(digits) else { return nil }
                value = Value(number: number)
            }
            while take(["%"]) != nil {
                usedOperator = true
                value = Value(number: value.number / 100, isPercent: true)
            }
            return value
        }
    }
}
