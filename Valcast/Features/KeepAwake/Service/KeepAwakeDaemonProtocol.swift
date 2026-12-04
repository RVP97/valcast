import Foundation

enum KeepAwakeDaemonConfig {
    static let plistSuffix = ".keepawake.plist"
    static let machServiceSuffix = ".keepawake"

    static var currentBundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.rovapin.valcast"
    }

    static var plistName: String {
        currentBundleIdentifier + plistSuffix
    }

    static var machServiceName: String {
        currentBundleIdentifier + machServiceSuffix
    }
}

/// Minimal privileged XPC contract: only toggles or reads `pmset` `disablesleep`.
@objc(KeepAwakeDaemonProtocol)
protocol KeepAwakeDaemonProtocol {
    func setSleepDisabled(_ disabled: Bool, reply: @escaping @Sendable (Bool, String?) -> Void)
    func readSleepDisabled(reply: @escaping @Sendable (NSNumber?, String?) -> Void)
}
