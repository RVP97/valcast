import Foundation

struct PreviewMarkdownFrontmatterEntry: Identifiable, Equatable, Sendable {
    let key: String
    let value: String

    var id: String { "\(key)=\(value)" }
}

enum PreviewMarkdownInline: Equatable, Sendable {
    case text(String)
    case bold([PreviewMarkdownInline])
    case italic([PreviewMarkdownInline])
    case strikethrough([PreviewMarkdownInline])
    case code(String)
    case link(label: [PreviewMarkdownInline], destination: String)
    case image(alt: String, source: String)

    var plainText: String {
        switch self {
        case .text(let value), .code(let value): value
        case .bold(let children), .italic(let children), .strikethrough(let children),
            .link(let children, _):
            children.map(\.plainText).joined()
        case .image(let alt, _): alt
        }
    }
}

enum PreviewMarkdownTableAlignment: Equatable, Sendable {
    case leading, center, trailing
}

struct PreviewMarkdownTaskItem: Identifiable, Equatable, Sendable {
    let id: Int
    let checked: Bool
    let content: [PreviewMarkdownInline]
}

struct PreviewMarkdownListItem: Identifiable, Equatable, Sendable {
    let id: Int
    let content: [PreviewMarkdownInline]
}

enum PreviewMarkdownBlock: Identifiable, Equatable, Sendable {
    case heading(id: Int, level: Int, content: [PreviewMarkdownInline])
    case paragraph(id: Int, content: [PreviewMarkdownInline])
    case codeBlock(id: Int, language: String, code: String)
    case blockquote(id: Int, blocks: [PreviewMarkdownBlock])
    case bulletList(id: Int, items: [PreviewMarkdownListItem])
    case numberedList(id: Int, start: Int, items: [PreviewMarkdownListItem])
    case taskList(id: Int, items: [PreviewMarkdownTaskItem])
    case table(
        id: Int, headers: [[PreviewMarkdownInline]], alignments: [PreviewMarkdownTableAlignment],
        rows: [[[PreviewMarkdownInline]]])
    case thematicBreak(id: Int)

    var id: Int {
        switch self {
        case .heading(let id, _, _), .paragraph(let id, _), .codeBlock(let id, _, _),
            .blockquote(let id, _), .bulletList(let id, _), .numberedList(let id, _, _),
            .taskList(let id, _), .table(let id, _, _, _), .thematicBreak(let id):
            id
        }
    }
}

struct PreviewMarkdownDocument: Equatable, Sendable {
    let frontmatter: [PreviewMarkdownFrontmatterEntry]
    let blocks: [PreviewMarkdownBlock]
    let rawSource: String
    let wordCount: Int
    let isTruncated: Bool
    let totalByteCount: Int64

    static func parse(
        _ source: String,
        isTruncated: Bool = false,
        totalByteCount: Int64 = 0
    ) -> Self {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let allLines = normalized.components(separatedBy: "\n")
        let (frontmatter, bodyStart) = extractFrontmatter(from: allLines)
        let bodyLines = Array(allLines.dropFirst(bodyStart))
        var nextID = 0
        let blocks = parseBlocks(bodyLines, nextID: &nextID)
        let words = source.split { $0.isWhitespace || $0.isNewline }.count
        return Self(
            frontmatter: frontmatter,
            blocks: blocks,
            rawSource: source,
            wordCount: words,
            isTruncated: isTruncated,
            totalByteCount: totalByteCount > 0 ? totalByteCount : Int64(source.utf8.count)
        )
    }

    private static func extractFrontmatter(from lines: [String]) -> ([PreviewMarkdownFrontmatterEntry], Int) {
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return ([], 0) }
        var entries: [PreviewMarkdownFrontmatterEntry] = []
        for index in 1..<min(lines.count, 80) {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                return (entries, index + 1)
            }
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"),
                  let colon = trimmed.firstIndex(of: ":")
            else { continue }
            let key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(trimmed[trimmed.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !key.isEmpty {
                entries.append(PreviewMarkdownFrontmatterEntry(key: key, value: value))
            }
        }
        return ([], 0)
    }

