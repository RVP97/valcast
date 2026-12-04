import Foundation

struct DelimitedTableRow: Identifiable, Equatable, Sendable {
    let index: Int
    let cells: [String]

    var id: Int { index }

    func cell(at column: Int) -> String {
        column < cells.count ? cells[column] : ""
    }
}

struct DelimitedTableDocument: Equatable, Sendable {
    let delimiter: Character
    let headers: [String]
    let rows: [DelimitedTableRow]
    let isTruncated: Bool
    let totalByteCount: Int64

    var columnCount: Int { headers.count }

    var delimiterLabel: String {
        switch delimiter {
        case ",": "Comma (,)"
        case "\t": "Tab (\\t)"
        case ";": "Semicolon (;)"
        case "|": "Pipe (|)"
        default: String(delimiter)
        }
    }

    func filteredAndSortedRows(
        query: String,
        sortColumn: Int?,
        ascending: Bool
    ) -> [DelimitedTableRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = needle.isEmpty
            ? rows
            : rows.filter { row in
                row.cells.contains { $0.localizedCaseInsensitiveContains(needle) }
            }

        if let col = sortColumn, col >= 0, col < headers.count {
            result.sort { lhs, rhs in
                let a = lhs.cell(at: col)
                let b = rhs.cell(at: col)
                if let na = Double(a), let nb = Double(b), na != nb {
                    return ascending ? na < nb : na > nb
                }
                let cmp = a.localizedStandardCompare(b)
                if cmp == .orderedSame { return lhs.index < rhs.index }
                return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
            }
        }
        return result
    }

    static func parse(
        _ source: String,
        preferredDelimiter: Character? = nil,
        maxRows: Int = FilePreviewLimits.maxCSVRows,
        isByteTruncated: Bool = false,
        totalByteCount: Int64 = 0
    ) -> Self {
        let delimiter = preferredDelimiter ?? detectDelimiter(in: source)
        let (parsedRows, hitRowCap) = parseRFC4180(
            source, delimiter: delimiter, maxRows: maxRows + 1)
        guard let rawHeader = parsedRows.first else {
            return Self(
                delimiter: delimiter, headers: [], rows: [],
                isTruncated: isByteTruncated, totalByteCount: totalByteCount)
        }

        let colCount = min(
            max(rawHeader.count, parsedRows.dropFirst().prefix(50).map(\.count).max() ?? 0),
            FilePreviewLimits.maxCSVColumns)
        var headers: [String] = []
        headers.reserveCapacity(colCount)
        for col in 0..<colCount {
            let candidate = col < rawHeader.count
                ? rawHeader[col].trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            headers.append(candidate.isEmpty ? "Column \(col + 1)" : candidate)
        }

        var rows: [DelimitedTableRow] = []
        rows.reserveCapacity(max(0, parsedRows.count - 1))
        for (idx, raw) in parsedRows.dropFirst().enumerated() {
            let trimmed = raw.count > colCount ? Array(raw.prefix(colCount)) : raw
            rows.append(DelimitedTableRow(index: idx, cells: trimmed))
        }

        return Self(
            delimiter: delimiter,
            headers: headers,
            rows: rows,
            isTruncated: isByteTruncated || hitRowCap,
            totalByteCount: totalByteCount > 0 ? totalByteCount : Int64(source.utf8.count)
        )
    }

    static func detectDelimiter(in source: String) -> Character {
        let sampleLines = source.prefix(8192)
            .split(whereSeparator: \.isNewline)
            .prefix(20)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !sampleLines.isEmpty else { return "," }

        let candidates: [Character] = [",", "\t", ";", "|"]
        var bestDelimiter: Character = ","
        var bestScore = -1

        for candidate in candidates {
            let counts = sampleLines.map { countUnquotedOccurrences(of: candidate, in: $0) }
            guard let first = counts.first, first > 0 else { continue }
            let consistent = counts.filter { $0 == first }.count
            let score = consistent * 100 + first
            if score > bestScore {
                bestScore = score
                bestDelimiter = candidate
            }
        }
        return bestDelimiter
    }

    private static func countUnquotedOccurrences(of delimiter: Character, in line: String) -> Int {
        var count = 0
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if !inQuotes && ch == delimiter {
                count += 1
            }
        }
        return count
    }

    private static func parseRFC4180(
        _ source: String,
        delimiter: Character,
        maxRows: Int
    ) -> ([[String]], Bool) {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = source.startIndex
        var hitCap = false

        while index < source.endIndex {
            let ch = source[index]
            if inQuotes {
                if ch == "\"" {
                    let next = source.index(after: index)
                    if next < source.endIndex && source[next] == "\"" {
                        field.append("\"")
                        index = source.index(after: next)
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(ch)
                }
                index = source.index(after: index)
                continue
            }

            if ch == "\"" && field.isEmpty {
                inQuotes = true
                index = source.index(after: index)
                continue
            }

            if ch == delimiter {
                row.append(field)
                field = ""
                index = source.index(after: index)
                continue
            }

            if ch == "\n" || ch == "\r\n" || ch == "\r" {
                row.append(field)
                field = ""
                if !(row.count == 1 && row[0].isEmpty) {
                    rows.append(row)
                    if rows.count >= maxRows {
                        hitCap = true
                        break
                    }
                }
                row = []
                index = source.index(after: index)
                continue
            }

            field.append(ch)
            index = source.index(after: index)
        }

        if !hitCap && (!field.isEmpty || !row.isEmpty) {
            row.append(field)
            if !(row.count == 1 && row[0].isEmpty) {
                rows.append(row)
            }
        }
        return (rows, hitCap)
    }
}
