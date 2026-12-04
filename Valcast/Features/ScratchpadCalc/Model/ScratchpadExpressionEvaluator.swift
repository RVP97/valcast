import Foundation

struct ScratchpadEvalContext {
    let config: ScratchpadCalcConfig
    var css: ScratchpadCSSContext
    var variables: [String: ScratchpadValue]
    var previousValue: ScratchpadValue?
    var blockValues: [ScratchpadValue]
}

enum ScratchpadExpressionEvaluator {
    private enum Token: Equatable {
        case number(Double)
        case currencyPrefix(ScratchpadUnit)
        case ident(String)
        case plus, minus, star, slash, caret, percent, bang
        case bitAnd, bitOr, bitNot, shl, shr
        case arrow
        case lparen, rparen, comma
    }

    static func evaluate(
        _ rawLine: String,
        context: ScratchpadEvalContext
    ) -> ScratchpadValue? {
        let stripped = stripInlineComment(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return nil }
        if stripped.hasPrefix("#") && !ScratchpadLexer.isHexColorPrefix(stripped) { return nil }
        if stripped.hasPrefix("//") || stripped.hasPrefix("--") { return nil }

        let body = stripLeadingLabel(stripped)
        guard !body.isEmpty else { return nil }

        // 1. Color literals & conversions (#ff5733 in rgb, rgb(255, 87, 51) in hex, etc.)
        if let colorResult = evaluateColor(body) {
            return colorResult
        }

        // 2. Special percentage sentence patterns before general arithmetic.
        if let pctResult = evaluatePercentageSentence(body, context: context) {
            return pctResult
        }

        // 3. Date, time & timezone expressions.
        if let dateResult = ScratchpadDateTime.evaluateLine(body, config: context.config) {
            return dateResult
        }

        // 4. General expression parser with optional trailing conversion (`in`/`to`/`as`/`->`).
        return evaluateGeneralExpression(body, context: context)
    }

    /// Strips `Label: expr` when the prefix is plain label text (not a timestamp like `14:00`).
    static func stripLeadingLabel(_ line: String) -> String {
        guard let colon = line.firstIndex(of: ":") else { return line }
        let afterColon = line.index(after: colon)
        guard afterColon < line.endIndex, line[afterColon].isWhitespace else { return line }
        let prefix = line[..<colon].trimmingCharacters(in: .whitespaces)
        guard !prefix.isEmpty else { return line }
        // Keep time literals like "14:00" or URLs like "http://".
        guard !prefix.contains(where: { $0.isNumber || $0 == "(" || $0 == ")" }) else { return line }
        let lowerPrefix = prefix.lowercased()
        if lowerPrefix == "http" || lowerPrefix == "https" { return line }
        return String(line[afterColon...]).trimmingCharacters(in: .whitespaces)
    }

    static func stripInlineComment(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("//") || trimmed.hasPrefix("--") { return "" }
        if let range = line.range(of: "//") {
            if range.lowerBound == line.startIndex || line[line.index(before: range.lowerBound)] != ":" {
                return String(line[..<range.lowerBound])
            }
        }
        return line
    }

    // MARK: - Colors

    private static func evaluateColor(_ text: String) -> ScratchpadValue? {
        let (lhs, targetRaw) = splitTrailingConversion(text)
        guard let color = ScratchpadColor.parse(lhs) else { return nil }
        if let targetRaw {
            guard let format = ScratchpadColor.parseFormatTarget(targetRaw) else { return nil }
            return .color(color.converted(to: format))
        }
        return .color(color)
    }

    // MARK: - Percentage Sentences

    private static func evaluatePercentageSentence(
        _ text: String, context: ScratchpadEvalContext
    ) -> ScratchpadValue? {
        let cleaned = text.trimmingCharacters(in: CharacterSet(charactersIn: "? \t"))
        let lower = cleaned.lowercased()

        // "50 is what % of 200" / "50 is what percent of 200"
        for marker in [" is what % of ", " is what percent of ", " is what percentage of "] {
            if let range = lower.range(of: marker) {
                let leftExpr = String(cleaned[..<range.lowerBound])
                let rightExpr = String(cleaned[range.upperBound...])
                guard let a = evalNumberOrQuantity(leftExpr, context: context),
                    let b = evalNumberOrQuantity(rightExpr, context: context),
                    let ratio = ratioBetween(a, b, context: context)
                else { return nil }
                return .percent(ratio * 100)
            }
        }

        // "50 as a % of 200" / "50 as % of 200" / "50 as a percent of 200"
        for marker in [" as a % of ", " as % of ", " as a percent of ", " as percent of "] {
            if let range = lower.range(of: marker) {
                let leftExpr = String(cleaned[..<range.lowerBound])
                let rightExpr = String(cleaned[range.upperBound...])
                guard let a = evalNumberOrQuantity(leftExpr, context: context),
                    let b = evalNumberOrQuantity(rightExpr, context: context),
                    let ratio = ratioBetween(a, b, context: context)
                else { return nil }
                return .percent(ratio * 100)
            }
        }

        // "30 is 20% of what"
        for suffix in [" of what", " of what number"] where lower.hasSuffix(suffix) {
            let head = String(cleaned.dropLast(suffix.count))
            if let isRange = head.lowercased().range(of: " is ") {
                let partExpr = String(head[..<isRange.lowerBound])
                let pctExpr = String(head[isRange.upperBound...])
                guard let partVal = evalNumberOrQuantity(partExpr, context: context),
                    let pctVal = evalNumberOrQuantity(pctExpr, context: context),
                    let pctNum = pctVal.numericValue, pctNum != 0,
                    let partNum = partVal.numericValue
                else { return nil }
                let whole = partNum / (pctNum / 100.0)
                return .number(whole, unit: partVal.unit, isPercent: false, display: .standard)
            }
        }

        // "120 to 150 as %" / "120 to 150 as a %" / "120 to 150 in %"
        for suffix in [" as %", " as a %", " as percent", " as a percent", " in %"]
        where lower.hasSuffix(suffix) {
            let head = String(cleaned.dropLast(suffix.count))
            if let toRange = head.lowercased().range(of: " to ") {
                let fromExpr = String(head[..<toRange.lowerBound])
                let toExpr = String(head[toRange.upperBound...])
                guard let a = evalNumberOrQuantity(fromExpr, context: context),
                    let b = evalNumberOrQuantity(toExpr, context: context),
                    let ratio = ratioBetween(b, a, context: context)
                else { return nil }
                return .percent((ratio - 1.0) * 100.0, signed: true)
            }
        }

        // "20% off 150" / "150 off 20%" / "20% on 150" / "150 on 20%"
        if let offRange = lower.range(of: " off ") {
            let leftExpr = String(cleaned[..<offRange.lowerBound])
            let rightExpr = String(cleaned[offRange.upperBound...])
            guard let lv = evalNumberOrQuantity(leftExpr, context: context),
                let rv = evalNumberOrQuantity(rightExpr, context: context)
            else { return nil }
            if lv.isPercentValue, let pct = lv.numericValue, let base = rv.numericValue {
                return .number(base * (1.0 - pct / 100.0), unit: rv.unit, isPercent: false, display: .standard)
            }
            if rv.isPercentValue, let pct = rv.numericValue, let base = lv.numericValue {
                return .number(base * (1.0 - pct / 100.0), unit: lv.unit, isPercent: false, display: .standard)
            }
        }

        if let onRange = lower.range(of: " on ") {
            let leftExpr = String(cleaned[..<onRange.lowerBound])
            let rightExpr = String(cleaned[onRange.upperBound...])
            guard let lv = evalNumberOrQuantity(leftExpr, context: context),
                let rv = evalNumberOrQuantity(rightExpr, context: context)
            else { return nil }
            if lv.isPercentValue, let pct = lv.numericValue, let base = rv.numericValue {
                return .number(base * (1.0 + pct / 100.0), unit: rv.unit, isPercent: false, display: .standard)
            }
            if rv.isPercentValue, let pct = rv.numericValue, let base = lv.numericValue {
                return .number(base * (1.0 + pct / 100.0), unit: lv.unit, isPercent: false, display: .standard)
            }
        }

        return nil
    }

