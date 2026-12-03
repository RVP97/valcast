import Foundation

enum SyntaxTokenKind: Hashable, Sendable {
    case plain
    case keyword
    case type
    case string
    case number
    case comment
    case preprocessor
    case attribute
    case property
    case operatorToken
    case diffAdded
    case diffRemoved
    case diffHunk
    case diffMeta
    case logTimestamp
    case logError
    case logWarn
    case logInfo
}

struct SyntaxTokenRun: Equatable, Sendable {
    /// UTF-16 offset and length inside the line text so SwiftUI and AppKit slices are O(1).
    let location: Int
    let length: Int
    let kind: SyntaxTokenKind
}

struct HighlightedCodeLine: Identifiable, Equatable, Sendable {
    let number: Int
    let text: String
    let runs: [SyntaxTokenRun]

    var id: Int { number }
}

struct CodeSearchMatch: Equatable, Sendable {
    let lineIndex: Int
    let location: Int
    let length: Int
}

struct HighlightedCodeDocument: Equatable, Sendable {
    let language: CodeLanguage
    let lines: [HighlightedCodeLine]
    let characterCount: Int
    let isTruncated: Bool
    let totalByteCount: Int64
}

/// Fast single-pass tokenizer supporting 35+ languages with zero external dependencies.
enum CodeSyntaxHighlighter {
    static func highlight(
        _ source: String,
        language: CodeLanguage,
        isTruncated: Bool = false,
        totalByteCount: Int64 = 0
    ) -> HighlightedCodeDocument {
        let rawLines = splitLines(source)
        var inBlockComment = false
        let spec = LanguageLexSpec.spec(for: language)
        var lines: [HighlightedCodeLine] = []
        lines.reserveCapacity(rawLines.count)

        for (index, line) in rawLines.enumerated() {
            let runs: [SyntaxTokenRun]
            switch language {
            case .diff:
                runs = lexDiffLine(line)
            case .log:
                runs = lexLogLine(line)
            case .html, .xml:
                runs = lexMarkupLine(line, inBlockComment: &inBlockComment)
            case .ini:
                runs = lexIniLine(line)
            case .plainText:
                runs = line.isEmpty ? [] : [SyntaxTokenRun(location: 0, length: line.utf16.count, kind: .plain)]
            default:
                runs = lexCodeLine(line, spec: spec, inBlockComment: &inBlockComment)
            }
            lines.append(HighlightedCodeLine(number: index + 1, text: line, runs: runs))
        }

        return HighlightedCodeDocument(
            language: language,
            lines: lines,
            characterCount: source.count,
            isTruncated: isTruncated,
            totalByteCount: totalByteCount > 0 ? totalByteCount : Int64(source.utf8.count)
        )
    }

    static func findMatches(
        in lines: [HighlightedCodeLine],
        query: String,
        caseSensitive: Bool = false
    ) -> [CodeSearchMatch] {
        guard !query.isEmpty else { return [] }
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        var matches: [CodeSearchMatch] = []
        for (lineIndex, line) in lines.enumerated() {
            let ns = line.text as NSString
            var searchRange = NSRange(location: 0, length: ns.length)
            while searchRange.location < ns.length {
                let found = ns.range(of: query, options: options, range: searchRange)
                if found.location == NSNotFound || found.length == 0 { break }
                matches.append(
                    CodeSearchMatch(lineIndex: lineIndex, location: found.location, length: found.length))
                let next = found.location + found.length
                searchRange = NSRange(location: next, length: ns.length - next)
            }
        }
        return matches
    }

    private static func splitLines(_ source: String) -> [String] {
        guard !source.isEmpty else { return [""] }
        var result: [String] = []
        var lineStart = source.startIndex
        var index = source.startIndex
        while index < source.endIndex {
            let ch = source[index]
            if ch == "\n" || ch == "\r\n" || ch == "\r" {
                result.append(String(source[lineStart..<index]))
                index = source.index(after: index)
                lineStart = index
            } else {
                index = source.index(after: index)
            }
        }
        result.append(String(source[lineStart..<source.endIndex]))
        return result
    }

