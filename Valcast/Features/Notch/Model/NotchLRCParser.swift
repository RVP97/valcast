import Foundation

/// Parses LRC text: `[mm:ss.xx]` stamps, several stamps per line, `[offset:±ms]`, and metadata tags.
enum NotchLRCParser {
    static func parse(_ text: String) -> [NotchLyricLine] {
        var stamped: [(time: TimeInterval, order: Int, text: String)] = []
        var offset: TimeInterval = 0
        var order = 0
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var rest = Substring(rawLine).drop { $0 == " " || $0 == "\t" }
            var times: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = timestamp(tag) {
                    times.append(time)
                } else if let parsed = offsetMilliseconds(tag) {
                    offset = parsed / 1000
                }
                rest = rest[rest.index(after: close)...]
            }
            guard !times.isEmpty else { continue }
            let lyric = strippingWordStamps(rest).trimmingCharacters(in: .whitespaces)
            for time in times {
                stamped.append((time, order, lyric))
                order += 1
            }
        }
        // A positive offset shows lyrics sooner, per the LRC convention.
        return
            stamped
            .sorted { $0.time == $1.time ? $0.order < $1.order : $0.time < $1.time }
            .map { NotchLyricLine(time: max(0, $0.time - offset), text: $0.text) }
    }

    /// `mm:ss`, `mm:ss.xx`, `mm:ss.xxx` or `mm:ss:xx`; minutes may run past two digits.
    static func timestamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
            let minutes = Int(parts[0]), minutes >= 0
        else { return nil }
        var secondsField = parts[1]
        var fraction: Substring = ""
        if parts.count == 3 {
            fraction = parts[2]
        } else if let dot = secondsField.firstIndex(of: ".") {
            fraction = secondsField[secondsField.index(after: dot)...]
            secondsField = secondsField[..<dot]
        }
        guard let seconds = Int(secondsField), (0..<60).contains(seconds),
            fraction.allSatisfy(\.isASCIIDigit)
        else { return nil }
        let fractional = fraction.isEmpty ? 0 : Double("0." + fraction) ?? 0
        return TimeInterval(minutes * 60 + seconds) + fractional
    }

    static func offsetMilliseconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "offset"
        else { return nil }
        return Double(parts[1].trimmingCharacters(in: .whitespaces))
    }

    /// Enhanced LRC times each word with `<mm:ss.xx>`; the page highlights whole lines only.
    private static func strippingWordStamps(_ text: Substring) -> String {
        guard text.contains("<") else { return String(text) }
        var result = ""
        var rest = text
        while let open = rest.firstIndex(of: "<") {
            result += rest[..<open]
            let afterOpen = rest[rest.index(after: open)...]
            guard let close = afterOpen.firstIndex(of: ">"),
                timestamp(afterOpen[..<close]) != nil
            else {
                result.append("<")
                rest = afterOpen
                continue
            }
            rest = afterOpen[afterOpen.index(after: close)...]
        }
        result += rest
        return result
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
