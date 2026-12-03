import Foundation

/// Action taken when a tracked application has been inactive past its timeout.
enum IdleAppAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case hide
    case quit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hide: String(localized: "Hide")
        case .quit: String(localized: "Quit")
        }
    }

    var symbol: String {
        switch self {
        case .hide: "eye.slash"
        case .quit: "xmark.circle"
        }
    }
}

/// Per-application idle automation rule.
struct IdleAppRule: Codable, Equatable, Identifiable, Sendable {
    let bundleID: String
    var action: IdleAppAction
    var idleMinutes: Int
    var isEnabled: Bool

    var id: String { Self.normalizeBundleID(bundleID) }

    var timeoutInterval: TimeInterval { TimeInterval(idleMinutes * 60) }

    init(
        bundleID: String,
        action: IdleAppAction = .hide,
        idleMinutes: Int = 15,
        isEnabled: Bool = true
    ) {
        self.bundleID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.action = action
        self.idleMinutes = IdleAppsBounds.clampedMinutes(idleMinutes)
        self.isEnabled = isEnabled
    }

    static func normalizeBundleID(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Validated bounds, presets, and duration formatting for Idle Apps rules.
enum IdleAppsBounds {
    static let minuteRange = 1...1440
    static let presetMinutes = [5, 10, 15, 30, 60, 120]
    static let protectionRecheckInterval: TimeInterval = 60

    static func clampedMinutes(_ minutes: Int) -> Int {
        min(max(minutes, minuteRange.lowerBound), minuteRange.upperBound)
    }

    static func sanitizedRules(
        _ rules: [IdleAppRule],
        excludingBundleID: String? = nil
    ) -> [IdleAppRule] {
        let excluded = excludingBundleID.map(IdleAppRule.normalizeBundleID)
        var seen: Set<String> = []
        var clean: [IdleAppRule] = []
        for rule in rules {
            let trimmed = rule.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = trimmed.lowercased()
            guard !normalized.isEmpty, normalized != excluded, seen.insert(normalized).inserted else {
                continue
            }
            clean.append(
                IdleAppRule(
                    bundleID: trimmed,
                    action: rule.action,
                    idleMinutes: clampedMinutes(rule.idleMinutes),
                    isEnabled: rule.isEnabled))
        }
        return clean
    }

    static func formatTimeout(minutes: Int, locale: Locale = .current) -> String {
        Duration.seconds(clampedMinutes(minutes) * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    }

    static func formatElapsed(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let clamped = max(0, seconds)
        if clamped < 60 {
            return Duration.seconds(Int(clamped.rounded(.down))).formatted(
                .units(allowed: [.seconds], width: .narrow).locale(locale))
        }
        let wholeMinutes = Int(clamped / 60)
        return Duration.seconds(wholeMinutes * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow).locale(locale))
    }

    static func formatRemaining(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let clamped = max(1, seconds)
        if clamped < 60 {
            return Duration.seconds(Int(clamped.rounded(.up))).formatted(
                .units(allowed: [.seconds], width: .narrow).locale(locale))
        }
        let roundedMinutes = Int((clamped / 60).rounded(.up))
        return Duration.seconds(roundedMinutes * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow).locale(locale))
    }
}
