import Foundation

/// Hand-rolled, locale-independent number formatting, so every locale renders identically.
enum CalcFormatter {
    static func expression(_ query: String) -> String {
        var output = ""
        output.reserveCapacity(query.utf8.count)
        var pendingSpace = false
        for character in query {
            if character.isBlank {
                pendingSpace = !output.isEmpty
                continue
            }
            if pendingSpace { output.append(" ") }
            pendingSpace = false
            output.append(character == "*" ? "×" : character == "/" ? "÷" : character)
        }
        return output
    }

    /// Human-facing: ≤10 significant digits, trailing zeros trimmed, thousands separators.
    static func display(_ value: Double) -> String {
        grouped(copyText(value))
    }

    /// Every integer up to 2^53 is exactly representable as a Double.
    private static let maxExactInteger = 9_007_199_254_740_992.0

    /// Same rounding, no grouping — what lands on the pasteboard.
    static func copyText(_ value: Double) -> String {
        let v = value == 0 ? 0 : value  // normalize -0
        // Past 2^53 the precision is genuinely gone, so exponent form is the honest answer there.
        if v.rounded() == v && abs(v) <= maxExactInteger {
            return String(Int64(v))
        }
        return String(format: "%.10g", v)
    }

    /// Money: 2 decimals, widening below a cent. Never `%g`. docs/features/calculator.md
    static func currency(_ value: Double) -> String {
        let magnitude = abs(value)
        // Below ~1e-9 the digits are noise, and a literal "0.00" avoids `%.2f`'s "-0.00".
        guard magnitude >= 1e-9 else { return "0.00" }
        guard magnitude < 0.01 else { return String(format: "%.2f", value) }
        var text = String(format: "%.\(3 - Int(floor(log10(magnitude))))f", value)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    /// Whole feet + remaining inches, for the bare metric-length auto-conversion only.
    static func compoundFeetInches(_ feet: Double) -> String {
        let sign = feet < 0 ? "-" : ""
        let magnitude = abs(feet)
        let wholeFeet = magnitude.rounded(.towardZero)
        let inches = (magnitude - wholeFeet) * 12
        let feetPart =
            wholeFeet == 0 ? "" : "\(sign)\(display(wholeFeet)) \(wholeFeet == 1 ? "foot" : "feet")"
        let inchText = display(inches)
        let inchPart = "\(inchText) \(inchText == "1" ? "inch" : "inches")"
        if feetPart.isEmpty { return "\(sign)\(inchPart)" }
        return "\(feetPart) \(inchPart)"
    }

    /// Seconds as the largest units that fit: `8,700` → `2 hr 25 min`.
    static func timespan(_ seconds: Double) -> String {
        guard seconds.isFinite else { return display(seconds) }
        let sign = seconds < 0 ? "-" : ""
        var remainder = abs(seconds).rounded()
        var parts: [String] = []
        for step in timespanSteps where remainder >= step.seconds {
            let count = (remainder / step.seconds).rounded(.towardZero)
            remainder -= count * step.seconds
            parts.append("\(grouped(String(format: "%.0f", count))) \(step.symbol)")
        }
        // Sub-second input has no whole part to show, so it keeps its own precision.
        if parts.isEmpty { return "\(display(seconds)) s" }
        return sign + parts.joined(separator: " ")
    }

    /// Weeks are the largest step: a month is not a fixed number of seconds.
    private static let timespanSteps: [(seconds: Double, symbol: String)] = [
        (604800, "wk"), (86400, "day"), (3600, "hr"), (60, "min"), (1, "s")
    ]

    /// Insert `,` every three integer digits. Exponent-form strings pass through untouched.
    static func grouped(_ text: String) -> String {
        let bytes = text.utf8
        guard !bytes.contains(101), !bytes.contains(69) else { return text }
        let signCount = bytes.first == 45 ? 1 : 0
        let integer = bytes.prefix { $0 != 46 }
        guard integer.count - signCount > 3 else { return text }
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count + integer.count / 3)
        for (index, byte) in bytes.enumerated() {
            if index > signCount, index < integer.count, (integer.count - index) % 3 == 0 {
                output.append(44)
            }
            output.append(byte)
        }
        return String(bytes: output, encoding: .utf8)!
    }