    private static func lexDiffLine(_ line: String) -> [SyntaxTokenRun] {
        let len = line.utf16.count
        guard len > 0 else { return [] }
        if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("diff ")
            || line.hasPrefix("index ")
        {
            return [SyntaxTokenRun(location: 0, length: len, kind: .diffMeta)]
        }
        if line.hasPrefix("@@") {
            return [SyntaxTokenRun(location: 0, length: len, kind: .diffHunk)]
        }
        if line.hasPrefix("+") {
            return [SyntaxTokenRun(location: 0, length: len, kind: .diffAdded)]
        }
        if line.hasPrefix("-") {
            return [SyntaxTokenRun(location: 0, length: len, kind: .diffRemoved)]
        }
        return [SyntaxTokenRun(location: 0, length: len, kind: .plain)]
    }

    private static func lexLogLine(_ line: String) -> [SyntaxTokenRun] {
        let units = Array(line.utf16)
        let count = units.count
        guard count > 0 else { return [] }
        var runs: [SyntaxTokenRun] = []
        var pos = 0

        if let tsEnd = matchLogTimestampPrefix(units) {
            runs.append(SyntaxTokenRun(location: 0, length: tsEnd, kind: .logTimestamp))
            pos = tsEnd
        }

        let upper = line.uppercased()
        let severity: SyntaxTokenKind?
        if upper.contains("ERROR") || upper.contains("FATAL") || upper.contains("CRITICAL")
            || upper.contains("PANIC") || upper.contains("EXCEPTION")
        {
            severity = .logError
        } else if upper.contains("WARN") {
            severity = .logWarn
        } else if upper.contains("INFO") {
            severity = .logInfo
        } else {
            severity = nil
        }

        if pos < count {
            runs.append(SyntaxTokenRun(location: pos, length: count - pos, kind: severity ?? .plain))
        }
        return runs
    }

    private static func matchLogTimestampPrefix(_ units: [UInt16]) -> Int? {
        guard units.count >= 10 else { return nil }
        let isDigit: (UInt16) -> Bool = { $0 >= 48 && $0 <= 57 }
        guard isDigit(units[0]), isDigit(units[1]), isDigit(units[2]), isDigit(units[3]),
              units[4] == 45, isDigit(units[5]), isDigit(units[6]), units[7] == 45
        else { return nil }
        var end = 10
        while end < units.count {
            let ch = units[end]
            if isDigit(ch) || ch == 84 || ch == 58 || ch == 46 || ch == 44 || ch == 90
                || ch == 43 || ch == 45 || ch == 32
            {
                if ch == 32 && end > 12 { break }
                end += 1
            } else {
                break
            }
        }
        return end
    }

    private static func lexIniLine(_ line: String) -> [SyntaxTokenRun] {
        let units = Array(line.utf16)
        let count = units.count
        guard count > 0 else { return [] }
        var pos = 0
        while pos < count && (units[pos] == 32 || units[pos] == 9) { pos += 1 }
        guard pos < count else { return [SyntaxTokenRun(location: 0, length: count, kind: .plain)] }
        if units[pos] == 35 || units[pos] == 59 {
            return [SyntaxTokenRun(location: 0, length: count, kind: .comment)]
        }
        if units[pos] == 91 {
            return [SyntaxTokenRun(location: 0, length: count, kind: .keyword)]
        }
        if let eq = units[pos...].firstIndex(of: 61) {
            var runs: [SyntaxTokenRun] = []
            if pos > 0 { runs.append(SyntaxTokenRun(location: 0, length: pos, kind: .plain)) }
            runs.append(SyntaxTokenRun(location: pos, length: eq - pos, kind: .property))
            runs.append(SyntaxTokenRun(location: eq, length: 1, kind: .operatorToken))
            if eq + 1 < count {
                runs.append(SyntaxTokenRun(location: eq + 1, length: count - eq - 1, kind: .string))
            }
            return runs
        }
        return [SyntaxTokenRun(location: 0, length: count, kind: .plain)]
    }

