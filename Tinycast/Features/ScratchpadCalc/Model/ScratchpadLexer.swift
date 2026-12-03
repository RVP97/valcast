import Foundation

enum ScratchpadSyntaxKind: Equatable, Sendable {
    case heading
    case comment
    case variableDeclaration
    case variableReference
    case number
    case unit
    case currency
    case `operator`
    case keyword
    case function
    case color
    case prose
}

struct ScratchpadSyntaxSpan: Equatable, Sendable {
    /// UTF-16 range within the single logical line, ready for `NSAttributedString`.
    let utf16Range: NSRange
    let kind: ScratchpadSyntaxKind
}

enum ScratchpadLexer {
    private static let keywords: Set<String> = [
        "in", "to", "as", "of", "off", "on", "at", "plus", "minus", "times", "over",
        "mod", "modulo", "xor", "and", "prev", "sum", "total", "avg", "average",
        "now", "today", "tomorrow", "yesterday", "time", "hex", "bin", "binary",
        "oct", "octal", "dec", "decimal", "sci", "scientific", "rgb", "rgba", "hsl", "hsla",
        "half", "double", "twice", "triple", "quarter", "third", "what", "is", "percent",
        "unix", "pi", "tau", "phi"
    ]

    private static let functions: Set<String> = [
        "sqrt", "cbrt", "abs", "round", "floor", "ceil", "sin", "cos", "tan",
        "asin", "acos", "atan", "sinh", "cosh", "tanh", "ln", "log", "log10", "log2",
        "exp", "pow", "fact", "min", "max", "mod", "fromunix", "rgb", "rgba", "hsl", "hsla"
    ]

    /// Produces non-overlapping UTF-16 syntax spans for one logical line.
    static func highlightLine(
        _ line: String,
        knownVariables: Set<String>,
        assignedVariable: String?,
        defaultCurrency: String = "USD",
        rates: ScratchpadRateTable = .empty
    ) -> [ScratchpadSyntaxSpan] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let fullLength = (line as NSString).length
        guard fullLength > 0 else { return [] }

        if trimmed.hasPrefix("#") && !isHexColorPrefix(trimmed) {
            return [ScratchpadSyntaxSpan(utf16Range: NSRange(location: 0, length: fullLength), kind: .heading)]
        }
        if trimmed.hasPrefix("//") || trimmed.hasPrefix("--") {
            return [ScratchpadSyntaxSpan(utf16Range: NSRange(location: 0, length: fullLength), kind: .comment)]
        }

        var spans: [ScratchpadSyntaxSpan] = []
        let nsLine = line as NSString
        var commentStart = fullLength

        // Detect trailing inline `//` comment outside URLs.
        if let range = line.range(of: "//") {
            let offset = line.utf16.distance(from: line.startIndex, to: range.lowerBound)
            if offset == 0 || line[line.index(before: range.lowerBound)] != ":" {
                commentStart = offset
            }
        }

        let codePart = nsLine.substring(to: commentStart)
        let chars = Array(codePart.utf16)
        var i = 0
        var assignedDone = false

