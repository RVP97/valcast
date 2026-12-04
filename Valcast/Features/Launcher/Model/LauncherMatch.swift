import Foundation

/// Folded once per index change, never per keystroke.
struct SearchText: Sendable, Hashable {
    /// UTF-16, because the scorer walks it by index on every keystroke.
    let units: [UInt16]
    /// Word starts no separator marks, such as a capital after a lowercase letter.
    let humps: [Int]

    var isEmpty: Bool { units.isEmpty }
    var string: String { String(decoding: units, as: UTF16.self) }

    /// `transliterated` reads another script the way it is typed: `微信` as `wei xin`.
    init(_ raw: String, transliterated: Bool) {
        let latin = transliterated ? ScriptRomanization.latin(raw) : nil
        units = Array((latin ?? FuzzyMatch.normalized(raw)).utf16)
        humps = latin == nil ? Self.humps(in: raw) : []
    }

    init(units: [UInt16], humps: [Int] = []) {
        self.units = units
        self.humps = humps
    }

    /// Two texts as one phrase, so `brew search` reaches `Search` under `Brew`.
    func joined(with other: SearchText) -> SearchText {
        SearchText(
            units: units + [LauncherMatch.space] + other.units,
            humps: humps + other.humps.map { $0 + units.count + 1 })
    }

    private static let lowercase = UInt8(ascii: "a")...UInt8(ascii: "z")
    private static let uppercase = UInt8(ascii: "A")...UInt8(ascii: "Z")
    private static let digit = UInt8(ascii: "0")...UInt8(ascii: "9")

    /// ASCII only: its fold keeps every index, where a non-ASCII fold can shift them.
    private static func humps(in raw: String) -> [Int] {
        var humps: [Int] = []
        var (beforePrevious, previous): (UInt8, UInt8) = (0, 0)
        for (offset, byte) in raw.utf8.enumerated() {
            guard byte < 0x80 else { return [] }
            switch (beforePrevious, previous, byte) {
            case (_, lowercase, uppercase), (_, digit, lowercase), (_, digit, uppercase):
                humps.append(offset)
            // The capital before this lowercase letter ends an acronym and starts a word.
            case (uppercase, uppercase, lowercase):
                humps.append(offset - 1)
            default:
                break
            }
            (beforePrevious, previous) = (previous, byte)
        }
        return humps
    }
}

/// The best alignment of a query over a text, where a word start outscores any other letter.
enum LauncherMatch {
    enum Outcome: Sendable, Equatable {
        case exact
        /// `skipped` counts query separators with nothing to land on.
        case scored(score: Int, skipped: Int)

        var value: Int {
            switch self {
            case .exact: Int.max
            case .scored(let score, _): score
            }
        }
    }

    static let space: UInt16 = 0x20

    /// Below this many letters the pre-check costs more than the alignment it would skip.
    private static let precheckThreshold = 2

    static func match(_ query: SearchText, in target: SearchText) -> Outcome? {
        let q = query.units
        let t = target.units
        guard !q.isEmpty else { return nil }
        if q == t { return .exact }
        let letters = q.reduce(0) { isSeparator($1) ? $0 : $0 + 1 }
        guard letters <= t.count else { return nil }
        if letters > precheckThreshold, !isRoughSubsequence(q, of: t) { return nil }
        return align(q, t, humps: target.humps, letters: letters)
    }

    static func isSeparator(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x09, 0x0A, 0x20, 0x28, 0x29, 0x2D, 0x2E, 0x2F, 0x5B, 0x5D: true
        default: false
        }
    }

    /// A query separator may skip ahead, so this only rules out a letter the text lacks.
    private static func isRoughSubsequence(_ q: [UInt16], of t: [UInt16]) -> Bool {
        var position = 0
        for unit in q {
            if isSeparator(unit) {
                if position < t.count, isSeparator(t[position]) { position += 1 }
                continue
            }
            guard let found = t[position...].firstIndex(of: unit) else { return false }
            position = found + 1
        }
        return true
    }

    /// One row per query character; a running maximum keeps a row linear in the text.
    private static func align(_ q: [UInt16], _ t: [UInt16], humps: [Int], letters: Int) -> Outcome? {
        let width = t.count
        var previous = [Int](repeating: .min, count: width)
        var current = [Int](repeating: .min, count: width)
        // The first column the last kept row matched at; the next row starts after it.
        var anchor = -1
        var rowStart = 0
        var rowEnd = 0
        var matched = 0
        var skipped = 0

        for unit in q {
            let unitIsSeparator = isSeparator(unit)
            let lower = anchor + 1
            // Matched separators count against letters still owed, so the bound can pass the end.
            let upper = min(width, width - (letters - 1 - matched))
            var first = -1
            var gapBest = Int.min
            if lower < upper {
                for column in lower..<upper {
                    if anchor >= 0, column - 2 >= anchor { gapBest = max(gapBest, previous[column - 2]) }
                    let candidate = t[column]
                    let same = candidate == unit
                    let bothSeparators = !same && unitIsSeparator && isSeparator(candidate)
                    guard same || bothSeparators else {
                        current[column] = .min
                        continue
                    }
                    let points =
                        bothSeparators
                        ? 1 : (anchor < 0 && column == 0 ? 4 : wordPoints(t, column, humps: humps))
                    if anchor < 0 {
                        current[column] = points
                    } else {
                        var best = Int.min
                        let adjacent = previous[column - 1]
                        if adjacent != .min { best = adjacent + points }
                        if gapBest != .min { best = max(best, gapBest + points - 1) }
                        current[column] = best
                    }
                    if first < 0 { first = column }
                }
            }
            if first >= 0 {
                anchor = first
                matched += 1
                rowStart = lower
                rowEnd = upper
                swap(&previous, &current)
            } else if unitIsSeparator {
                skipped += 1
            } else {
                return nil
            }
        }
        guard anchor >= 0 else { return nil }
        let best = previous[rowStart..<rowEnd].max() ?? .min
        return best == .min ? nil : .scored(score: best, skipped: skipped)
    }

    private static func wordPoints(_ t: [UInt16], _ column: Int, humps: [Int]) -> Int {
        (isSeparator(t[column - 1]) && !isSeparator(t[column])) || humps.contains(column) ? 3 : 2
    }
}