    private static func lexMarkupLine(
        _ line: String,
        inBlockComment: inout Bool
    ) -> [SyntaxTokenRun] {
        let units = Array(line.utf16)
        let count = units.count
        guard count > 0 else { return [] }
        var runs: [SyntaxTokenRun] = []
        var pos = 0

        func emit(_ start: Int, _ end: Int, _ kind: SyntaxTokenKind) {
            guard end > start else { return }
            if let last = runs.last, last.kind == kind, last.location + last.length == start {
                runs[runs.count - 1] = SyntaxTokenRun(
                    location: last.location, length: last.length + (end - start), kind: kind)
            } else {
                runs.append(SyntaxTokenRun(location: start, length: end - start, kind: kind))
            }
        }

        while pos < count {
            if inBlockComment {
                let start = pos
                var closed = false
                while pos < count {
                    if pos + 2 < count, units[pos] == 45, units[pos + 1] == 45, units[pos + 2] == 62 {
                        pos += 3
                        inBlockComment = false
                        closed = true
                        break
                    }
                    pos += 1
                }
                emit(start, pos, .comment)
                if !closed { break }
                continue
            }

            if pos + 3 < count, units[pos] == 60, units[pos + 1] == 33,
               units[pos + 2] == 45, units[pos + 3] == 45
            {
                inBlockComment = true
                let start = pos
                pos += 4
                while pos < count {
                    if pos + 2 < count, units[pos] == 45, units[pos + 1] == 45, units[pos + 2] == 62 {
                        pos += 3
                        inBlockComment = false
                        break
                    }
                    pos += 1
                }
                emit(start, pos, .comment)
                continue
            }

            if units[pos] == 60 {
                let tagStart = pos
                pos += 1
                if pos < count && (units[pos] == 47 || units[pos] == 63 || units[pos] == 33) {
                    pos += 1
                }
                let nameStart = pos
                while pos < count && isTagNameChar(units[pos]) { pos += 1 }
                emit(tagStart, nameStart, .operatorToken)
                emit(nameStart, pos, .keyword)
                while pos < count && units[pos] != 62 {
                    if units[pos] == 34 || units[pos] == 39 {
                        let quote = units[pos]
                        let strStart = pos
                        pos += 1
                        while pos < count && units[pos] != quote { pos += 1 }
                        if pos < count { pos += 1 }
                        emit(strStart, pos, .string)
                    } else if isIdentStart(units[pos]) {
                        let attrStart = pos
                        while pos < count && isTagNameChar(units[pos]) { pos += 1 }
                        emit(attrStart, pos, .attribute)
                    } else {
                        emit(pos, pos + 1, .operatorToken)
                        pos += 1
                    }
                }
                if pos < count && units[pos] == 62 {
                    emit(pos, pos + 1, .operatorToken)
                    pos += 1
                }
                continue
            }

            let plainStart = pos
            while pos < count && units[pos] != 60 { pos += 1 }
            emit(plainStart, pos, .plain)
        }
        return runs
    }