        while i < chars.count {
            let cu = chars[i]
            if cu == 32 || cu == 9 {
                i += 1
                continue
            }

            // Hex color literal `#rrggbb` / `#rgb`
            if cu == 35 {
                let start = i
                var j = i + 1
                while j < chars.count, isHexCodeUnit(chars[j]) { j += 1 }
                let hexLen = j - start - 1
                if hexLen == 3 || hexLen == 6 || hexLen == 8 {
                    spans.append(.init(utf16Range: NSRange(location: start, length: j - start), kind: .color))
                    i = j
                    continue
                }
            }

            // Multi-char currency prefix like MX$, CA$, AU$, R$, US$, HK$, NZ$, NT$, S$
            if let multiLen = matchMultiCharCurrencyPrefix(in: codePart, atUTF16: i) {
                spans.append(.init(utf16Range: NSRange(location: i, length: multiLen), kind: .currency))
                i += multiLen
                continue
            }

            // Single-char currency symbols ($, €, £, ¥, ₹, ₽, ₩, ₺, ₴, ₱, ฿, ₫, ₪, ₿)
            let scalarStr = nsLine.substring(with: NSRange(location: i, length: 1))
            if scalarStr == "$" || ScratchpadUnitCatalog.currencySymbolMap[scalarStr] != nil {
                spans.append(.init(utf16Range: NSRange(location: i, length: 1), kind: .currency))
                i += 1
                continue
            }

            // Numbers (including 0x..., 0b..., 0o..., scientific 1.5e6, comma-grouped, compact k/M/B/T)
            if isDigit(cu) || (cu == 46 && i + 1 < chars.count && isDigit(chars[i + 1])) {
                let end = scanNumberUTF16(chars, from: i)
                spans.append(.init(utf16Range: NSRange(location: i, length: end - i), kind: .number))
                i = end
                continue
            }

            // Two-char operators: ->, **, <<, >>
            if i + 1 < chars.count {
                let next = chars[i + 1]
                if (cu == 45 && next == 62) || (cu == 42 && next == 42)
                    || (cu == 60 && next == 60) || (cu == 62 && next == 62)
                {
                    spans.append(.init(utf16Range: NSRange(location: i, length: 2), kind: .operator))
                    i += 2
                    continue
                }
            }

            // Single-char operators
            if isOperatorCodeUnit(cu) {
                spans.append(.init(utf16Range: NSRange(location: i, length: 1), kind: .operator))
                i += 1
                continue
            }

            // Words / identifiers / compound units like km/h, m/s, MB/s, °C, °F
            if isWordStart(codePart, atUTF16: i) {
                let start = i
                var j = i + 1
                while j < chars.count, isWordContinuation(codePart, atUTF16: j) {
                    j += 1
                }
                // Include `/s` or `/h` if part of a known compound unit like km/h, m/s, MB/s
                if j + 1 < chars.count && chars[j] == 47 {
                    var k = j + 1
                    while k < chars.count, isWordContinuation(codePart, atUTF16: k) { k += 1 }
                    let candidate = nsLine.substring(with: NSRange(location: start, length: k - start))
                    if ScratchpadUnitCatalog.resolve(candidate, defaultCurrency: defaultCurrency, rates: rates) != nil {
                        j = k
                    }
                }
                let word = nsLine.substring(with: NSRange(location: start, length: j - start))
                let lower = word.lowercased()
                let kind: ScratchpadSyntaxKind
                if !assignedDone, let assignedVariable, word == assignedVariable {
                    kind = .variableDeclaration
                    assignedDone = true
                } else if functions.contains(lower) {
                    kind = .function
                } else if knownVariables.contains(word) || knownVariables.contains(lower) {
                    kind = .variableReference
                } else if keywords.contains(lower) {
                    kind = .keyword
                } else if let unit = ScratchpadUnitCatalog.resolve(
                    word, defaultCurrency: defaultCurrency, rates: rates)
                {
                    kind = unit.isCurrency ? .currency : .unit
                } else {
                    kind = .prose
                }
                spans.append(.init(utf16Range: NSRange(location: start, length: j - start), kind: kind))
                i = j
                continue
            }

            i += 1
        }

