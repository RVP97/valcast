import Foundation

enum WindowDimmerPolicy {
    static let defaultOpacity: Double = 0.38
    static let minOpacity: Double = 0.12
    static let maxOpacity: Double = 0.78
    static let step: Double = 0.08

    static let excludedBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.Spotlight",
        "com.apple.notificationcenterui",
        "com.apple.loginwindow",
        "com.apple.ControlCenter"
    ]

    static func clamp(_ opacity: Double) -> Double {
        min(max(opacity, minOpacity), maxOpacity)
    }

    static func stepped(from opacity: Double, delta: Double) -> Double {
        clamp((opacity + delta * step).roundedToHundredths)
    }

    static func shouldDimBehind(bundleID: String?, ownBundleID: String?) -> Bool {
        guard let bundleID else { return false }
        if let ownBundleID, bundleID == ownBundleID { return false }
        return !excludedBundleIDs.contains(bundleID)
    }
}

private extension Double {
    var roundedToHundredths: Double { (self * 100).rounded() / 100 }
}