    private static func lexCodeLine(
        _ line: String,
        spec: LanguageLexSpec,
        inBlockComment: inout Bool
    ) -> [SyntaxTokenRun] {
        let units = Array(line.utf16)
        let count = units.count
        guard count > 0 else { return [] }
        var runs: [SyntaxTokenRun] = []
        var pos = 0

        func emit(_ start: Int, _ end: Int, _ kind: SyntaxTokenKind) {
            guard end > start else { return }
            if let last = runs.last, last.kind == kind, last.location + last.length == start {
                runs[runs.count - 1] = SyntaxTokenRun(
                    location: last.location, length: last.length + (end - start), kind: kind)
            } else {
                runs.append(SyntaxTokenRun(location: start, length: end - start, kind: kind))
            }
        }

        while pos < count {
            if inBlockComment {
                let start = pos
                while pos < count {
                    if matchesToken(units, at: pos, token: spec.blockCommentClose) {
                        pos += spec.blockCommentClose.count
                        inBlockComment = false
                        break
                    }
                    pos += 1
                }
                emit(start, pos, .comment)
                continue
            }

            let ch = units[pos]

            if !spec.blockCommentOpen.isEmpty && matchesToken(units, at: pos, token: spec.blockCommentOpen) {
                let start = pos
                pos += spec.blockCommentOpen.count
                inBlockComment = true
                while pos < count {
                    if matchesToken(units, at: pos, token: spec.blockCommentClose) {
                        pos += spec.blockCommentClose.count
                        inBlockComment = false
                        break
                    }
                    pos += 1
                }
                emit(start, pos, .comment)
                continue
            }

            if !spec.lineComment.isEmpty && matchesToken(units, at: pos, token: spec.lineComment) {
                emit(pos, count, .comment)
                break
            }
            if !spec.altLineComment.isEmpty && matchesToken(units, at: pos, token: spec.altLineComment) {
                emit(pos, count, .comment)
                break
            }

            if ch == 34 || ch == 39 || (spec.supportsBacktickStrings && ch == 96) {
                let start = pos
                let quote = ch
                pos += 1
                while pos < count {
                    if units[pos] == 92 && pos + 1 < count {
                        pos += 2
                        continue
                    }
                    if units[pos] == quote {
                        pos += 1
                        break
                    }
                    pos += 1
                }
                if spec.jsonKeysAsProperty && quote == 34 {
                    var look = pos
                    while look < count && (units[look] == 32 || units[look] == 9) { look += 1 }
                    emit(start, pos, look < count && units[look] == 58 ? .property : .string)
                } else {
                    emit(start, pos, .string)
                }
                continue
            }

            if ch == 64 && spec.supportsAtAttributes {
                let start = pos
                pos += 1
                while pos < count && isIdentContinue(units[pos]) { pos += 1 }
                emit(start, pos, .attribute)
                continue
            }

            if ch == 35 && spec.supportsHashPreprocessor {
                let start = pos
                pos += 1
                while pos < count && isIdentContinue(units[pos]) { pos += 1 }
                emit(start, pos, .preprocessor)
                continue
            }

            if isDigit(ch) || (ch == 46 && pos + 1 < count && isDigit(units[pos + 1])) {
                let start = pos
                pos += 1
                while pos < count && isNumberBody(units[pos]) { pos += 1 }
                emit(start, pos, .number)
                continue
            }

            if isIdentStart(ch) {
                let start = pos
                pos += 1
                while pos < count && isIdentContinue(units[pos]) { pos += 1 }
                let word = String(utf16CodeUnits: Array(units[start..<pos]), count: pos - start)
                let lookup = spec.caseInsensitiveKeywords ? word.lowercased() : word
                if spec.keywords.contains(lookup) {
                    emit(start, pos, .keyword)
                } else if spec.types.contains(lookup)
                    || (spec.uppercaseIdentifiersAreTypes && isUpperCamelType(word))
                {
                    emit(start, pos, .type)
                } else if spec.yamlLikeKeys {
                    var look = pos
                    while look < count && (units[look] == 32 || units[look] == 9) { look += 1 }
                    emit(start, pos, look < count && units[look] == 58 ? .property : .plain)
                } else {
                    emit(start, pos, .plain)
                }
                continue
            }

            let start = pos
            pos += 1
            emit(start, pos, .plain)
        }
        return runs
    }

    private static func matchesToken(_ units: [UInt16], at index: Int, token: [UInt16]) -> Bool {
        guard !token.isEmpty, index + token.count <= units.count else { return false }
        for offset in 0..<token.count where units[index + offset] != token[offset] {
            return false
        }
        return true
    }

    private static func isDigit(_ ch: UInt16) -> Bool { ch >= 48 && ch <= 57 }

