import Foundation

/// This channel's own link scheme: `valcast`, or `valcast-dev` for Debug. Set in project.yml.
enum AppURLScheme {
    static let current: String = {
        guard let scheme = Bundle.main.object(forInfoDictionaryKey: "ValcastURLScheme") as? String
        else { preconditionFailure("Info.plist must name ValcastURLScheme") }
        return scheme
    }()
}
