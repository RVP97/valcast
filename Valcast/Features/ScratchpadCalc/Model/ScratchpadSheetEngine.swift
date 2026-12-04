import Foundation

enum ScratchpadLineKind: Equatable, Sendable {
    case blank
    case heading
    case comment
    case expression
    case prose
}

struct ScratchpadLineResult: Equatable, Sendable {
    let lineIndex: Int
    let kind: ScratchpadLineKind
    let value: ScratchpadValue?
    let formatted: String?
    let copyValue: String?
    let assignedVariable: String?
    let spans: [ScratchpadSyntaxSpan]

    var colorSwatch: ScratchpadColor? { value?.colorValue }
}

struct ScratchpadSheetResult: Equatable, Sendable {
    let lines: [ScratchpadLineResult]
    let variableCount: Int

    static let empty = ScratchpadSheetResult(lines: [], variableCount: 0)
}

enum ScratchpadSheetEngine {
    static func evaluate(text: String, config: ScratchpadCalcConfig) -> ScratchpadSheetResult {
        let rawLines = splitLines(text)
        var results: [ScratchpadLineResult] = []
        results.reserveCapacity(rawLines.count)

        var context = ScratchpadEvalContext(
            config: config,
            css: ScratchpadCSSContext(
                baseFontSizePx: config.baseFontSizePx, screenPPI: config.screenPPI),
            variables: [:],
            previousValue: nil,
            blockValues: []
        )
        var definedVarNames: Set<String> = []

        for (index, rawLine) in rawLines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                context.blockValues.removeAll(keepingCapacity: true)
                results.append(
                    ScratchpadLineResult(
                        lineIndex: index, kind: .blank, value: nil, formatted: nil,
                        copyValue: nil, assignedVariable: nil, spans: []))
                continue
            }

            if trimmed.hasPrefix("#") && !ScratchpadLexer.isHexColorPrefix(trimmed) {
                context.blockValues.removeAll(keepingCapacity: true)
                let spans = ScratchpadLexer.highlightLine(
                    rawLine, knownVariables: definedVarNames, assignedVariable: nil,
                    defaultCurrency: config.defaultCurrency, rates: config.rates)
                results.append(
                    ScratchpadLineResult(
                        lineIndex: index, kind: .heading, value: nil, formatted: nil,
                        copyValue: nil, assignedVariable: nil, spans: spans))
                continue
            }

            if trimmed.hasPrefix("//") || trimmed.hasPrefix("--") {
                let spans = ScratchpadLexer.highlightLine(
                    rawLine, knownVariables: definedVarNames, assignedVariable: nil,
                    defaultCurrency: config.defaultCurrency, rates: config.rates)
                results.append(
                    ScratchpadLineResult(
                        lineIndex: index, kind: .comment, value: nil, formatted: nil,
                        copyValue: nil, assignedVariable: nil, spans: spans))
                continue
            }

            let assignment = parseAssignment(trimmed)
            let exprToEval = assignment?.rhs ?? trimmed

            // Snapshot context before assignment so undefined self-references evaluate to nil.
            let evalContext = context
            let value = ScratchpadExpressionEvaluator.evaluate(exprToEval, context: evalContext)

            var assignedVar: String?
            if let value {
                if let assignment {
                    assignedVar = assignment.name
                    applyVariableAssignment(
                        name: assignment.name, value: value, context: &context,
                        definedNames: &definedVarNames)
                }
                context.previousValue = value
                // Exclude lines that are purely `sum` / `total` / `avg` from compounding the block.
                if !isStandaloneAggregate(exprToEval, variables: evalContext.variables) {
                    context.blockValues.append(value)
                }
            }

            let spans = ScratchpadLexer.highlightLine(
                rawLine, knownVariables: definedVarNames, assignedVariable: assignedVar,
                defaultCurrency: config.defaultCurrency, rates: config.rates)

            let formatted = value.map { ScratchpadFormatter.format($0, config: config) }
            let copyVal = value.map { ScratchpadFormatter.copyString($0, config: config) }