    private static func isNumberBody(_ ch: UInt16) -> Bool {
        isDigit(ch) || ch == 46 || ch == 95
            || (ch >= 65 && ch <= 70) || (ch >= 97 && ch <= 102)
            || ch == 120 || ch == 88 || ch == 98 || ch == 111
            || ch == 101 || ch == 69 || ch == 117 || ch == 102
    }

    private static func isIdentStart(_ ch: UInt16) -> Bool {
        (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95 || ch == 36
    }

    private static func isIdentContinue(_ ch: UInt16) -> Bool {
        isIdentStart(ch) || isDigit(ch)
    }

    private static func isTagNameChar(_ ch: UInt16) -> Bool {
        isIdentContinue(ch) || ch == 45 || ch == 58 || ch == 46
    }

    private static func isUpperCamelType(_ word: String) -> Bool {
        guard let first = word.first, first.isUppercase, word.count >= 2 else { return false }
        return word.contains(where: \.isLowercase)
    }
}

private struct LanguageLexSpec: Sendable {
    let keywords: Set<String>
    let types: Set<String>
    let lineComment: [UInt16]
    let altLineComment: [UInt16]
    let blockCommentOpen: [UInt16]
    let blockCommentClose: [UInt16]
    let supportsBacktickStrings: Bool
    let supportsAtAttributes: Bool
    let supportsHashPreprocessor: Bool
    let caseInsensitiveKeywords: Bool
    let uppercaseIdentifiersAreTypes: Bool
    let jsonKeysAsProperty: Bool
    let yamlLikeKeys: Bool