    private static func ratioBetween(
        _ a: ScratchpadValue, _ b: ScratchpadValue, context: ScratchpadEvalContext
    ) -> Double? {
        guard let av = a.numericValue, let bv = b.numericValue, bv != 0 else { return nil }
        if let au = a.unit, let bu = b.unit {
            guard let convertedA = ScratchpadUnitCatalog.convert(
                av, from: au, to: bu, css: context.css, rates: context.config.rates)
            else { return nil }
            return convertedA / bv
        }
        return av / bv
    }

    private static func evalNumberOrQuantity(
        _ text: String, context: ScratchpadEvalContext
    ) -> ScratchpadValue? {
        evaluateGeneralExpression(text.trimmingCharacters(in: .whitespaces), context: context)
    }

    // MARK: - General Expressions

    private static func evaluateGeneralExpression(
        _ text: String, context: ScratchpadEvalContext
    ) -> ScratchpadValue? {
        let (lhsRaw, targetRaw) = splitTrailingConversion(text)
        let targetKind = targetRaw.flatMap { parseConversionTarget($0, context: context) }

        // Only split off a trailing conversion if the RHS is actually a recognized target.
        let exprSource = targetKind != nil ? lhsRaw : text
        let tokens = tokenize(exprSource, context: context, isDataConversion: isDataTarget(targetKind))
        guard !tokens.isEmpty else { return nil }

        var parser = Parser(tokens: tokens, context: context)
        guard var value = parser.parseExpression() else { return nil }

        // Require that at least one meaningful math/value token was consumed (blocks pure prose).
        guard parser.consumedMeaningful else { return nil }

        if let targetKind {
            guard let converted = applyConversion(value, to: targetKind, context: context) else {
                return nil
            }
            value = converted
        }
        return value
    }

    private enum ConversionTarget {
        case unit(ScratchpadUnit)
        case display(ScratchpadNumberDisplay)
        case color(ScratchpadColorFormat)
    }

    private static func isDataTarget(_ target: ConversionTarget?) -> Bool {
        guard case .unit(let unit) = target else { return false }
        return unit.category == .data || unit.category == .dataRate
    }