    private static func parseBlocks(_ lines: [String], nextID: inout Int) -> [PreviewMarkdownBlock] {
        var blocks: [PreviewMarkdownBlock] = []
        var index = 0

        func allocID() -> Int {
            defer { nextID += 1 }
            return nextID
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }

            if let fence = openingFence(trimmed) {
                let lang = fence.language
                index += 1
                var codeLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence.marker)
                        && candidate.allSatisfy({ $0 == fence.char || $0 == " " })
                    {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(
                    .codeBlock(id: allocID(), language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            if isThematicBreak(trimmed) {
                blocks.append(.thematicBreak(id: allocID()))
                index += 1
                continue
            }

            if let (level, text) = parseHeading(trimmed) {
                blocks.append(.heading(id: allocID(), level: level, content: parseInlines(text)))
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    var stripped = String(current.dropFirst())
                    if stripped.hasPrefix(" ") { stripped.removeFirst() }
                    quoteLines.append(stripped)
                    index += 1
                }
                let nested = parseBlocks(quoteLines, nextID: &nextID)
                blocks.append(.blockquote(id: allocID(), blocks: nested))
                continue
            }

            if index + 1 < lines.count,
               let alignments = parseTableSeparator(lines[index + 1]),
               line.contains("|")
            {
                let headerCells = splitTableRow(line).map { parseInlines($0) }
                index += 2
                var rows: [[[PreviewMarkdownInline]]] = []
                while index < lines.count {
                    let rowLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !rowLine.isEmpty, rowLine.contains("|") else { break }
                    rows.append(splitTableRow(rowLine).map { parseInlines($0) })
                    index += 1
                }
                blocks.append(
                    .table(id: allocID(), headers: headerCells, alignments: alignments, rows: rows))
                continue
            }

            if parseTaskLine(trimmed) != nil {
                var items: [PreviewMarkdownTaskItem] = []
                while index < lines.count, let task = parseTaskLine(lines[index].trimmingCharacters(in: .whitespaces)) {
                    items.append(
                        PreviewMarkdownTaskItem(id: allocID(), checked: task.checked, content: parseInlines(task.text)))
                    index += 1
                }
                blocks.append(.taskList(id: allocID(), items: items))
                continue
            }

            if parseBulletLine(trimmed) != nil {
                var items: [PreviewMarkdownListItem] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    if parseTaskLine(current) != nil { break }
                    guard let bullet = parseBulletLine(current) else { break }
                    items.append(PreviewMarkdownListItem(id: allocID(), content: parseInlines(bullet)))
                    index += 1
                }
                blocks.append(.bulletList(id: allocID(), items: items))
                continue
            }

            if let firstNumbered = parseNumberedLine(trimmed) {
                var items: [PreviewMarkdownListItem] = []
                let startNumber = firstNumbered.number
                while index < lines.count,
                      let numbered = parseNumberedLine(lines[index].trimmingCharacters(in: .whitespaces))
                {
                    items.append(PreviewMarkdownListItem(id: allocID(), content: parseInlines(numbered.text)))
                    index += 1
                }
                blocks.append(.numberedList(id: allocID(), start: startNumber, items: items))
                continue
            }

            var paragraphLines: [String] = []
            while index < lines.count {
                let current = lines[index].trimmingCharacters(in: .whitespaces)
                if current.isEmpty || openingFence(current) != nil || parseHeading(current) != nil
                    || isThematicBreak(current) || current.hasPrefix(">")
                    || parseTaskLine(current) != nil || parseBulletLine(current) != nil
                    || parseNumberedLine(current) != nil
                {
                    break
                }
                paragraphLines.append(current)
                index += 1
            }
            let joined = paragraphLines.joined(separator: " ")
            if !joined.isEmpty {
                blocks.append(.paragraph(id: allocID(), content: parseInlines(joined)))
            }
        }
        return blocks
    }

