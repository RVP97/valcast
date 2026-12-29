import Foundation

struct MediaOptimizationOutcome: Equatable, Sendable {
    let originalBytes: Int
    let optimizedBytes: Int
    let formatName: String

    var savedBytes: Int { max(0, originalBytes - optimizedBytes) }

    var savedPercent: Int {
        guard originalBytes > 0, optimizedBytes < originalBytes else { return 0 }
        return Int((Double(originalBytes - optimizedBytes) / Double(originalBytes) * 100).rounded())
    }

    var isWorthKeeping: Bool {
        savedBytes >= MediaOptimizationPolicy.minimumSavedBytes
            && savedPercent >= MediaOptimizationPolicy.minimumSavedPercent
    }

    func hudSummary(locale: Locale = .current) -> String {
        let before = Int64(originalBytes).formatted(.byteCount(style: .file).locale(locale))
        let after = Int64(optimizedBytes).formatted(.byteCount(style: .file).locale(locale))
        return String(localized: "Optimized \(before) → \(after) (−\(savedPercent)%)")
    }
}

enum MediaOptimizationPolicy {
    /// Skip tiny icons or thumbnails where re-encoding saves negligible space.
    static let minimumInputBytes = 24 * 1024
    static let minimumSavedBytes = 8 * 1024
    static let minimumSavedPercent = 10
    static let defaultJPEGQuality: Double = 0.82

    static func shouldAttempt(byteCount: Int) -> Bool {
        byteCount >= minimumInputBytes
    }
}
