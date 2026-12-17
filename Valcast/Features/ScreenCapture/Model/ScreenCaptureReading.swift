import Foundation

/// What the recognition helper found in a captured region, and its one-line framing on the pipe.
enum ScreenCaptureReading: Equatable, Sendable {
    case code(String)
    case text(String)

    /// The helper's arguments: `screen <path> <mode>`, spelled once for both processes.
    static let helperCommand = "screen"

    enum Mode: String, Sendable {
        case codes
        case text
    }

    /// Mirrors `ClipboardTextWorker`'s output cap, which the tag and payload together must fit.
    static let maximumBytes = 32_000
    private static let codeTag = "code"
    private static let textTag = "text"
    private static let separator: Character = "\n"

    var encoded: String {
        let (tag, payload) =
            switch self {
            case .code(let payload): (Self.codeTag, payload)
            case .text(let payload): (Self.textTag, payload)
            }
        let head = tag + String(Self.separator)
        return head + Self.prefix(of: payload, bytes: Self.maximumBytes - head.utf8.count)
    }

    init?(decoding output: String) {
        guard let split = output.firstIndex(of: Self.separator) else { return nil }
        let payload = String(output[output.index(after: split)...])
        switch output[..<split] {
        case Self.codeTag: self = .code(payload)
        case Self.textTag: self = .text(payload)
        default: return nil
        }
    }

    /// Lines kept as Vision read them, minus trailing blanks and runs of empty lines.
    static func cleaned(_ text: String) -> String {
        var lines: [Substring] = []
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.reversed().drop(while: \.isWhitespace).reversed()
            let line = Substring(String(trimmed))
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// The first line, shortened for a one-line preview.
    static func preview(of text: String, limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > limit, limit > 1 else { return trimmed }
        return String(trimmed.prefix(limit - 1)) + "…"
    }

    /// A safe link when the whole payload is an `http`/`https`, `mailto`, or `tel` URL.
    static func actionableURL(in payload: String) -> URL? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
            !trimmed.unicodeScalars.contains(where: {
                CharacterSet.whitespacesAndNewlines.contains($0)
                    || CharacterSet.controlCharacters.contains($0)
            }),
            let components = URLComponents(string: trimmed, encodingInvalidCharacters: true),
            let scheme = components.scheme?.lowercased(),
            let url = components.url
        else { return nil }
        switch scheme {
        case "http", "https":
            guard let host = components.host, !host.isEmpty else { return nil }
            return url
        case "mailto":
            let address = components.path
            guard let at = address.firstIndex(of: "@"),
                at > address.startIndex, address.index(after: at) < address.endIndex
            else { return nil }
            return url
        case "tel":
            guard components.path.contains(where: \.isNumber) else { return nil }
            return url
        default:
            return nil
        }
    }

    /// Compact link label: omits `https://`, `mailto:`, `tel:`, and a bare trailing `/`.
    static func linkPreview(for url: URL, limit: Int) -> String {
        var display = url.absoluteString
        if display.range(of: "https://", options: [.caseInsensitive, .anchored]) != nil {
            display.removeFirst("https://".count)
            if display.hasSuffix("/"),
                display.firstIndex(of: "/") == display.index(before: display.endIndex)
            {
                display.removeLast()
            }
        } else if display.range(of: "mailto:", options: [.caseInsensitive, .anchored]) != nil {
            display.removeFirst("mailto:".count)
        } else if display.range(of: "tel:", options: [.caseInsensitive, .anchored]) != nil {
            display.removeFirst("tel:".count)
        }
        return preview(of: display, limit: limit)
    }

    private static func prefix(of text: String, bytes: Int) -> String {
        guard text.utf8.count > bytes else { return text }
        var end = text.utf8.index(text.utf8.startIndex, offsetBy: max(0, bytes))
        while end > text.utf8.startIndex, String.Index(end, within: text) == nil {
            end = text.utf8.index(before: end)
        }
        return String(text[..<end])
    }
}
