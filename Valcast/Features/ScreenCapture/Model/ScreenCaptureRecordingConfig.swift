import Foundation

enum ScreenCaptureRecordingFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case mp4
    case gif

    var id: String { rawValue }

    var fileExtension: String { rawValue }

    var targetFPS: Int {
        switch self {
        case .mp4: 60
        case .gif: 15
        }
    }
}

enum ScreenCaptureTimerDelay: Int, CaseIterable, Codable, Identifiable, Sendable {
    case off = 0
    case three = 3
    case five = 5
    case ten = 10

    var id: Int { rawValue }
}

enum ScreenCaptureRecordingFormatters {
    /// Monospaced `MM:SS` readout for the floating recording HUD.
    static func elapsed(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    /// Unique filename with the requested extension, never colliding with `existing`.
    static func uniqueFilename(base: String, ext: String, existing: Set<String>) -> String {
        let first = "\(base).\(ext)"
        if !existing.contains(first) { return first }
        var index = 2
        while existing.contains("\(base) (\(index)).\(ext)") { index += 1 }
        return "\(base) (\(index)).\(ext)"
    }
}
