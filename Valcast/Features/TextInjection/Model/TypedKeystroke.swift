import Foundation

/// One synthetic key press: text the key produces, or a key whose meaning is the key itself.
enum TypedKeystroke: Equatable, Sendable {
    case text([UInt16])
    case returnKey
    case tab

    /// One press per character, the cadence a field that refuses a paste still has to accept.
    static func script(for text: String) -> [TypedKeystroke] {
        var keystrokes: [TypedKeystroke] = []
        keystrokes.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "\r\n", "\n", "\r": keystrokes.append(.returnKey)
            case "\t": keystrokes.append(.tab)
            default:
                for chunk in UnicodeTypingChunk.split(String(character)) {
                    keystrokes.append(.text(chunk))
                }
            }
        }
        return keystrokes
    }
}

/// Blink keeps one key event's text in a fixed four-unit array, so Chromium drops everything past it.
enum UnicodeTypingChunk {
    static let maxUTF16Units = 4

    /// Split on scalar boundaries: a lone surrogate half is not text, and a scalar always fits four.
    static func split(_ text: String) -> [[UInt16]] {
        var chunks: [[UInt16]] = []
        var current: [UInt16] = []
        current.reserveCapacity(maxUTF16Units)
        for scalar in text.unicodeScalars {
            if current.count + UTF16.width(scalar) > maxUTF16Units {
                chunks.append(current)
                current = []
            }
            UTF16.encode(scalar) { current.append($0) }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}
