import Foundation

/// A typed timer: "25m", "1h30", "90s", "5 min tea", "tea 1:30". Units read in every shipped language.
struct TimerRequest: Equatable, Sendable {
    let seconds: Int
    let label: String?

    /// A day and a bit: past that a timer is a calendar event, and a typo is likelier than intent.
    static let maximumSeconds = 100 * 3600

    static func parse(_ text: String) -> TimerRequest? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let clock = parseClock(trimmed) { return clock }
        return parseUnits(trimmed)
    }

    private init?(seconds: Double, label: Substring) {
        let rounded = Int(seconds.rounded())
        guard rounded > 0, rounded <= Self.maximumSeconds else { return nil }
        self.seconds = rounded
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        self.label = label.isEmpty ? nil : label
    }

    // MARK: - m:ss and h:mm:ss

    private static func parseClock(_ text: String) -> TimerRequest? {
        let pattern = #/^(\d{1,3}):([0-5]\d)(?::([0-5]\d))?(?=\s|$)/#
        guard let match = text.firstMatch(of: pattern),
            let first = Double(match.1), let second = Double(match.2)
        else { return nil }
        let seconds: Double
        if let third = match.3.flatMap({ Double($0) }) {
            seconds = first * 3600 + second * 60 + third
        } else {
            seconds = first * 60 + second
        }
        return TimerRequest(seconds: seconds, label: text[match.range.upperBound...])
    }

    // MARK: - Number and unit runs

    private enum Unit {
        case seconds, minutes, hours

        var multiplier: Double {
            switch self {
            case .seconds: 1
            case .minutes: 60
            case .hours: 3600
            }
        }

        /// The unit a bare number after this one means: "1h30" is 30 minutes, "5m30" 30 seconds.
        var next: Unit? {
            switch self {
            case .hours: .minutes
            case .minutes: .seconds
            case .seconds: nil
            }
        }
    }

    /// Longest spelling first, so "min" is never read as "m" followed by a label "in".
    private static let units: [(spelling: String, unit: Unit)] = {
        let table: [Unit: [String]] = [
            .seconds: [
                "s", "sec", "secs", "second", "seconds", "sek", "sekunde", "sekunden", "seg",
                "segundo", "segundos", "seconde", "secondes", "с", "сек", "секунда", "секунды",
                "секунд", "秒", "秒钟", "초"
            ],
            .minutes: [
                "m", "min", "mins", "minute", "minutes", "minuten", "minuto", "minutos", "мин",
                "минута", "минуты", "минут", "分", "分钟", "分鐘", "分間", "분"
            ],
            .hours: [
                "h", "hr", "hrs", "hour", "hours", "std", "stunde", "stunden", "hora", "horas",
                "heure", "heures", "ч", "час", "часа", "часов", "時間", "小时", "小時", "时", "시간"
            ]
        ]
        return table.flatMap { unit, spellings in spellings.map { ($0, unit) } }
            .sorted { $0.spelling.count > $1.spelling.count }
    }()

    private struct Component {
        let value: Double
        let unit: Unit?
        let range: Range<String.Index>
    }

    private static func parseUnits(_ text: String) -> TimerRequest? {
        let runs = componentRuns(in: text)
        guard let run = runs.first(where: { $0.contains { $0.unit != nil } }) ?? runs.first,
            let first = run.first, let last = run.last
        else { return nil }
        var total = 0.0
        var implied: Unit?
        for (index, component) in run.enumerated() {
            let unit = component.unit ?? (index == 0 ? .minutes : implied)
            guard let unit else { return nil }
            total += component.value * unit.multiplier
            implied = unit.next
        }
        var label = text
        label.removeSubrange(first.range.lowerBound..<last.range.upperBound)
        return TimerRequest(seconds: total, label: label[...])
    }

    /// Adjacent number-and-unit pieces, split wherever anything but whitespace separates two.
    private static func componentRuns(in text: String) -> [[Component]] {
        var runs: [[Component]] = []
        var current: [Component] = []
        var index = text.startIndex
        while index < text.endIndex {
            if let component = component(in: text, at: index) {
                if let previous = current.last,
                    !text[previous.range.upperBound..<component.range.lowerBound]
                        .allSatisfy(\.isWhitespace)
                {
                    runs.append(current)
                    current = []
                }
                current.append(component)
                index = component.range.upperBound
            } else {
                index = text.index(after: index)
            }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    private static func component(in text: String, at start: String.Index) -> Component? {
        guard text[start].isASCII, text[start].isNumber else { return nil }
        var end = start
        while end < text.endIndex, text[end].isASCII, text[end].isNumber { end = text.index(after: end) }
        if end < text.endIndex, text[end] == "." || text[end] == "," {
            let fraction = text.index(after: end)
            if fraction < text.endIndex, text[fraction].isASCII, text[fraction].isNumber {
                end = fraction
                while end < text.endIndex, text[end].isASCII, text[end].isNumber {
                    end = text.index(after: end)
                }
            }
        }
        let number = text[start..<end].replacingOccurrences(of: ",", with: ".")
        guard let value = Double(number) else { return nil }

        var unitStart = end
        while unitStart < text.endIndex, text[unitStart] == " " { unitStart = text.index(after: unitStart) }
        let rest = text[unitStart...].lowercased()
        for (spelling, unit) in units where rest.hasPrefix(spelling) {
            let unitEnd = text.index(unitStart, offsetBy: spelling.count)
            let isIdeographic = spelling.unicodeScalars.allSatisfy { $0.value >= 0x3000 }
            if !isIdeographic, unitEnd < text.endIndex, text[unitEnd].isLetter { continue }
            return Component(value: value, unit: unit, range: start..<unitEnd)
        }
        if end < text.endIndex, text[end].isLetter { return nil }
        return Component(value: value, unit: nil, range: start..<end)
    }
}
