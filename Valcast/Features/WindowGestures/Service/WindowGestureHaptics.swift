import AppKit

@MainActor
enum WindowGestureHaptics {
    enum Feedback {
        case zoneChange
        case strongThreshold
        case commit
        case destructiveCommit
        case cancel
    }

    static func perform(_ feedback: Feedback, enabled: Bool) {
        guard enabled else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern =
            switch feedback {
            case .zoneChange, .commit: .alignment
            case .strongThreshold, .destructiveCommit: .levelChange
            case .cancel: .generic
            }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
