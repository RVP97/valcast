import Foundation

/// What a keep-awake assertion holds off: the display dimming, or only the Mac going to sleep.
enum KeepAwakeMode: String, CaseIterable, Identifiable, Sendable {
    case display
    case system

    var id: Self { self }

    /// Display mode holds both display and system assertions so screen lock never allows idle sleep.
    var assertionTypes: [String] {
        switch self {
        case .display: ["PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep"]
        case .system: ["PreventUserIdleSystemSleep"]
        }
    }
}

/// The argument "Keep Awake Until…" takes: a duration ("45m", "1h30") or a time of day ("17:30", "5pm").
enum KeepAwakeRequest {
    /// Words that mark the argument as a time of day rather than a duration.
    private static let untilWords: Set<String> = [
        "until", "till", "til", "at", "bis", "um", "hasta", "las", "jusqu'à", "jusqu’à", "à",
        "até", "às", "до", "まで", "까지", "到"
    ]

    /// The end date, or nil when the text names neither a duration nor a time of day.
    static func end(for text: String, now: Date, calendar: Calendar) -> Date? {
        var words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        var namesTime = false
        while let first = words.first, untilWords.contains(first) {
            words.removeFirst()
            namesTime = true
        }
        let rest = words.joined(separator: " ")
        guard !rest.isEmpty else { return nil }
        if namesTime || rest.contains(":") || meridiem(in: rest) != nil {
            return timeOfDay(rest, now: now, calendar: calendar)
        }
        guard let request = TimerRequest.parse(rest), request.label == nil else { return nil }
        return now.addingTimeInterval(TimeInterval(request.seconds))
    }

    private enum Meridiem { case am, pm }

    private static func meridiem(in text: String) -> Meridiem? {
        let compact = text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " ", with: "")
        let suffix = compact.drop { $0.isASCII && ($0.isNumber || $0 == ":") }
        guard suffix.count < compact.count else { return nil }
        switch suffix {
        case "am", "a": return .am
        case "pm", "p": return .pm
        default: return nil
        }
    }

    /// The next time the clock reads `text`: today if still ahead, otherwise tomorrow.
    private static func timeOfDay(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let meridiem = meridiem(in: text)
        let digits = text.filter { $0.isASCII && ($0.isNumber || $0 == ":" || $0 == ".") }
        let parts = digits.split(whereSeparator: { $0 == ":" || $0 == "." }).map(String.init)
        guard (1...2).contains(parts.count), var hour = Int(parts[0]) else { return nil }
        let minute = parts.count == 2 ? Int(parts[1]) : 0
        guard let minute, (0..<60).contains(minute) else { return nil }
        let leftover = text.filter { !($0.isASCII && ($0.isNumber || $0 == ":" || $0 == ".")) }
            .replacingOccurrences(of: " ", with: "")
        guard ["", "am", "pm", "a", "p", "h", "uhr", "hs"].contains(leftover) else { return nil }
        switch meridiem {
        case .am?:
            guard (1...12).contains(hour) else { return nil }
            if hour == 12 { hour = 0 }
        case .pm?:
            guard (1...12).contains(hour) else { return nil }
            if hour != 12 { hour += 12 }
        case nil:
            guard (0..<24).contains(hour) else { return nil }
        }
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = hour
        components.minute = minute
        guard let today = calendar.date(from: components) else { return nil }
        return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today)
    }
}