    static func parseInlines(_ input: String) -> [PreviewMarkdownInline] {
        var result: [PreviewMarkdownInline] = []
        var buffer = ""
        var index = input.startIndex

        func flushBuffer() {
            if !buffer.isEmpty {
                result.append(.text(buffer))
                buffer = ""
            }
        }

        while index < input.endIndex {
            let ch = input[index]

            if ch == "\\", let next = input.index(index, offsetBy: 1, limitedBy: input.endIndex),
               next < input.endIndex
            {
                buffer.append(input[next])
                index = input.index(after: next)
                continue
            }

            if ch == "`" {
                let afterOpen = input.index(after: index)
                if let close = input[afterOpen...].firstIndex(of: "`") {
                    flushBuffer()
                    result.append(.code(String(input[afterOpen..<close])))
                    index = input.index(after: close)
                    continue
                }
            }

            if ch == "!", let next = input.index(index, offsetBy: 1, limitedBy: input.endIndex),
               next < input.endIndex, input[next] == "[",
               let parsed = parseBracketedLink(in: input, from: next)
            {
                flushBuffer()
                result.append(.image(alt: parsed.label, source: parsed.destination))
                index = parsed.endIndex
                continue
            }

            if ch == "[", let parsed = parseBracketedLink(in: input, from: index) {
                flushBuffer()
                result.append(
                    .link(label: parseInlines(parsed.label), destination: parsed.destination))
                index = parsed.endIndex
                continue
            }

            if input[index...].hasPrefix("**") || input[index...].hasPrefix("__") {
                let delim = String(input[index..<input.index(index, offsetBy: 2)])
                let after = input.index(index, offsetBy: 2)
                if let close = input[after...].range(of: delim) {
                    flushBuffer()
                    result.append(.bold(parseInlines(String(input[after..<close.lowerBound]))))
                    index = close.upperBound
                    continue
                }
            }

            if input[index...].hasPrefix("~~") {
                let after = input.index(index, offsetBy: 2)
                if let close = input[after...].range(of: "~~") {
                    flushBuffer()
                    result.append(
                        .strikethrough(parseInlines(String(input[after..<close.lowerBound]))))
                    index = close.upperBound
                    continue
                }
            }

            if ch == "*" || ch == "_" {
                let after = input.index(after: index)
                if after < input.endIndex, input[after] != " ",
                   let close = input[after...].firstIndex(of: ch), close > after
                {
                    flushBuffer()
                    result.append(.italic(parseInlines(String(input[after..<close]))))
                    index = input.index(after: close)
                    continue
                }
            }

            buffer.append(ch)
            index = input.index(after: index)
        }
        flushBuffer()
        return result
    }

    private static func parseBracketedLink(
        in input: String,
        from openBracket: String.Index
    ) -> (label: String, destination: String, endIndex: String.Index)? {
        let labelStart = input.index(after: openBracket)
        guard let closeBracket = input[labelStart...].firstIndex(of: "]") else { return nil }
        let afterClose = input.index(after: closeBracket)
        guard afterClose < input.endIndex, input[afterClose] == "(" else { return nil }
        let destStart = input.index(after: afterClose)
        guard let closeParen = input[destStart...].firstIndex(of: ")") else { return nil }
        let label = String(input[labelStart..<closeBracket])
        let dest = String(input[destStart..<closeParen]).trimmingCharacters(in: .whitespaces)
        return (label, dest, input.index(after: closeParen))
    }

    private static func openingFence(
        _ trimmed: String
    ) -> (marker: String, char: Character, language: String)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        let marker = String(repeating: first, count: count)
        let language = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        return (marker, first, language)
    }

    private static func parseHeading(_ trimmed: String) -> (Int, String)? {
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " || rest.isEmpty else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return (hashes, text)
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let stripped = trimmed.filter { $0 != " " }
        guard stripped.count >= 3, let first = stripped.first else { return false }
        return (first == "-" || first == "*" || first == "_") && stripped.allSatisfy { $0 == first }
    }

    private static func parseTaskLine(_ trimmed: String) -> (checked: Bool, text: String)? {
        guard let bullet = parseBulletLine(trimmed) else { return nil }
        if bullet.hasPrefix("[x] ") || bullet.hasPrefix("[X] ") {
            return (true, String(bullet.dropFirst(4)))
        }
        if bullet.hasPrefix("[ ] ") {
            return (false, String(bullet.dropFirst(4)))
        }
        return nil
    }

    private static func parseBulletLine(_ trimmed: String) -> String? {
        guard let first = trimmed.first, first == "-" || first == "*" || first == "+" else {
            return nil
        }
        let rest = trimmed.dropFirst()
        guard rest.first == " " else { return nil }
        return String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    private static func parseNumberedLine(_ trimmed: String) -> (number: Int, text: String)? {
        let digits = trimmed.prefix { $0.isNumber }
        guard !digits.isEmpty, let number = Int(digits) else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard let punct = afterDigits.first, punct == "." || punct == ")" else { return nil }
        let afterPunct = afterDigits.dropFirst()
        guard afterPunct.first == " " else { return nil }
        return (number, String(afterPunct.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    private static func parseTableSeparator(_ line: String) -> [PreviewMarkdownTableAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return nil }
        let cells = splitTableRow(trimmed)
        guard !cells.isEmpty else { return nil }
        var alignments: [PreviewMarkdownTableAlignment] = []
        for cell in cells {
            let clean = cell.trimmingCharacters(in: .whitespaces)
            guard !clean.isEmpty else { return nil }
            let left = clean.hasPrefix(":")
            let right = clean.hasSuffix(":")
            let dashes = clean.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            if left && right {
                alignments.append(.center)
            } else if right {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