    static func spec(for language: CodeLanguage) -> Self {
        let slashSlash: [UInt16] = [47, 47]
        let hash: [UInt16] = [35]
        let dashDash: [UInt16] = [45, 45]
        let slashStar: [UInt16] = [47, 42]
        let starSlash: [UInt16] = [42, 47]

        switch language {
        case .swift:
            return Self(
                keywords: [
                    "actor", "any", "as", "associatedtype", "async", "await", "borrowing", "break",
                    "case", "catch", "class", "consuming", "continue", "default", "defer", "deinit",
                    "do", "else", "enum", "extension", "fallthrough", "false", "fileprivate", "for",
                    "func", "guard", "if", "import", "in", "indirect", "infix", "init", "inout",
                    "internal", "is", "isolated", "lazy", "let", "macro", "mutating", "nil",
                    "nonisolated", "nonmutating", "open", "operator", "optional", "override",
                    "package", "postfix", "prefix", "private", "protocol", "public", "repeat",
                    "required", "rethrows", "return", "self", "Self", "sending", "some", "static",
                    "struct", "subscript", "super", "switch", "throw", "throws", "true", "try",
                    "typealias", "unowned", "var", "weak", "where", "while"
                ],
                types: [
                    "Int", "Int64", "Int32", "UInt", "UInt8", "Double", "Float", "Bool", "String",
                    "Character", "Array", "Dictionary", "Set", "Optional", "Result", "Task", "URL",
                    "Data", "Date", "UUID", "Void", "Never", "Error", "Sendable", "Codable",
                    "Hashable", "Equatable", "Identifiable", "View"
                ],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: false,
                supportsAtAttributes: true, supportsHashPreprocessor: true,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: true,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .typescript, .javascript, .tsx, .jsx:
            return Self(
                keywords: [
                    "as", "async", "await", "break", "case", "catch", "class", "const", "continue",
                    "debugger", "declare", "default", "delete", "do", "else", "enum", "export",
                    "extends", "false", "finally", "for", "from", "function", "get", "if",
                    "implements", "import", "in", "infer", "instanceof", "interface", "is", "keyof",
                    "let", "module", "namespace", "new", "null", "of", "override", "package",
                    "private", "protected", "public", "readonly", "return", "satisfies", "set",
                    "static", "super", "switch", "this", "throw", "true", "try", "type", "typeof",
                    "undefined", "var", "void", "while", "with", "yield"
                ],
                types: [
                    "string", "number", "boolean", "unknown", "never", "any", "object", "symbol",
                    "bigint", "Promise", "Record", "Partial", "Required", "Readonly", "Array",
                    "Map", "Set", "Date", "RegExp", "Error"
                ],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: true,
                supportsAtAttributes: true, supportsHashPreprocessor: false,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: true,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .python:
            return Self(
                keywords: [
                    "False", "None", "True", "and", "as", "assert", "async", "await", "break",
                    "case", "class", "continue", "def", "del", "elif", "else", "except", "finally",
                    "for", "from", "global", "if", "import", "in", "is", "lambda", "match",
                    "nonlocal", "not", "or", "pass", "raise", "return", "self", "try", "while",
                    "with", "yield"
                ],
                types: [
                    "int", "float", "str", "bool", "bytes", "list", "dict", "set", "tuple",
                    "object", "type", "Any", "Optional", "Union", "Callable", "Sequence"
                ],
                lineComment: hash, altLineComment: [], blockCommentOpen: [], blockCommentClose: [],
                supportsBacktickStrings: false, supportsAtAttributes: true,
                supportsHashPreprocessor: false, caseInsensitiveKeywords: false,
                uppercaseIdentifiersAreTypes: true, jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .rust:
            return Self(
                keywords: [
                    "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else",
                    "enum", "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop",
                    "match", "mod", "move", "mut", "pub", "ref", "return", "self", "Self", "static",
                    "struct", "super", "trait", "true", "type", "unsafe", "use", "where", "while"
                ],
                types: [
                    "i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128",
                    "usize", "f32", "f64", "bool", "char", "str", "String", "Vec", "Option",
                    "Result", "Box", "Rc", "Arc", "HashMap", "HashSet"
                ],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: false,
                supportsAtAttributes: false, supportsHashPreprocessor: true,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: true,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .go:
            return Self(
                keywords: [
                    "break", "case", "chan", "const", "continue", "default", "defer", "else",
                    "fallthrough", "false", "for", "func", "go", "goto", "if", "import",
                    "interface", "map", "nil", "package", "range", "return", "select", "struct",
                    "switch", "true", "type", "var"
                ],
                types: [
                    "any", "bool", "byte", "comparable", "error", "float32", "float64", "int",
                    "int8", "int16", "int32", "int64", "rune", "string", "uint", "uint8", "uint16",
                    "uint32", "uint64", "uintptr"
                ],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: true,
                supportsAtAttributes: false, supportsHashPreprocessor: false,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: false,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .c, .cpp, .objc:
            return Self(
                keywords: [
                    "auto", "bool", "break", "case", "catch", "char", "class", "const", "constexpr",
                    "continue", "default", "delete", "do", "double", "else", "enum", "explicit",
                    "extern", "false", "float", "for", "friend", "goto", "if", "inline", "int",
                    "long", "mutable", "namespace", "new", "noexcept", "nullptr", "NULL", "YES",
                    "NO", "nil", "operator", "override", "private", "protected", "public", "return",
                    "self", "short", "signed", "sizeof", "static", "struct", "super", "switch",
                    "template", "this", "throw", "true", "try", "typedef", "typename", "union",
                    "unsigned", "using", "virtual", "void", "volatile", "while"
                ],
                types: [
                    "size_t", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int32_t", "int64_t",
                    "std", "string", "vector", "NSString", "NSArray", "NSDictionary", "NSObject",
                    "NSInteger", "BOOL", "CGFloat", "id", "instancetype"
                ],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: false,
                supportsAtAttributes: language == .objc, supportsHashPreprocessor: true,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: true,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .java, .kotlin, .dart:
            return Self(
                keywords: [
                    "abstract", "as", "assert", "async", "await", "break", "case", "catch", "class",
                    "companion", "const", "continue", "data", "default", "deferred", "do", "else",
                    "enum", "extends", "extension", "external", "factory", "false", "final",
                    "finally", "for", "fun", "get", "if", "implements", "import", "in", "init",
                    "inline", "instanceof", "interface", "internal", "is", "late", "library",
                    "mixin", "new", "null", "object", "open", "operator", "override", "package",
                    "part", "private", "protected", "public", "reified", "required", "return",
                    "sealed", "set", "static", "super", "suspend", "switch", "synchronized", "this",
                    "throw", "throws", "true", "try", "typealias", "typedef", "val", "var", "void",
                    "when", "while", "with", "yield"
                ],
                types: [
                    "int", "long", "double", "float", "boolean", "byte", "char", "short", "String",
                    "Int", "Long", "Double", "Boolean", "List", "Map", "Set", "Future", "Stream",
                    "Object", "Any", "Unit", "Nothing", "Widget", "BuildContext"
                ],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: false,
                supportsAtAttributes: true, supportsHashPreprocessor: false,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: true,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .ruby, .php:
            return Self(
                keywords: [
                    "abstract", "and", "as", "begin", "break", "case", "catch", "class", "const",
                    "continue", "def", "default", "do", "echo", "elif", "else", "elsif", "end",
                    "ensure", "extends", "false", "final", "finally", "fn", "for", "foreach",
                    "function", "if", "implements", "in", "include", "interface", "match", "module",
                    "namespace", "new", "next", "nil", "not", "null", "or", "private", "protected",
                    "public", "readonly", "require", "rescue", "return", "self", "static", "super",
                    "switch", "then", "throw", "trait", "true", "try", "unless", "until", "use",
                    "when", "while", "yield"
                ],
                types: ["array", "bool", "callable", "float", "int", "iterable", "mixed", "object", "string", "void"],
                lineComment: hash, altLineComment: language == .php ? slashSlash : [],
                blockCommentOpen: language == .php ? slashStar : [],
                blockCommentClose: language == .php ? starSlash : [],
                supportsBacktickStrings: true, supportsAtAttributes: false,
                supportsHashPreprocessor: false, caseInsensitiveKeywords: false,
                uppercaseIdentifiersAreTypes: true, jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .sql:
            return Self(
                keywords: [
                    "add", "all", "alter", "and", "as", "asc", "between", "by", "case", "check",
                    "column", "commit", "constraint", "create", "cross", "default", "delete",
                    "desc", "distinct", "drop", "else", "end", "exists", "explain", "false",
                    "foreign", "from", "full", "group", "having", "in", "index", "inner", "insert",
                    "into", "is", "join", "key", "left", "like", "limit", "not", "null", "offset",
                    "on", "or", "order", "outer", "pragma", "primary", "references", "replace",
                    "returning", "right", "rollback", "select", "set", "table", "then", "true",
                    "union", "unique", "update", "using", "values", "view", "when", "where", "with"
                ],
                types: [
                    "integer", "int", "bigint", "smallint", "text", "varchar", "char", "blob",
                    "real", "double", "float", "numeric", "decimal", "boolean", "bool", "date",
                    "timestamp", "json", "jsonb", "uuid"
                ],
                lineComment: dashDash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: true,
                supportsAtAttributes: false, supportsHashPreprocessor: false,
                caseInsensitiveKeywords: true, uppercaseIdentifiersAreTypes: false,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .shell, .dockerfile, .makefile, .r, .hcl:
            return Self(
                keywords: [
                    "if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "until",
                    "case", "esac", "function", "local", "export", "readonly", "return", "exit",
                    "set", "unset", "source", "true", "false", "FROM", "RUN", "CMD", "LABEL",
                    "EXPOSE", "ENV", "ADD", "COPY", "ENTRYPOINT", "VOLUME", "USER", "WORKDIR",
                    "ARG", "HEALTHCHECK", "AS", "resource", "data", "variable", "output", "locals",
                    "module", "provider", "terraform", "backend", "dynamic", "for_each", "null",
                    "library", "require", "NA", "TRUE", "FALSE", "NULL"
                ],
                types: ["string", "number", "bool", "list", "map", "object", "any"],
                lineComment: hash, altLineComment: language == .hcl ? slashSlash : [],
                blockCommentOpen: language == .hcl ? slashStar : [],
                blockCommentClose: language == .hcl ? starSlash : [],
                supportsBacktickStrings: true, supportsAtAttributes: false,
                supportsHashPreprocessor: false, caseInsensitiveKeywords: false,
                uppercaseIdentifiersAreTypes: false, jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .css, .scss:
            return Self(
                keywords: [
                    "important", "from", "to", "and", "or", "not", "only", "screen", "print",
                    "none", "auto", "inherit", "initial", "unset", "flex", "grid", "block",
                    "inline", "relative", "absolute", "fixed", "sticky", "solid", "transparent"
                ],
                types: ["px", "rem", "em", "vh", "vw", "fr", "deg", "ms", "s", "rgb", "rgba", "hsl", "var", "calc"],
                lineComment: language == .scss ? slashSlash : [], altLineComment: [],
                blockCommentOpen: slashStar, blockCommentClose: starSlash,
                supportsBacktickStrings: false, supportsAtAttributes: true,
                supportsHashPreprocessor: false, caseInsensitiveKeywords: false,
                uppercaseIdentifiersAreTypes: false, jsonKeysAsProperty: false, yamlLikeKeys: true)
        case .graphql, .protobuf, .zig, .lua:
            return Self(
                keywords: [
                    "query", "mutation", "subscription", "fragment", "on", "type", "interface",
                    "union", "enum", "input", "scalar", "extend", "schema", "directive", "syntax",
                    "package", "import", "option", "message", "service", "rpc", "returns",
                    "repeated", "optional", "required", "oneof", "map", "reserved", "pub", "fn",
                    "const", "var", "struct", "comptime", "defer", "errdefer", "try", "catch",
                    "orelse", "return", "if", "else", "switch", "while", "for", "break", "continue",
                    "local", "function", "then", "elseif", "end", "do", "repeat", "until", "and",
                    "or", "not", "nil", "true", "false", "null"
                ],
                types: [
                    "ID", "String", "Int", "Float", "Boolean", "string", "bytes", "bool", "int32",
                    "int64", "uint32", "uint64", "double", "float", "usize", "u8", "u16", "u32",
                    "u64", "i32", "i64", "void", "anyerror"
                ],
                lineComment: language == .lua ? dashDash : (language == .graphql ? hash : slashSlash),
                altLineComment: [], blockCommentOpen: language == .protobuf ? slashStar : [],
                blockCommentClose: language == .protobuf ? starSlash : [],
                supportsBacktickStrings: false, supportsAtAttributes: true,
                supportsHashPreprocessor: false, caseInsensitiveKeywords: false,
                uppercaseIdentifiersAreTypes: true, jsonKeysAsProperty: false, yamlLikeKeys: false)
        case .json:
            return Self(
                keywords: ["true", "false", "null"], types: [],
                lineComment: slashSlash, altLineComment: [], blockCommentOpen: slashStar,
                blockCommentClose: starSlash, supportsBacktickStrings: false,
                supportsAtAttributes: false, supportsHashPreprocessor: false,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: false,
                jsonKeysAsProperty: true, yamlLikeKeys: false)
        case .yaml, .toml:
            return Self(
                keywords: ["true", "false", "null", "yes", "no"], types: [],
                lineComment: hash, altLineComment: [], blockCommentOpen: [], blockCommentClose: [],
                supportsBacktickStrings: false, supportsAtAttributes: false,
                supportsHashPreprocessor: false, caseInsensitiveKeywords: false,
                uppercaseIdentifiersAreTypes: false, jsonKeysAsProperty: false,
                yamlLikeKeys: language == .yaml)
        case .markdown, .html, .xml, .ini, .diff, .log, .plainText:
            return Self(
                keywords: [], types: [], lineComment: [], altLineComment: [],
                blockCommentOpen: [], blockCommentClose: [], supportsBacktickStrings: false,
                supportsAtAttributes: false, supportsHashPreprocessor: false,
                caseInsensitiveKeywords: false, uppercaseIdentifiersAreTypes: false,
                jsonKeysAsProperty: false, yamlLikeKeys: false)
        }
    }
}