    /// Raw numeric text stripped of grouping, currency codes, and trailing units for formula paste.
    static func unformattedAnswer(_ text: String) -> String {
        let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        guard !stripped.isEmpty else { return text }
        let lowered = stripped.lowercased()
        if lowered.hasPrefix("0x") || lowered.hasPrefix("0b") || lowered.hasPrefix("0o") {
            return text
        }
        var index = stripped.startIndex
        if stripped[index] == "-" || stripped[index] == "+" {
            stripped.formIndex(after: &index)
        }
        let digitsStart = index
        while index < stripped.endIndex, stripped[index].isASCII, stripped[index].isNumber {
            stripped.formIndex(after: &index)
        }
        if index < stripped.endIndex, stripped[index] == "." {
            stripped.formIndex(after: &index)
            while index < stripped.endIndex, stripped[index].isASCII, stripped[index].isNumber {
                stripped.formIndex(after: &index)
            }
        }
        guard index > digitsStart else { return text }
        if index < stripped.endIndex, stripped[index] == "e" || stripped[index] == "E" {
            let expStart = index
            stripped.formIndex(after: &index)
            if index < stripped.endIndex, stripped[index] == "+" || stripped[index] == "-" {
                stripped.formIndex(after: &index)
            }
            let expDigits = index
            while index < stripped.endIndex, stripped[index].isASCII, stripped[index].isNumber {
                stripped.formIndex(after: &index)
            }
            if index == expDigits { index = expStart }
        }
        let remainder = stripped[index...]
        if remainder.contains(":") || remainder.contains(where: { $0.isASCII && $0.isNumber }) {
            return text
        }
        return String(stripped[..<index])
    }

    /// Reverses a unit or currency conversion query (`100 usd to eur` → `100 eur to usd`).
    static func swappedConversionQuery(_ query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let connectors = [" to ", " in ", " into ", " as ", " -> ", " → "]
        var bestMatch: (range: Range<String.Index>, token: String)?
        for token in connectors {
            if let range = trimmed.range(of: token, options: [.caseInsensitive, .backwards]) {
                if bestMatch == nil || range.lowerBound > bestMatch!.range.lowerBound {
                    bestMatch = (range, token)
                }
            }
        }
        guard let match = bestMatch else { return nil }
        let lhs = trimmed[..<match.range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = trimmed[match.range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lhs.isEmpty, isUnitToken(rhs) else { return nil }

        let connector = trimmed[match.range].trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = lhs.first, prefixCurrencySymbols.contains(first) {
            let amount = lhs.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
            guard isAmountToken(amount) else { return nil }
            return "\(amount) \(rhs) \(connector) \(first)"
        }

        var idx = lhs.startIndex
        if idx < lhs.endIndex, lhs[idx] == "-" || lhs[idx] == "+" { lhs.formIndex(after: &idx) }
        let numStart = idx
        while idx < lhs.endIndex,
            lhs[idx].isASCII && (lhs[idx].isNumber || lhs[idx] == "." || lhs[idx] == ",")
        {
            lhs.formIndex(after: &idx)
        }
        guard idx > numStart else { return nil }
        let amount = String(lhs[..<idx])
        let sourceUnit = lhs[idx...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard isUnitToken(sourceUnit) else { return nil }
        return "\(amount) \(rhs) \(connector) \(sourceUnit)"
    }

    private static let prefixCurrencySymbols: Set<Character> = ["$", "€", "£", "¥", "₹", "₩", "₽", "฿", "₪", "₿"]

    private static func isUnitToken(_ text: String) -> Bool {
        guard let first = text.first, !(first.isASCII && first.isNumber) else { return false }
        return !text.contains(where: { "+*=()".contains($0) })
    }

    private static func isAmountToken(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        var hasDigit = false
        for (i, ch) in text.enumerated() {
            if ch.isASCII && ch.isNumber {
                hasDigit = true
            } else if ch == "." || ch == "," || (i == 0 && (ch == "-" || ch == "+")) {
                continue
            } else {
                return false
            }
        }
        return hasDigit
    }
}

extension Character {
    var isBlank: Bool {
        if let ascii = asciiValue { return ascii == 32 || (9...13).contains(ascii) }
        return isWhitespace
    }
}