        if commentStart < fullLength {
            spans.append(
                .init(
                    utf16Range: NSRange(location: commentStart, length: fullLength - commentStart),
                    kind: .comment))
        }
        return spans
    }

    static func isHexColorPrefix(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("#") else { return false }
        let rest = trimmed.dropFirst().prefix(while: { $0.isHexDigit })
        guard rest.count == 3 || rest.count == 6 || rest.count == 8 else { return false }
        let after = trimmed.dropFirst(1 + rest.count)
        return after.isEmpty || after.first?.isWhitespace == true
    }

    private static func matchMultiCharCurrencyPrefix(in text: String, atUTF16 offset: Int) -> Int? {
        let ns = text as NSString
        guard offset + 2 <= ns.length else { return nil }
        if offset + 3 <= ns.length {
            let three = ns.substring(with: NSRange(location: offset, length: 3))
            if ScratchpadUnitCatalog.currencySymbolMap[three] != nil { return 3 }
        }
        let two = ns.substring(with: NSRange(location: offset, length: 2))
        if ScratchpadUnitCatalog.currencySymbolMap[two] != nil { return 2 }
        return nil
    }

    private static func scanNumberUTF16(_ chars: [UInt16], from start: Int) -> Int {
        var i = start
        // Base-prefixed integers: 0x, 0b, 0o
        if chars[i] == 48, i + 2 < chars.count {
            let next = chars[i + 1]
            if next == 120 || next == 88 { // x / X
                i += 2
                while i < chars.count, isHexCodeUnit(chars[i]) || chars[i] == 95 { i += 1 }
                return i
            }
            if next == 98 || next == 66 { // b / B
                i += 2
                while i < chars.count, chars[i] == 48 || chars[i] == 49 || chars[i] == 95 { i += 1 }
                return i
            }
            if next == 111 || next == 79 { // o / O
                i += 2
                while i < chars.count, (48...55).contains(chars[i]) || chars[i] == 95 { i += 1 }
                return i
            }
        }
        while i < chars.count, isDigit(chars[i]) || chars[i] == 44 || chars[i] == 95 {
            // Stop before trailing comma if not followed by 3 digits
            if chars[i] == 44 {
                if i + 3 < chars.count && isDigit(chars[i + 1]) && isDigit(chars[i + 2]) && isDigit(chars[i + 3]) {
                    i += 1
                    continue
                }
                break
            }
            i += 1
        }
        if i < chars.count && chars[i] == 46 {
            if i + 1 < chars.count && isDigit(chars[i + 1]) {
                i += 1
                while i < chars.count, isDigit(chars[i]) { i += 1 }
            }
        }
        // Scientific exponent
        if i < chars.count && (chars[i] == 101 || chars[i] == 69) {
            var j = i + 1
            if j < chars.count && (chars[j] == 43 || chars[j] == 45) { j += 1 }
            if j < chars.count && isDigit(chars[j]) {
                i = j
                while i < chars.count, isDigit(chars[i]) { i += 1 }
            }
        }
        // Compact magnitude suffix `k`, `M`, `B`, `T` only if not followed by another letter.
        if i < chars.count {
            let c = chars[i]
            let isSuffix = (c == 107 || c == 75 || c == 77 || c == 66 || c == 84)
            let nextIsLetter = (i + 1 < chars.count) && isAsciiLetter(chars[i + 1])
            if isSuffix && !nextIsLetter {
                i += 1
            }
        }
        return i
    }

    private static func isDigit(_ cu: UInt16) -> Bool { (48...57).contains(cu) }
    private static func isAsciiLetter(_ cu: UInt16) -> Bool {
        (65...90).contains(cu) || (97...122).contains(cu)
    }
    private static func isHexCodeUnit(_ cu: UInt16) -> Bool {
        isDigit(cu) || (65...70).contains(cu) || (97...102).contains(cu)
    }

    private static func isOperatorCodeUnit(_ cu: UInt16) -> Bool {
        // + - * / ^ % = ( ) , ! & | ~ × ÷
        switch cu {
        case 43, 45, 42, 47, 94, 37, 61, 40, 41, 44, 33, 38, 124, 126, 215, 247: true
        default: false
        }
    }

    private static func isWordStart(_ text: String, atUTF16 offset: Int) -> Bool {
        let cu = (text as NSString).character(at: offset)
        if cu == 95 || cu == 176 || cu == 181 || cu == 960 || cu == 964 || cu == 966 { return true }
        if isAsciiLetter(cu) { return true }
        if cu > 127, let scalar = UnicodeScalar(cu) {
            return CharacterSet.letters.contains(scalar)
        }
        return false
    }

    private static func isWordContinuation(_ text: String, atUTF16 offset: Int) -> Bool {
        let cu = (text as NSString).character(at: offset)
        if isWordStart(text, atUTF16: offset) || isDigit(cu) || cu == 178 || cu == 179 { return true }
        return false
    }
}
