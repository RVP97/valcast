import Foundation

/// Per-emoji tone picks over the global default; a remembered `.none` means the yellow glyph.
struct EmojiToneMemory: Equatable, Sendable {
    /// Only bounds a malformed or hand-edited file; there are a few hundred tone-capable emoji.
    static let cap = 1_000

    private(set) var choices: [String: EmojiSkinTone] = [:]

    func tone(for entry: EmojiEntry, default fallback: EmojiSkinTone) -> EmojiSkinTone {
        guard entry.supportsSkinTone else { return .none }
        return choices[entry.glyph] ?? fallback
    }

    func display(_ entry: EmojiEntry, default fallback: EmojiSkinTone) -> String {
        entry.display(tone: tone(for: entry, default: fallback))
    }

    /// False for an emoji without tones, which has nothing to remember.
    @discardableResult
    mutating func remember(_ tone: EmojiSkinTone, for entry: EmojiEntry) -> Bool {
        guard entry.supportsSkinTone, choices[entry.glyph] != tone else { return false }
        guard choices[entry.glyph] != nil || choices.count < Self.cap else { return false }
        choices[entry.glyph] = tone
        return true
    }

    /// Unknown tone names are dropped, so a file from a newer build loses only what it adds.
    static func decode(_ data: Data) -> Self {
        guard let raw = try? JSONDecoder().decode([String: String].self, from: data) else {
            return Self()
        }
        var choices: [String: EmojiSkinTone] = [:]
        for (glyph, name) in raw where !glyph.isEmpty && choices.count < cap {
            if let tone = EmojiSkinTone(rawValue: name) { choices[glyph] = tone }
        }
        return Self(choices: choices)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(choices.mapValues(\.rawValue))
    }
}

/// The variant strip's keyboard model: six cells, ←/→ clamped at the ends.
enum EmojiToneStrip {
    static let tones = EmojiSkinTone.allCases

    static func index(of tone: EmojiSkinTone) -> Int {
        tones.firstIndex(of: tone) ?? 0
    }

    static func step(_ index: Int, by delta: Int) -> Int {
        min(max(index + delta, 0), tones.count - 1)
    }
}

/// The open variant strip: which cell it belongs to, and which of the six tones is highlighted.
struct EmojiToneStripState: Equatable {
    let glyph: String
    /// The flat grid index it opened on; the strip is shown only while the selection stays there.
    let index: Int
    var toneIndex: Int

    var tone: EmojiSkinTone { EmojiToneStrip.tones[toneIndex] }
}