    private static func parseConversionTarget(
        _ raw: String, context: ScratchpadEvalContext
    ) -> ConversionTarget? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        switch lower {
        case "hex", "hexadecimal": return .display(.hex)
        case "bin", "binary": return .display(.binary)
        case "oct", "octal": return .display(.octal)
        case "dec", "decimal": return .display(.standard)
        case "sci", "scientific": return .display(.scientific)
        default: break
        }
        if let colorFmt = ScratchpadColor.parseFormatTarget(lower) {
            return .color(colorFmt)
        }
        if let unit = ScratchpadUnitCatalog.resolve(
            trimmed,
            defaultCurrency: context.config.defaultCurrency,
            rates: context.config.rates)
        {
            return .unit(unit)
        }
        return nil
    }

    private static func applyConversion(
        _ value: ScratchpadValue, to target: ConversionTarget, context: ScratchpadEvalContext
    ) -> ScratchpadValue? {
        switch (value, target) {
        case (.number(let raw, let unit, let isPercent, _), .display(let display)):
            if display == .hex || display == .binary || display == .octal,
                ScratchpadIntConversion.exactInt64(raw) == nil
            {
                return nil
            }
            guard unit == nil, !isPercent else {
                return .number(raw, unit: unit, isPercent: isPercent, display: display)
            }
            return .number(raw, unit: nil, isPercent: false, display: display)
        case (.number(let raw, let fromUnit, let isPercent, _), .unit(let toUnit)):
            if isPercent { return nil }
            if let fromUnit {
                guard let converted = ScratchpadUnitCatalog.convert(
                    raw, from: fromUnit, to: toUnit, css: context.css, rates: context.config.rates)
                else { return nil }
                return .quantity(converted, unit: toUnit)
            }
            // Bare number converted to a unit attaches that unit directly.
            return .quantity(raw, unit: toUnit)
        case (.color(let color), .color(let fmt)):
            return .color(color.converted(to: fmt))
        default:
            return nil
        }
    }

    private static func splitTrailingConversion(_ text: String) -> (String, String?) {
        let connectors = [" -> ", " to ", " in ", " as "]
        let lower = text.lowercased()
        var best: Range<String.Index>?
        for conn in connectors {
            if let range = lower.range(of: conn, options: .backwards) {
                if best == nil || range.lowerBound > best!.lowerBound {
                    best = range
                }
            }
        }
        guard let best else { return (text, nil) }
        let lhs = String(text[..<best.lowerBound]).trimmingCharacters(in: .whitespaces)
        let rhs = String(text[best.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !lhs.isEmpty, !rhs.isEmpty else { return (text, nil) }
        return (lhs, rhs)
    }

    // MARK: - Tokenizer

    private static func tokenize(
        _ input: String, context: ScratchpadEvalContext, isDataConversion: Bool
    ) -> [Token] {
        // Normalize spoken multi-word operators before scanning.
        var text = input
        let multiWordReplacements: [(String, String)] = [
            ("multiplied by", "*"),
            ("divided by", "/"),
            ("half of", "0.5 *"),
            ("quarter of", "0.25 *"),
            ("a quarter of", "0.25 *"),
            ("third of", "(1/3) *"),
            ("a third of", "(1/3) *"),
            ("double ", "2 * "),
            ("twice ", "2 * "),
            ("triple ", "3 * "),
            ("sq ft", "sqft"),
            ("square feet", "sqft"),
            ("square foot", "sqft"),
            ("sq m", "sqm"),
            ("square meters", "sqm"),
            ("square meter", "sqm"),
            ("sq km", "sqkm"),
            ("sq cm", "sqcm"),
            ("sq mm", "sqmm"),
            ("sq in", "sqin"),
            ("sq yd", "sqyd"),
            ("sq mi", "sqmi"),
            ("fl oz", "floz"),
            ("fluid ounces", "floz"),
            ("fluid ounce", "floz"),
            ("metric tons", "tonne"),
            ("metric ton", "tonne"),
            ("nautical miles", "nmi"),
            ("nautical mile", "nmi"),
            ("light years", "ly"),
            ("light year", "ly"),
            ("astronomical units", "au"),
            ("astronomical unit", "au")
        ]
        let lowerInput = text.lowercased()
        if lowerInput.contains(" ") {
            for (phrase, replacement) in multiWordReplacements where lowerInput.contains(phrase) {
                text = replaceCaseInsensitiveWordPhrase(text, phrase: phrase, with: replacement)
            }
        }

        let chars = Array(text)
        var tokens: [Token] = []
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }

            // Multi-char currency prefixes like MX$, CA$, AU$, R$, US$, HK$, NZ$, NT$, S$
            if i + 2 < chars.count {
                let three = String(chars[i..<(i + 3)])
                if let code = ScratchpadUnitCatalog.currencySymbolMap[three],
                    let unit = ScratchpadUnitCatalog.byID["cur:\(code)"]
                {
                    tokens.append(.currencyPrefix(unit))
                    i += 3
                    continue
                }
            }
            if i + 1 < chars.count {
                let two = String(chars[i..<(i + 2)])
                if let code = ScratchpadUnitCatalog.currencySymbolMap[two],
                    let unit = ScratchpadUnitCatalog.byID["cur:\(code)"]
                {
                    tokens.append(.currencyPrefix(unit))
                    i += 2
                    continue
                }
            }

            // Single-char currency symbols ($ or €, £, ¥, ...)
            let s1 = String(c)
            if s1 == "$" {
                // Single-char `$` is currency prefix unless starting a `$var` identifier.
                let nextIsIdent = (i + 1 < chars.count) && (chars[i + 1].isLetter || chars[i + 1] == "_")
                if !nextIsIdent,
                    let unit = ScratchpadUnitCatalog.resolve(
                        "$", defaultCurrency: context.config.defaultCurrency, rates: context.config.rates)
                {
                    tokens.append(.currencyPrefix(unit))
                    i += 1
                    continue
                }
            } else if let code = ScratchpadUnitCatalog.currencySymbolMap[s1],
                let unit = ScratchpadUnitCatalog.byID["cur:\(code)"]
            {
                tokens.append(.currencyPrefix(unit))
                i += 1
                continue
            }

            // Numbers (hex, bin, oct, decimal, scientific, compact k/M/B/T)
            if c.isASCII && c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                let (val, nextIndex) = scanNumber(chars, from: i, isDataConversion: isDataConversion)
                tokens.append(.number(val))
                i = nextIndex
                continue
            }

            // Two-char operators
            if i + 1 < chars.count {
                let pair = String([c, chars[i + 1]])
                switch pair {
                case "->":
                    tokens.append(.arrow)
                    i += 2
                    continue
                case "**":
                    tokens.append(.caret)
                    i += 2
                    continue
                case "<<":
                    tokens.append(.shl)
                    i += 2
                    continue
                case ">>":
                    tokens.append(.shr)
                    i += 2
                    continue
                default: break
                }
            }

            // Single-char operators & delimiters
            switch c {
            case "+": tokens.append(.plus); i += 1; continue
            case "-", "−": tokens.append(.minus); i += 1; continue
            case "*", "×", "@": tokens.append(.star); i += 1; continue
            case "/", "÷": tokens.append(.slash); i += 1; continue
            case "^": tokens.append(.caret); i += 1; continue
            case "%": tokens.append(.percent); i += 1; continue
            case "!": tokens.append(.bang); i += 1; continue
            case "&": tokens.append(.bitAnd); i += 1; continue
            case "|": tokens.append(.bitOr); i += 1; continue
            case "~": tokens.append(.bitNot); i += 1; continue
            case "(": tokens.append(.lparen); i += 1; continue
            case ")": tokens.append(.rparen); i += 1; continue
            case ",": tokens.append(.comma); i += 1; continue
            default: break
            }

            // Identifiers, units, keywords, compound units (km/h, m/s, MB/s, °C, °F, m², etc.)
            if isIdentStart(c) {
                let start = i
                i += 1
                while i < chars.count && isIdentContinue(chars[i]) {
                    i += 1
                }
                // Handle compound slash units like km/h, m/s, ft/s, MB/s, KB/s, GB/s, B/s
                if i + 1 < chars.count && chars[i] == "/" && isIdentStart(chars[i + 1]) {
                    var k = i + 1
                    while k < chars.count && isIdentContinue(chars[k]) { k += 1 }
                    let compound = String(chars[start..<k])
                    if ScratchpadUnitCatalog.resolve(
                        compound, defaultCurrency: context.config.defaultCurrency, rates: context.config.rates)
                        != nil
                    {
                        tokens.append(.ident(compound))
                        i = k
                        continue
                    }
                }
                let word = String(chars[start..<i])
                let lower = word.lowercased()
                switch lower {
                case "plus": tokens.append(.plus)
                case "minus": tokens.append(.minus)
                case "times": tokens.append(.star)
                case "over": tokens.append(.slash)
                case "at":
                    // "3 coffees at $4.50" -> multiplication
                    tokens.append(.star)
                case "x" where isMultiplicationX(previous: tokens.last, chars: chars, nextIndex: i):
                    tokens.append(.star)
                default:
                    tokens.append(.ident(word))
                }
                continue
            }

            i += 1
        }
        return tokens
    }

    private static func isMultiplicationX(previous: Token?, chars: [Character], nextIndex: Int) -> Bool {
        guard case .number = previous else { return false }
        var j = nextIndex
        while j < chars.count && chars[j].isWhitespace { j += 1 }
        guard j < chars.count else { return false }
        return chars[j].isNumber || chars[j] == "$" || chars[j] == "("
    }

    private static func scanNumber(
        _ chars: [Character], from start: Int, isDataConversion: Bool
    ) -> (Double, Int) {
        var i = start
        // Base prefixes: 0x, 0b, 0o
        if chars[i] == "0", i + 2 < chars.count {
            let next = chars[i + 1].lowercased()
            if next == "x" {
                i += 2
                let numStart = i
                while i < chars.count, chars[i].isHexDigit || chars[i] == "_" { i += 1 }
                let digits = String(chars[numStart..<i]).replacingOccurrences(of: "_", with: "")
                return (Double(UInt64(digits, radix: 16) ?? 0), i)
            }
            if next == "b" {
                i += 2
                let numStart = i
                while i < chars.count, chars[i] == "0" || chars[i] == "1" || chars[i] == "_" { i += 1 }
                let digits = String(chars[numStart..<i]).replacingOccurrences(of: "_", with: "")
                return (Double(UInt64(digits, radix: 2) ?? 0), i)
            }
            if next == "o" {
                i += 2
                let numStart = i
                while i < chars.count, ("0"..."7").contains(chars[i]) || chars[i] == "_" { i += 1 }
                let digits = String(chars[numStart..<i]).replacingOccurrences(of: "_", with: "")
                return (Double(UInt64(digits, radix: 8) ?? 0), i)
            }
        }

        var buffer = ""
        while i < chars.count {
            let ch = chars[i]
            if ch.isASCII && ch.isNumber {
                buffer.append(ch)
                i += 1
            } else if ch == "_" {
                i += 1
            } else if ch == "," {
                if i + 3 < chars.count && chars[i + 1].isNumber && chars[i + 2].isNumber
                    && chars[i + 3].isNumber
                {
                    i += 1
                } else {
                    break
                }
            } else {
                break
            }
        }
        if i < chars.count && chars[i] == "." && i + 1 < chars.count && chars[i + 1].isNumber {
            buffer.append(".")
            i += 1
            while i < chars.count && chars[i].isASCII && chars[i].isNumber {
                buffer.append(chars[i])
                i += 1
            }
        }
        // Scientific notation: 1.5e6, 2e-3
        if i < chars.count && (chars[i] == "e" || chars[i] == "E") {
            var j = i + 1
            if j < chars.count && (chars[j] == "+" || chars[j] == "-") { j += 1 }
            if j < chars.count && chars[j].isASCII && chars[j].isNumber {
                buffer.append(contentsOf: chars[i...j])
                i = j + 1
                while i < chars.count && chars[i].isASCII && chars[i].isNumber {
                    buffer.append(chars[i])
                    i += 1
                }
            }
        }

        var value = Double(buffer) ?? 0
        // Compact suffixes: 12k, 3.5M, 2B (when not data conversion), 1.5T
        if i < chars.count {
            let suffix = chars[i]
            let nextIsLetter = (i + 1 < chars.count) && chars[i + 1].isLetter
            if !nextIsLetter {
                switch suffix {
                case "k", "K":
                    value *= 1_000
                    i += 1
                case "M":
                    value *= 1_000_000
                    i += 1
                case "B" where !isDataConversion:
                    value *= 1_000_000_000
                    i += 1
                case "T":
                    value *= 1_000_000_000_000
                    i += 1
                default: break
                }
            }
        }
        return (value, i)
    }

    private static func isIdentStart(_ c: Character) -> Bool {
        c.isLetter || c == "_" || c == "$" || c == "°" || c == "µ" || c == "π" || c == "τ" || c == "φ"
    }

    private static func isIdentContinue(_ c: Character) -> Bool {
        isIdentStart(c) || c.isNumber || c == "²" || c == "³"
    }

    private static func replaceCaseInsensitiveWordPhrase(
        _ text: String, phrase: String, with replacement: String
    ) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        let pattern = "\\b\(escaped)\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }

    // MARK: - Recursive-Descent Parser

    private struct Parser {
        let tokens: [Token]
        let context: ScratchpadEvalContext
        var pos = 0
        var consumedMeaningful = false
        var skippedProseCount = 0

        var current: Token? { pos < tokens.count ? tokens[pos] : nil }

        mutating func advance() {
            if pos < tokens.count { pos += 1 }
        }

        mutating func parseExpression() -> ScratchpadValue? {
            skipLeadingProse()
            guard let value = parseBitOr() else { return nil }
            skipTrailingProse()
            guard pos == tokens.count else { return nil }
            return value
        }

        private mutating func parseBitOr() -> ScratchpadValue? {
            guard var lhs = parseBitXor() else { return nil }
            while current == .bitOr {
                advance()
                guard let rhs = parseBitXor(),
                    let lv = lhs.numericValue, let rv = rhs.numericValue,
                    let li = ScratchpadIntConversion.exactInt64(lv),
                    let ri = ScratchpadIntConversion.exactInt64(rv)
                else { return nil }
                lhs = .scalar(Double(li | ri))
            }
            return lhs
        }

        private mutating func parseBitXor() -> ScratchpadValue? {
            guard var lhs = parseBitAnd() else { return nil }
            while case .ident(let word) = current, word.lowercased() == "xor" {
                advance()
                guard let rhs = parseBitAnd(),
                    let lv = lhs.numericValue, let rv = rhs.numericValue,
                    let li = ScratchpadIntConversion.exactInt64(lv),
                    let ri = ScratchpadIntConversion.exactInt64(rv)
                else { return nil }
                lhs = .scalar(Double(li ^ ri))
            }
            return lhs
        }

        private mutating func parseBitAnd() -> ScratchpadValue? {
            guard var lhs = parseShift() else { return nil }
            while current == .bitAnd {
                advance()
                guard let rhs = parseShift(),
                    let lv = lhs.numericValue, let rv = rhs.numericValue,
                    let li = ScratchpadIntConversion.exactInt64(lv),
                    let ri = ScratchpadIntConversion.exactInt64(rv)
                else { return nil }
                lhs = .scalar(Double(li & ri))
            }
            return lhs
        }

        private mutating func parseShift() -> ScratchpadValue? {
            guard var lhs = parseAdditive() else { return nil }
            while current == .shl || current == .shr {
                let isLeft = current == .shl
                advance()
                guard let rhs = parseAdditive(),
                    let lv = lhs.numericValue, let rv = rhs.numericValue,
                    let li = ScratchpadIntConversion.exactInt64(lv),
                    let rawShift = ScratchpadIntConversion.exactInt(rv)
                else { return nil }
                let shift = min(max(rawShift, 0), 62)
                lhs = .scalar(Double(isLeft ? (li << shift) : (li >> shift)))
            }
            return lhs
        }

        private mutating func parseAdditive() -> ScratchpadValue? {
            guard var lhs = parseMultiplicative() else { return nil }
            while true {
                skipNoiseWordsBeforeOperator()
                if current == .plus || current == .minus {
                    let isAdd = current == .plus
                    advance()
                    guard let rhs = parseMultiplicative() else { return nil }
                    guard let combined = combineAddSub(lhs, rhs, isAdd: isAdd) else { return nil }
                    lhs = combined
                    continue
                }
                // Handle compound durations/lengths like "2 hours 45 min" or "5 ft 10 in"
                if let lu = lhs.unit, (lu.category == .time || lu.category == .length),
                    case .number = current,
                    let rhs = parseMultiplicative(),
                    let ru = rhs.unit, ru.category == lu.category, ru.id != lu.id,
                    let combined = combineAddSub(lhs, rhs, isAdd: true)
                {
                    lhs = combined
                    continue
                }
                break
            }
            return lhs
        }

        private mutating func parseMultiplicative() -> ScratchpadValue? {
            guard var lhs = parseUnary() else { return nil }
            while true {
                skipNoiseWordsBeforeOperator()
                if current == .star {
                    advance()
                    guard let rhs = parseUnary(),
                        let combined = combineMul(lhs, rhs)
                    else { return nil }
                    lhs = combined
                    continue
                }
                if current == .slash {
                    advance()
                    guard let rhs = parseUnary(),
                        let combined = combineDiv(lhs, rhs)
                    else { return nil }
                    lhs = combined
                    continue
                }
                if case .ident(let word) = current {
                    let lower = word.lowercased()
                    if lower == "mod" || lower == "modulo" {
                        advance()
                        guard let rhs = parseUnary(),
                            let lv = lhs.numericValue, let rv = rhs.numericValue, rv != 0
                        else { return nil }
                        lhs = .number(
                            lv.truncatingRemainder(dividingBy: rv), unit: lhs.unit, isPercent: false,
                            display: .standard)
                        continue
                    }
                    if lower == "of" {
                        // "20% of 150" -> 30
                        advance()
                        guard let rhs = parseUnary(),
                            let combined = combineOf(lhs, rhs)
                        else { return nil }
                        lhs = combined
                        continue
                    }
                    if lower == "off" {
                        advance()
                        guard let rhs = parseUnary(),
                            let lv = lhs.numericValue, let rv = rhs.numericValue
                        else { return nil }
                        if lhs.isPercentValue {
                            lhs = .number(rv * (1 - lv / 100), unit: rhs.unit, isPercent: false, display: .standard)
                        } else if rhs.isPercentValue {
                            lhs = .number(lv * (1 - rv / 100), unit: lhs.unit, isPercent: false, display: .standard)
                        } else {
                            return nil
                        }
                        continue
                    }
                    if lower == "on" {
                        advance()
                        guard let rhs = parseUnary(),
                            let lv = lhs.numericValue, let rv = rhs.numericValue
                        else { return nil }
                        if lhs.isPercentValue {
                            lhs = .number(rv * (1 + lv / 100), unit: rhs.unit, isPercent: false, display: .standard)
                        } else if rhs.isPercentValue {
                            lhs = .number(lv * (1 + rv / 100), unit: lhs.unit, isPercent: false, display: .standard)
                        } else {
                            return nil
                        }
                        continue
                    }
                }
                // Implicit multiplication: `2(3+4)` or `2 pi` or `(1+2)(3+4)`
                if current == .lparen {
                    guard let rhs = parseUnary(), let combined = combineMul(lhs, rhs) else { return nil }
                    lhs = combined
                    continue
                }
                break
            }
            return lhs
        }

        private mutating func parseUnary() -> ScratchpadValue? {
            if current == .plus {
                advance()
                return parseUnary()
            }
            if current == .minus {
                advance()
                guard let inner = parseUnary(), case .number(let v, let u, let p, let d) = inner else {
                    return nil
                }
                return .number(-v, unit: u, isPercent: p, display: d)
            }
            if current == .bitNot {
                advance()
                guard let inner = parseUnary(), let v = inner.numericValue,
                    let iv = ScratchpadIntConversion.exactInt64(v)
                else { return nil }
                return .scalar(Double(~iv))
            }
            return parsePower()
        }

        private mutating func parsePower() -> ScratchpadValue? {
            guard var base = parsePostfix() else { return nil }
            if current == .caret {
                advance()
                guard let exp = parseUnary(),
                    let bv = base.numericValue, let ev = exp.numericValue
                else { return nil }
                let result = pow(bv, ev)
                guard result.isFinite else { return nil }
                base = .number(result, unit: base.unit, isPercent: false, display: .standard)
            }
            return base
        }

        private mutating func parsePostfix() -> ScratchpadValue? {
            guard var value = parsePrimary() else { return nil }
            while true {
                if current == .bang {
                    advance()
                    guard let v = value.numericValue, v >= 0, v <= 170, v.rounded() == v else {
                        return nil
                    }
                    value = .scalar(factorial(Int(v)))
                    continue
                }
                if current == .percent {
                    advance()
                    guard case .number(let v, nil, false, _) = value else { return nil }
                    value = .percent(v)
                    continue
                }
                // Attach trailing unit or currency (`5 m`, `50 EUR`, `100 km/h`).
                if case .number(let v, nil, false, let d) = value,
                    case .ident(let word) = current
                {
                    let lower = word.lowercased()
                    if !isReservedOperatorWord(lower) {
                        if let mult = wordMagnitudeMultiplier(lower) {
                            advance()
                            value = .number(v * mult, unit: nil, isPercent: false, display: d)
                            continue
                        }
                        if let unit = resolveUnitAvoidingVariable(word) {
                            advance()
                            value = .quantity(v, unit: unit)
                            continue
                        }
                    }
                }
                break
            }
            return value
        }

        private mutating func parsePrimary() -> ScratchpadValue? {
            skipProseBeforePrimary()
            guard let tok = current else { return nil }

            switch tok {
            case .number(let num):
                advance()
                consumedMeaningful = true
                return .scalar(num)

            case .currencyPrefix(let currency):
                advance()
                consumedMeaningful = true
                if case .number(let num) = current {
                    advance()
                    // Allow `$12k` / `$3.5 million`
                    var scaled = num
                    if case .ident(let w) = current, let mult = wordMagnitudeMultiplier(w.lowercased()) {
                        advance()
                        scaled *= mult
                    }
                    return .quantity(scaled, unit: currency)
                }
                if current == .lparen {
                    guard let inner = parseParenthesized(), let v = inner.numericValue else { return nil }
                    return .quantity(v, unit: currency)
                }
                return nil

            case .lparen:
                return parseParenthesized()

            case .ident(let word):
                let lower = word.lowercased()

                // Require parens for `sum`/`avg` calls so bare keywords aggregate the block.
                let nextIsParen = (pos + 1 < tokens.count) && (tokens[pos + 1] == .lparen)
                let isAggregateName = lower == "sum" || lower == "avg" || lower == "average"
                if isFunctionName(lower) && (!isAggregateName || nextIsParen) {
                    advance()
                    consumedMeaningful = true
                    return parseFunctionCall(name: lower)
                }

                // User variables take precedence over built-in aggregates (`total`, `sum`).
                if let varVal = context.variables[word] ?? context.variables[lower] {
                    advance()
                    consumedMeaningful = true
                    return varVal
                }

                // Special references: prev, sum, total, avg, average
                if lower == "prev" {
                    advance()
                    consumedMeaningful = true
                    return context.previousValue
                }
                if lower == "sum" || lower == "total" {
                    advance()
                    consumedMeaningful = true
                    return aggregateBlock(average: false)
                }
                if lower == "avg" || lower == "average" {
                    advance()
                    consumedMeaningful = true
                    return aggregateBlock(average: true)
                }

                // Math constants: pi, π, tau, τ, phi, φ, e
                if let constant = mathConstant(word) {
                    // Prevent lone "e" inside a prose sentence from falsely evaluating.
                    if word == "e", skippedProseCount > 0, tokens.count > 1, pos + 1 < tokens.count {
                        return nil
                    }
                    advance()
                    consumedMeaningful = true
                    return .scalar(constant)
                }

                return nil

            default:
                return nil
            }
        }

        private mutating func parseParenthesized() -> ScratchpadValue? {
            guard current == .lparen else { return nil }
            advance()
            guard let inner = parseBitOr() else { return nil }
            guard current == .rparen else { return nil }
            advance()
            return inner
        }

        private mutating func parseFunctionCall(name: String) -> ScratchpadValue? {
            var args: [ScratchpadValue] = []
            if current == .lparen {
                advance()
                if current != .rparen {
                    while true {
                        guard let arg = parseBitOr() else { return nil }
                        args.append(arg)
                        if current == .comma {
                            advance()
                            continue
                        }
                        break
                    }
                }
                guard current == .rparen else { return nil }
                advance()
            } else {
                // Allow parenthesis-free unary call like `sqrt 16` or `abs -5`.
                guard let arg = parseUnary() else { return nil }
                args.append(arg)
            }
            return evaluateFunction(name: name, args: args)
        }

        private func evaluateFunction(name: String, args: [ScratchpadValue]) -> ScratchpadValue? {
            guard !args.isEmpty else { return nil }
            let nums = args.compactMap(\.numericValue)
            guard nums.count == args.count else { return nil }
            let first = nums[0]
            let firstUnit = args[0].unit

            func angleRad(_ idx: Int) -> Double {
                let v = nums[idx]
                if let u = args[idx].unit, u.category == .angle {
                    return v * u.toBase
                }
                return v
            }

            switch name {
            case "sqrt": return first >= 0 ? .scalar(sqrt(first)) : nil
            case "cbrt": return .scalar(cbrt(first))
            case "abs": return .number(abs(first), unit: firstUnit, isPercent: false, display: .standard)
            case "round":
                if nums.count == 2 {
                    let factor = pow(10.0, nums[1].rounded())
                    return .number((first * factor).rounded() / factor, unit: firstUnit, isPercent: false, display: .standard)
                }
                return .number(first.rounded(), unit: firstUnit, isPercent: false, display: .standard)
            case "floor": return .number(floor(first), unit: firstUnit, isPercent: false, display: .standard)
            case "ceil": return .number(ceil(first), unit: firstUnit, isPercent: false, display: .standard)
            case "sin": return .scalar(sin(angleRad(0)))
            case "cos": return .scalar(cos(angleRad(0)))
            case "tan": return .scalar(tan(angleRad(0)))
            case "asin": return (-1...1).contains(first) ? .scalar(asin(first)) : nil
            case "acos": return (-1...1).contains(first) ? .scalar(acos(first)) : nil
            case "atan": return .scalar(atan(first))
            case "sinh": return .scalar(sinh(first))
            case "cosh": return .scalar(cosh(first))
            case "tanh": return .scalar(tanh(first))
            case "ln": return first > 0 ? .scalar(log(first)) : nil
            case "log", "log10": return first > 0 ? .scalar(log10(first)) : nil
            case "log2": return first > 0 ? .scalar(log2(first)) : nil
            case "exp": return .scalar(exp(first))
            case "pow":
                guard nums.count == 2 else { return nil }
                let res = pow(nums[0], nums[1])
                return res.isFinite ? .scalar(res) : nil
            case "fact":
                guard first >= 0, first <= 170, first.rounded() == first else { return nil }
                return .scalar(factorial(Int(first)))
            case "min":
                guard let m = nums.min() else { return nil }
                return .number(m, unit: firstUnit, isPercent: false, display: .standard)
            case "max":
                guard let m = nums.max() else { return nil }
                return .number(m, unit: firstUnit, isPercent: false, display: .standard)
            case "mod":
                guard nums.count == 2, nums[1] != 0 else { return nil }
                return .scalar(nums[0].truncatingRemainder(dividingBy: nums[1]))
            case "sum":
                let total = nums.reduce(0, +)
                return .number(total, unit: firstUnit, isPercent: false, display: .standard)
            case "avg", "average":
                let total = nums.reduce(0, +)
                return .number(total / Double(nums.count), unit: firstUnit, isPercent: false, display: .standard)
            case "fromunix":
                let date = Date(timeIntervalSince1970: first)
                return .date(date, timeZone: context.config.timeZone, showDate: true, showTime: true)
            default:
                return nil
            }
        }

        // MARK: - Block Aggregates

        private func aggregateBlock(average: Bool) -> ScratchpadValue? {
            let numericBlock = context.blockValues.compactMap { val -> (Double, ScratchpadUnit?)? in
                guard case .number(let n, let u, false, _) = val else { return nil }
                return (n, u)
            }
            guard !numericBlock.isEmpty else { return nil }
            let targetUnit = numericBlock.first(where: { $0.1 != nil })?.1
            var sum = 0.0
            var count = 0
            for (val, unit) in numericBlock {
                if let targetUnit, let unit {
                    guard let converted = ScratchpadUnitCatalog.convert(
                        val, from: unit, to: targetUnit, css: context.css, rates: context.config.rates)
                    else { continue }
                    sum += converted
                    count += 1
                } else {
                    sum += val
                    count += 1
                }
            }
            guard count > 0 else { return nil }
            let result = average ? sum / Double(count) : sum
            return .number(result, unit: targetUnit, isPercent: false, display: .standard)
        }

        // MARK: - Arithmetic Helpers

        private func combineAddSub(
            _ lhs: ScratchpadValue, _ rhs: ScratchpadValue, isAdd: Bool
        ) -> ScratchpadValue? {
            guard case .number(let lv, let lu, let lp, _) = lhs,
                case .number(let rv, let ru, let rp, _) = rhs
            else { return nil }

            // Full Numi percentage addition/subtraction: `150 + 20% = 180`, `price + tax`!
            if !lp && rp {
                let factor = isAdd ? (1.0 + rv / 100.0) : (1.0 - rv / 100.0)
                return .number(lv * factor, unit: lu, isPercent: false, display: .standard)
            }
            if lp && rp {
                return .percent(isAdd ? lv + rv : lv - rv)
            }

            if let lu, let ru {
                guard let convertedRHS = ScratchpadUnitCatalog.convert(
                    rv, from: ru, to: lu, css: context.css, rates: context.config.rates)
                else { return nil }
                return .quantity(isAdd ? lv + convertedRHS : lv - convertedRHS, unit: lu)
            }
            let unit = lu ?? ru
            return .number(isAdd ? lv + rv : lv - rv, unit: unit, isPercent: false, display: .standard)
        }

        private func combineMul(_ lhs: ScratchpadValue, _ rhs: ScratchpadValue) -> ScratchpadValue? {
            guard case .number(let lv, let lu, let lp, _) = lhs,
                case .number(let rv, let ru, let rp, _) = rhs
            else { return nil }

            if lp && !rp {
                return .number((lv / 100.0) * rv, unit: ru, isPercent: false, display: .standard)
            }
            if !lp && rp {
                return .number(lv * (rv / 100.0), unit: lu, isPercent: false, display: .standard)
            }
            if lp && rp {
                return .percent((lv / 100.0) * rv)
            }
            if let lu, let ru {
                if let (combined, unit) = ScratchpadUnitCatalog.combineMultiply(lv, lu, rv, ru) {
                    return .quantity(combined, unit: unit)
                }
                if ScratchpadUnitCatalog.areCompatible(lu, ru),
                    let converted = ScratchpadUnitCatalog.convert(
                        rv, from: ru, to: lu, css: context.css, rates: context.config.rates)
                {
                    return .quantity(lv * converted, unit: lu)
                }
                return nil
            }
            return .number(lv * rv, unit: lu ?? ru, isPercent: false, display: .standard)
        }

        private func combineOf(_ lhs: ScratchpadValue, _ rhs: ScratchpadValue) -> ScratchpadValue? {
            guard case .number(let lv, _, let lp, _) = lhs,
                case .number(let rv, let ru, _, _) = rhs
            else { return nil }
            let multiplier = lp ? (lv / 100.0) : lv
            return .number(multiplier * rv, unit: ru, isPercent: false, display: .standard)
        }

        private func combineDiv(_ lhs: ScratchpadValue, _ rhs: ScratchpadValue) -> ScratchpadValue? {
            guard case .number(let lv, let lu, let lp, _) = lhs,
                case .number(let rv, let ru, let rp, _) = rhs,
                rv != 0
            else { return nil }

            if !lp && rp {
                return .number(lv / (rv / 100.0), unit: lu, isPercent: false, display: .standard)
            }
            if let lu, let ru {
                if let (combined, unit) = ScratchpadUnitCatalog.combineDivide(
                    lv, lu, rv, ru, css: context.css, rates: context.config.rates)
                {
                    return .number(combined, unit: unit, isPercent: false, display: .standard)
                }
                return nil
            }
            return .number(lv / rv, unit: lu, isPercent: false, display: .standard)
        }

        // MARK: - Prose Skipping & Lookup Helpers

        /// Skips leading prose, keeping undefined identifiers before arithmetic operators.
        private mutating func skipLeadingProse() {
            while case .ident(let word) = current, isSkippableProseWord(word) {
                if pos + 1 < tokens.count {
                    switch tokens[pos + 1] {
                    case .plus, .minus, .star, .slash, .caret, .bitAnd, .bitOr, .shl, .shr:
                        return
                    default:
                        break
                    }
                }
                skippedProseCount += 1
                advance()
            }
        }

        /// Skips prose words between a value and an operator (e.g. `3 coffees at $4.50`).
        private mutating func skipNoiseWordsBeforeOperator() {
            var lookahead = pos
            while lookahead < tokens.count, case .ident(let word) = tokens[lookahead],
                isSkippableProseWord(word)
            {
                lookahead += 1
            }
            if lookahead > pos, lookahead < tokens.count {
                switch tokens[lookahead] {
                case .plus, .minus, .star, .slash:
                    skippedProseCount += (lookahead - pos)
                    pos = lookahead
                default:
                    break
                }
            }
        }

        private mutating func skipProseBeforePrimary() {
            while case .ident(let word) = current, isSkippableProseWord(word) {
                skippedProseCount += 1
                advance()
            }
        }

        /// Skips trailing prose words after an expression (`+ 15% tip`, `- 10% discount`).
        private mutating func skipTrailingProse() {
            while case .ident(let word) = current, isSkippableProseWord(word) {
                skippedProseCount += 1
                advance()
            }
        }

        private func isSkippableProseWord(_ word: String) -> Bool {
            let lower = word.lowercased()
            if context.variables[word] != nil || context.variables[lower] != nil { return false }
            if isFunctionName(lower) || isReservedOperatorWord(lower) { return false }
            if ["prev", "sum", "total", "avg", "average", "pi", "π", "tau", "τ", "phi", "φ"].contains(lower) {
                return false
            }
            if word == "e" { return false }
            if wordMagnitudeMultiplier(lower) != nil { return false }
            if ScratchpadUnitCatalog.resolve(
                word, defaultCurrency: context.config.defaultCurrency, rates: context.config.rates) != nil
            {
                return false
            }
            return true
        }

        private func resolveUnitAvoidingVariable(_ word: String) -> ScratchpadUnit? {
            let lower = word.lowercased()
            if context.variables[word] != nil || context.variables[lower] != nil { return nil }
            return ScratchpadUnitCatalog.resolve(
                word, defaultCurrency: context.config.defaultCurrency, rates: context.config.rates)
        }

        private func isReservedOperatorWord(_ lower: String) -> Bool {
            ["of", "off", "on", "mod", "modulo", "xor", "to", "as"].contains(lower)
        }

        private func isFunctionName(_ lower: String) -> Bool {
            [
                "sqrt", "cbrt", "abs", "round", "floor", "ceil",
                "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh",
                "ln", "log", "log10", "log2", "exp", "pow", "fact", "min", "max", "mod",
                "sum", "avg", "average", "fromunix"
            ].contains(lower)
        }

        private func mathConstant(_ word: String) -> Double? {
            switch word.lowercased() {
            case "pi", "π": .pi
            case "tau", "τ": 2 * .pi
            case "phi", "φ": (1 + sqrt(5)) / 2
            case "e": M_E
            default: nil
            }
        }

        private func wordMagnitudeMultiplier(_ lower: String) -> Double? {
            switch lower {
            case "hundred": 100
            case "thousand": 1_000
            case "million", "mil": 1_000_000
            case "billion", "bn": 1_000_000_000
            case "trillion", "tn": 1_000_000_000_000
            default: nil
            }
        }

        private func factorial(_ n: Int) -> Double {
            guard n > 1 else { return 1 }
            var result = 1.0
            for k in 2...n { result *= Double(k) }
            return result
        }
    }
}