/// The fallback pass for a query nothing aligns with: `chorme` for Chrome, `xcdoe` for Xcode.
extension LauncherMatch {
    /// How many edits a typo may cost: none below four letters or in an ideographic query.
    static func typoBudget(_ query: SearchText) -> Int? {
        var letters = 0
        for unit in query.units {
            if isIdeographic(unit) { return nil }
            if !isSeparator(unit) { letters += 1 }
        }
        guard letters >= 4 else { return nil }
        return letters >= 7 ? 2 : 1
    }

    /// The fewest Damerau–Levenshtein edits turning the query into a word's start, or nil past `budget`.
    static func typoDistance(_ query: SearchText, in target: SearchText, budget: Int) -> Int? {
        let q = query.units
        let t = target.units
        guard q.count >= 2, t.count + budget >= q.count else { return nil }
        var best = budget + 1
        withUnsafeTemporaryAllocation(of: Int.self, capacity: 3 * (q.count + 1)) { rows in
            for start in t.indices where opensTypo(q, t, start, humps: target.humps) {
                let distance = typoDistance(q, t, from: start, budget: best - 1, rows: rows)
                if let distance { best = distance }
                if best <= 1 { break }
            }
        }
        return best <= budget ? best : nil
    }

    /// A typo keeps the first letter, or swaps it with the second; nothing else is worth a scan.
    private static func opensTypo(_ q: [UInt16], _ t: [UInt16], _ start: Int, humps: [Int]) -> Bool {
        let isWordStart =
            start == 0 || (isSeparator(t[start - 1]) && !isSeparator(t[start])) || humps.contains(start)
        guard isWordStart else { return false }
        return t[start] == q[0] || (t[start] == q[1] && start + 1 < t.count && t[start + 1] == q[0])
    }

    /// Restricted edit distance with a free end in the text, three rows of `rows` rolling.
    private static func typoDistance(
        _ q: [UInt16], _ t: [UInt16], from start: Int, budget: Int, rows: UnsafeMutableBufferPointer<Int>
    ) -> Int? {
        let width = q.count + 1
        let length = min(t.count - start, q.count + budget)
        guard budget >= 0, length + budget >= q.count else { return nil }
        var (older, previous, current) = (0, width, 2 * width)
        for column in 0..<width { rows[previous + column] = column }
        var best = Int.max
        for row in 1...length {
            let unit = t[start + row - 1]
            rows[current] = row
            var rowBest = row
            for column in 1..<width {
                var cell = min(
                    rows[previous + column] + 1, rows[current + column - 1] + 1,
                    rows[previous + column - 1] + (unit == q[column - 1] ? 0 : 1))
                if row > 1, column > 1, unit == q[column - 2], t[start + row - 2] == q[column - 1] {
                    cell = min(cell, rows[older + column - 2] + 1)
                }
                rows[current + column] = cell
                rowBest = min(rowBest, cell)
            }
            best = min(best, rows[current + width - 1])
            if rowBest > budget { break }
            (older, previous, current) = (previous, current, older)
        }
        return best <= budget ? best : nil
    }

    /// Han, kana and Hangul: an edit there changes the word, and a reading is not what was typed.
    private static func isIdeographic(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x1100...0x11FF, 0x2E80...0x9FFF, 0xA960...0xA97F, 0xAC00...0xDFFF, 0xF900...0xFAFF,
            0xFF65...0xFFDC:
            true
        default: false
        }
    }
}

/// How loose a fuzzy hit may be and still show.
enum SearchSensitivity: String, CaseIterable, Identifiable, Sendable {
    case low
    case medium
    case high

    static let `default`: Self = .medium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: String(localized: "Low")
        case .medium: String(localized: "Medium")
        case .high: String(localized: "High")
        }
    }

    /// High means exactly what was typed, so it never reads a typo.
    var allowsTypos: Bool { self != .high }

    /// `queryLength` is in the units the outcome was scored against.
    func accepts(_ outcome: LauncherMatch.Outcome, queryLength: Int) -> Bool {
        guard case .scored(let score, let skipped) = outcome else { return true }
        let length = queryLength - skipped
        switch self {
        case .low: return true
        case .medium: return Double(score) >= 1.5 * Double(length - 2) + 4
        case .high: return score > 2 * length
        }
    }
}
