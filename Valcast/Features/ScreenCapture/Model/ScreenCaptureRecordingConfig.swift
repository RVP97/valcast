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

/// The voice a recording takes, stored as a device's unique ID so a choice survives a restart.
enum ScreenCaptureMicrophone: Hashable, Sendable, RawRepresentable {
    case off
    case systemDefault
    case device(String)

    init(rawValue: String) {
        switch rawValue {
        case "", "off": self = .off
        case "default": self = .systemDefault
        default: self = .device(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .off: "off"
        case .systemDefault: "default"
        case .device(let id): id
        }
    }
}

/// Recordings kept only on the clipboard live in Valcast's own folder, since Clipboard History
/// skips temporary files, and are deleted once a week old.
enum ScreenCaptureUnsavedRecordings {
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60

    static func expired(_ folders: [(url: URL, created: Date)], now: Date) -> [URL] {
        folders.filter { now.timeIntervalSince($0.created) > lifetime }.map(\.url)
    }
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
