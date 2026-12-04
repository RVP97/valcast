import Foundation

/// How a saved screenshot is named: macOS's own `2026-12-01 at 14.03.22` shape, never overwriting.
enum ScreenCaptureFileName {
    static let fileExtension = "png"

    static func stamp(for date: Date, calendar: Calendar) -> (day: String, time: String) {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func two(_ value: Int?) -> String {
            let value = value ?? 0
            return value < 10 ? "0\(value)" : "\(value)"
        }
        let day = "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))"
        let time = "\(two(parts.hour)).\(two(parts.minute)).\(two(parts.second))"
        return (day, time)
    }

    /// `base.png`, or `base (2).png` and upward when a file already has the name.
    static func unique(_ base: String, existing: Set<String>) -> String {
        let cleaned = sanitized(base)
        var name = cleaned + "." + fileExtension
        var copy = 2
        while existing.contains(name) {
            name = "\(cleaned) (\(copy)).\(fileExtension)"
            copy += 1
        }
        return name
    }

    /// A slash or colon would name a folder or read as one in Finder.
    private static func sanitized(_ base: String) -> String {
        let cleaned = base.map { $0 == "/" || $0 == ":" ? "-" : $0 }
        let trimmed = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Screenshot" : trimmed
    }
}
