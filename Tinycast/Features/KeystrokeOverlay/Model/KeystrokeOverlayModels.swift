import Foundation

enum KeystrokeCaptureMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case shortcutsOnly
    case allKeystrokes

    var id: Self { self }

    var title: String {
        switch self {
        case .shortcutsOnly: return String(localized: "Shortcuts Only")
        case .allKeystrokes: return String(localized: "All Keystrokes")
        }
    }
}

enum KeystrokeOverlayTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case liquidGlass
    case keycaps
    case minimalPill

    var id: Self { self }

    var title: String {
        switch self {
        case .liquidGlass: return String(localized: "Liquid Glass")
        case .keycaps: return String(localized: "Keycaps")
        case .minimalPill: return String(localized: "Minimal Pill")
        }
    }
}

enum KeystrokeOverlaySize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small
    case medium
    case large

    var id: Self { self }

    var title: String {
        switch self {
        case .small: return String(localized: "Small")
        case .medium: return String(localized: "Medium")
        case .large: return String(localized: "Large")
        }
    }

    var scaleFactor: Double {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.28
        }
    }
}

enum KeystrokeOverlayAnchor: String, CaseIterable, Identifiable, Codable, Sendable {
    case bottomLeft
    case bottomCenter
    case bottomRight
    case topLeft
    case topCenter
    case topRight

    var id: Self { self }

    var title: String {
        switch self {
        case .bottomLeft: return String(localized: "Bottom Left")
        case .bottomCenter: return String(localized: "Bottom Center")
        case .bottomRight: return String(localized: "Bottom Right")
        case .topLeft: return String(localized: "Top Left")
        case .topCenter: return String(localized: "Top Center")
        case .topRight: return String(localized: "Top Right")
        }
    }

    var isTop: Bool {
        switch self {
        case .topLeft, .topCenter, .topRight: return true
        case .bottomLeft, .bottomCenter, .bottomRight: return false
        }
    }
}

enum KeystrokeOverlayDisplayTarget: String, CaseIterable, Identifiable, Codable, Sendable {
    case active
    case primary

    var id: Self { self }

    var title: String {
        switch self {
        case .active: return String(localized: "Active Display")
        case .primary: return String(localized: "Primary Display")
        }
    }
}

/// Normalized position (0...1) inside the display's visible frame so layout survives resolution swaps.
struct KeystrokeCustomOrigin: Codable, Equatable, Sendable {
    var x: Double
    var y: Double

    var clamped: Self {
        Self(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }
}

struct KeystrokeModifiers: OptionSet, Hashable, Codable, Sendable {
    let rawValue: UInt8

    static let command = Self(rawValue: 1 << 0)
    static let control = Self(rawValue: 1 << 1)
    static let option = Self(rawValue: 1 << 2)
    static let shift = Self(rawValue: 1 << 3)
    static let function = Self(rawValue: 1 << 4)

    var hasCommandingModifier: Bool {
        !isDisjoint(with: [.command, .control, .option])
    }

    /// Canonical Apple order: Control, Option, Shift, Command (with Globe/Fn first when explicit).
    var canonicalSymbols: [String] {
        var result: [String] = []
        if contains(.function) { result.append("🌐") }
        if contains(.control) { result.append("⌃") }
        if contains(.option) { result.append("⌥") }
        if contains(.shift) { result.append("⇧") }
        if contains(.command) { result.append("⌘") }
        return result
    }
}

enum KeystrokeMouseButton: String, Hashable, Codable, Sendable {
    case left
    case right
    case other
}

enum KeystrokeInputEvent: Equatable, Sendable {
    case keyDown(
        keyCode: UInt16,
        modifiers: KeystrokeModifiers,
        characters: String?,
        charactersIgnoringModifiers: String?)
    case mouseClick(
        button: KeystrokeMouseButton,
        clickCount: Int,
        modifiers: KeystrokeModifiers)
}

struct KeycapToken: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case modifier
        case specialKey
        case character
        case mouse
    }

    let kind: Kind
    let label: String
    let sfSymbol: String?
    let isWide: Bool

    init(kind: Kind, label: String, sfSymbol: String? = nil, isWide: Bool = false) {
        self.kind = kind
        self.label = label
        self.sfSymbol = sfSymbol
        self.isWide = isWide
    }
}

struct KeystrokeOverlayConfig: Equatable, Sendable {
    static let lingerRange: ClosedRange<Double> = 0.8...4.0
    static let opacityRange: ClosedRange<Double> = 0.4...1.0
    static let maxLinesRange: ClosedRange<Int> = 1...5

    var captureMode: KeystrokeCaptureMode = .shortcutsOnly
    var lingerDuration: Double = 1.8
    var maxLines: Int = 3
    var showMouseClicks: Bool = false
    var excludedBundleIDs: [String] = KeystrokeExclusionPolicy.defaultExcludedBundleIDs
    var coalesceGap: Double = 0.65
    var repeatGap: Double = 1.2
    var maxTypedCharacters: Int = 32

    var clampedLingerDuration: Double {
        min(max(lingerDuration, Self.lingerRange.lowerBound), Self.lingerRange.upperBound)
    }

    var clampedMaxLines: Int {
        min(max(maxLines, Self.maxLinesRange.lowerBound), Self.maxLinesRange.upperBound)
    }

    static func clampOpacity(_ value: Double) -> Double {
        min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }

    static func clampLingerDuration(_ value: Double) -> Double {
        min(max(value, lingerRange.lowerBound), lingerRange.upperBound)
    }

    static func clampMaxLines(_ value: Int) -> Int {
        min(max(value, maxLinesRange.lowerBound), maxLinesRange.upperBound)
    }
}
