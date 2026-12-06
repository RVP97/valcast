import Foundation

/// One app's mixer setting. Neutral (100%, unmuted) means no tap exists for it at all.
struct NotchAppVolumeLevel: Codable, Equatable, Hashable, Sendable {
    static let maximumGain = 2.0
    static let neutral = NotchAppVolumeLevel(gain: 1, isMuted: false)
    /// A drag that lands this close to 100% means "back to normal", which also drops the tap.
    static let neutralSnap = 0.04

    let gain: Double
    let isMuted: Bool

    init(gain: Double, isMuted: Bool) {
        self.gain = Self.snapped(gain)
        self.isMuted = isMuted
    }

    var isNeutral: Bool { !isMuted && gain == 1 }

    var route: NotchAudioRoute {
        if isMuted || gain == 0 { return .mute }
        return gain == 1 ? .passthrough : .gain(gain)
    }

    var percent: Int { Int((gain * 100).rounded()) }

    func withGain(_ newGain: Double) -> NotchAppVolumeLevel {
        NotchAppVolumeLevel(gain: newGain, isMuted: isMuted)
    }

    func togglingMute() -> NotchAppVolumeLevel {
        NotchAppVolumeLevel(gain: gain, isMuted: !isMuted)
    }

    /// Clamps to 0…200%, rounds to whole percents, and snaps the neutral band to exactly 1.
    static func snapped(_ gain: Double) -> Double {
        guard gain.isFinite else { return 1 }
        let clamped = min(maximumGain, max(0, gain))
        if abs(clamped - 1) < neutralSnap { return 1 }
        return (clamped * 100).rounded() / 100
    }

    private enum CodingKeys: String, CodingKey {
        case gain
        case isMuted = "muted"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let gain = try container.decodeIfPresent(Double.self, forKey: .gain) ?? 1
        let muted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        self.init(gain: gain, isMuted: muted)
    }
}

/// What the mixer does to one app's audio.
enum NotchAudioRoute: Equatable, Sendable {
    case passthrough
    case mute
    case gain(Double)
}

/// The on-disk shape of every app's level, keyed by bundle ID; neutral entries are never stored.
enum NotchAppVolumeFile {
    /// Bounds a malformed or hand-edited file; nobody adjusts this many apps by hand.
    static let cap = 512

    static func decode(_ data: Data) -> [String: NotchAppVolumeLevel] {
        guard let stored = try? JSONDecoder().decode([String: NotchAppVolumeLevel].self, from: data)
        else { return [:] }
        return normalized(stored)
    }

    static func encode(_ levels: [String: NotchAppVolumeLevel]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(normalized(levels))
    }

    static func normalized(_ levels: [String: NotchAppVolumeLevel]) -> [String: NotchAppVolumeLevel] {
        var result: [String: NotchAppVolumeLevel] = [:]
        for bundleID in levels.keys.sorted() {
            guard let level = levels[bundleID], !level.isNeutral, isValidBundleID(bundleID) else {
                continue
            }
            result[bundleID] = level
            if result.count == cap { break }
        }
        return result
    }

    static func isValidBundleID(_ bundleID: String) -> Bool {
        !bundleID.isEmpty && bundleID.count <= 255 && !bundleID.contains(where: \.isWhitespace)
    }
}