            results.append(
                ScratchpadLineResult(
                    lineIndex: index,
                    kind: value != nil ? .expression : .prose,
                    value: value,
                    formatted: formatted,
                    copyValue: copyVal,
                    assignedVariable: assignedVar,
                    spans: spans))
        }

        return ScratchpadSheetResult(lines: results, variableCount: definedVarNames.count)
    }

    static func sheetTotal(
        text: String, result: ScratchpadSheetResult, config: ScratchpadCalcConfig
    ) -> ScratchpadValue? {
        let rawLines = splitLines(text)
        let css = ScratchpadCSSContext(
            baseFontSizePx: config.baseFontSizePx, screenPPI: config.screenPPI)
        var numericEntries: [(Double, ScratchpadUnit?)] = []
        for line in result.lines {
            guard case .number(let amount, let unit, false, _) = line.value else { continue }
            if line.lineIndex < rawLines.count {
                let trimmed = rawLines[line.lineIndex].trimmingCharacters(in: .whitespaces)
                if line.assignedVariable == nil && isStandaloneAggregate(trimmed, variables: [:]) {
                    continue
                }
            }
            numericEntries.append((amount, unit))
        }
        guard !numericEntries.isEmpty else { return nil }
        let targetUnit = numericEntries.first(where: { $0.1 != nil })?.1
        var sum = 0.0
        var count = 0
        for (amount, unit) in numericEntries {
            if let targetUnit, let unit {
                guard let converted = ScratchpadUnitCatalog.convert(
                    amount, from: unit, to: targetUnit, css: css, rates: config.rates)
                else { continue }
                sum += converted
                count += 1
            } else if targetUnit == nil || unit == nil {
                sum += amount
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return .number(sum, unit: targetUnit, isPercent: false, display: .standard)
    }

    static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var start = text.startIndex
        var idx = start
        while idx < text.endIndex {
            if text[idx] == "\n" {
                lines.append(String(text[start..<idx]))
                idx = text.index(after: idx)
                start = idx
            } else if text[idx] == "\r" {
                lines.append(String(text[start..<idx]))
                idx = text.index(after: idx)
                if idx < text.endIndex && text[idx] == "\n" {
                    idx = text.index(after: idx)
                }
                start = idx
            } else {
                idx = text.index(after: idx)
            }
        }
        lines.append(String(text[start..<text.endIndex]))
        return lines
    }

    static func exportPlainText(text: String, result: ScratchpadSheetResult) -> String {
        let rawLines = splitLines(text)
        var output: [String] = []
        output.reserveCapacity(rawLines.count)
        for (i, line) in rawLines.enumerated() {
            if i < result.lines.count, let formatted = result.lines[i].formatted {
                output.append("\(line)  =  \(formatted)")
            } else {
                output.append(line)
            }
        }
        return output.joined(separator: "\n")
    }

    static func exportMarkdown(title: String, text: String, result: ScratchpadSheetResult) -> String {
        let rawLines = splitLines(text)
        var output: [String] = ["# \(title)", ""]
        for (i, line) in rawLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                output.append("")
            } else if i < result.lines.count, result.lines[i].kind == .heading {
                output.append("#\(trimmed)")
            } else if i < result.lines.count, let formatted = result.lines[i].formatted {
                output.append("- `\(trimmed)` → **\(formatted)**")
            } else {
                output.append(line)
            }
        }
        return output.joined(separator: "\n")
    }

    private struct Assignment {
        let name: String
        let rhs: String
    }

    private static func parseAssignment(_ trimmed: String) -> Assignment? {
        let code = ScratchpadExpressionEvaluator.stripInlineComment(trimmed)
        guard let eqIdx = code.firstIndex(of: "=") else { return nil }
        // Ignore `==`, `!=`, `<=`, `>=`.
        let nextIdx = code.index(after: eqIdx)
        if nextIdx < code.endIndex && code[nextIdx] == "=" { return nil }
        if eqIdx > code.startIndex {
            let prev = code[code.index(before: eqIdx)]
            if prev == "!" || prev == "<" || prev == ">" || prev == "=" { return nil }
        }
        let lhs = code[..<eqIdx].trimmingCharacters(in: .whitespaces)
        let rhs = code[nextIdx...].trimmingCharacters(in: .whitespaces)
        guard !lhs.isEmpty, !rhs.isEmpty, isValidVariableName(lhs) else { return nil }
        return Assignment(name: lhs, rhs: rhs)
    }

    private static func isValidVariableName(_ name: String) -> Bool {
        guard let first = name.first else { return false }
        guard first.isLetter || first == "_" || first == "$" else { return false }
        return name.dropFirst().allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }
    }

    private static func applyVariableAssignment(
        name: String,
        value: ScratchpadValue,
        context: inout ScratchpadEvalContext,
        definedNames: inout Set<String>
    ) {
        let lower = name.lowercased()
        // Numi-compatible live CSS context overrides: `em = 20px` and `ppi = 326`.
        if lower == "em", let num = value.numericValue, num > 0 {
            if let unit = value.unit, unit.category == .css || unit.category == .length {
                if let pxUnit = ScratchpadUnitCatalog.byID["px"],
                    let pxVal = ScratchpadUnitCatalog.convert(
                        num, from: unit, to: pxUnit, css: context.css, rates: context.config.rates)
                {
                    context.css.baseFontSizePx = max(1, pxVal)
                }
            } else {
                context.css.baseFontSizePx = max(1, num)
            }
        } else if lower == "ppi", let num = value.numericValue, num > 0 {
            context.css.screenPPI = max(1, num)
        }
        context.variables[name] = value
        context.variables[lower] = value
        definedNames.insert(name)
    }

    private static func isStandaloneAggregate(
        _ expr: String, variables: [String: ScratchpadValue]
    ) -> Bool {
        let lower = expr.trimmingCharacters(in: .whitespaces).lowercased()
        if variables[lower] != nil { return false }
        return lower == "sum" || lower == "total" || lower == "avg" || lower == "average"
            || lower.hasPrefix("sum ") || lower.hasPrefix("total ")
            || lower.hasPrefix("avg ") || lower.hasPrefix("average ")
    }
}
