import Foundation

/// The closed notch's agent face: one expression for every session the notch follows.
enum NotchAgentMood: String, CaseIterable, Equatable, Sendable {
    case idle
    case working
    case needsYou
    case done
    case error

    /// Strongest first: anything blocked on the user outranks a failure, then work, then news.
    static func resolve(
        sessions: Int, needsYou: Int, working: Int, recentlyFailed: Int, recentlyDone: Int
    ) -> NotchAgentMood? {
        guard sessions > 0 else { return nil }
        if needsYou > 0 { return .needsYou }
        if recentlyFailed > 0 { return .error }
        if working > 0 { return .working }
        if recentlyDone > 0 { return .done }
        return .idle
    }

    /// Only these loop; the rest settle after one spring, so a resting face costs no frames.
    var loops: Bool {
        switch self {
        case .working, .needsYou: true
        case .idle, .done, .error: false
        }
    }

    /// A resting face yields the wing to every other live activity.
    var priority: Int {
        switch self {
        case .needsYou: 50
        case .error: 42
        case .working: 25
        case .done: 15
        case .idle: 5
        }
    }
}

/// Eye, mouth and brow shape for one mood, in unit fractions of the face's own size.
struct NotchAgentExpression: Equatable, Sendable {
    /// 1 is open, 0 is a closed line.
    var eyeOpenness: Double
    /// Positive curves the mouth up into a smile, negative into a frown.
    var mouthCurve: Double
    var mouthWidth: Double
    /// Positive raises the brows' inner ends, negative furrows them.
    var browTilt: Double

    static func of(_ mood: NotchAgentMood) -> NotchAgentExpression {
        switch mood {
        case .idle: NotchAgentExpression(eyeOpenness: 0.55, mouthCurve: 0.1, mouthWidth: 0.32, browTilt: 0)
        case .working: NotchAgentExpression(eyeOpenness: 0.85, mouthCurve: 0, mouthWidth: 0.24, browTilt: -0.3)
        case .needsYou: NotchAgentExpression(eyeOpenness: 1, mouthCurve: -0.05, mouthWidth: 0.2, browTilt: 0.6)
        case .done: NotchAgentExpression(eyeOpenness: 0.35, mouthCurve: 0.9, mouthWidth: 0.46, browTilt: 0.2)
        case .error: NotchAgentExpression(eyeOpenness: 0.8, mouthCurve: -0.8, mouthWidth: 0.36, browTilt: -0.7)
        }
    }
}
