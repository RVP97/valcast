import AppKit

@MainActor
enum WindowGestureHaptics {
    enum Feedback {
        case zoneChange
        case strongThreshold
        case commit
    }

    static func perform(_ feedback: Feedback, enabled: Bool) {
        guard enabled else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern =
            switch feedback {
            case .zoneChange: .alignment
            case .strongThreshold: .levelChange
            case .commit: .generic
            }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
