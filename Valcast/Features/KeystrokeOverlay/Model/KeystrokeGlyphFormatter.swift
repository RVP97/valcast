import Foundation

enum KeystrokeGlyphFormatter {
    private struct SpecialKey {
        let label: String
        let sfSymbol: String?
        let isWide: Bool
        let impliesFunctionFlag: Bool
    }

    static let spaceKeyCode: UInt16 = 0x31

    static func isSpecialKey(_ keyCode: UInt16) -> Bool {
        specialKeys[keyCode] != nil
    }

    static func isShortcut(keyCode: UInt16, modifiers: KeystrokeModifiers) -> Bool {
        if modifiers.hasCommandingModifier { return true }
        return isSpecialKey(keyCode)
    }

    /// Strips the implicit Fn flag macOS attaches to arrow, navigation, and function keys.
    static func normalizedModifiers(_ modifiers: KeystrokeModifiers, keyCode: UInt16) -> KeystrokeModifiers {
        guard specialKeys[keyCode]?.impliesFunctionFlag == true else { return modifiers }
        return modifiers.subtracting(.function)
    }

    static func modifierTokens(for modifiers: KeystrokeModifiers) -> [KeycapToken] {
        var tokens: [KeycapToken] = []
        if modifiers.contains(.function) {
            tokens.append(KeycapToken(kind: .modifier, label: "🌐", sfSymbol: "globe"))
        }
        if modifiers.contains(.control) {
            tokens.append(KeycapToken(kind: .modifier, label: "⌃", sfSymbol: "control"))
        }
        if modifiers.contains(.option) {
            tokens.append(KeycapToken(kind: .modifier, label: "⌥", sfSymbol: "option"))
        }
        if modifiers.contains(.shift) {
            tokens.append(KeycapToken(kind: .modifier, label: "⇧", sfSymbol: "shift"))
        }
        if modifiers.contains(.command) {
            tokens.append(KeycapToken(kind: .modifier, label: "⌘", sfSymbol: "command"))
        }
        return tokens
    }

    static func shortcutTokens(
        keyCode: UInt16,
        modifiers: KeystrokeModifiers,
        characters: String?,
        charactersIgnoringModifiers: String?
    ) -> [KeycapToken]? {
        let cleanedModifiers = normalizedModifiers(modifiers, keyCode: keyCode)
        var tokens = modifierTokens(for: cleanedModifiers)

        if let special = specialKeys[keyCode] {
            tokens.append(
                KeycapToken(
                    kind: .specialKey, label: special.label, sfSymbol: special.sfSymbol,
                    isWide: special.isWide))
            return tokens
        }

        if keyCode == spaceKeyCode {
            tokens.append(
                KeycapToken(kind: .specialKey, label: String(localized: "Space"), isWide: true))
            return tokens
        }

        guard
            let base = resolveKeyLabel(
                keyCode: keyCode,
                characters: characters,
                charactersIgnoringModifiers: charactersIgnoringModifiers)
        else { return nil }

        tokens.append(KeycapToken(kind: .character, label: base))
        return tokens
    }

    /// Extracts printable prose for All Keystrokes mode, returning nil for control-only scalars.
    static func typedCharacter(keyCode: UInt16, characters: String?) -> String? {
        if keyCode == spaceKeyCode { return " " }
        guard let characters, !characters.isEmpty else { return nil }
        let filtered = String(
            characters.unicodeScalars.filter { scalar in
                scalar.value >= 0x20 && scalar.value != 0x7F
                    && !(0xF700...0xF8FF).contains(scalar.value)
            })
        return filtered.isEmpty ? nil : filtered
    }

    static func shouldShowMouseBadge(
        button: KeystrokeMouseButton,
        clickCount: Int,
        modifiers: KeystrokeModifiers
    ) -> Bool {
        if !modifiers.isEmpty { return true }
        if button != .left { return true }
        return clickCount >= 2
    }

    static func mouseTokens(
        button: KeystrokeMouseButton,
        clickCount: Int,
        modifiers: KeystrokeModifiers
    ) -> [KeycapToken] {
        var tokens = modifierTokens(for: modifiers)
        let label: String
        switch button {
        case .right:
            label = String(localized: "Right Click")
        case .other:
            label = String(localized: "Middle Click")
        case .left:
            if clickCount >= 3 {
                label = String(localized: "Triple Click")
            } else if clickCount == 2 {
                label = String(localized: "Double Click")
            } else {
                label = String(localized: "Click")
            }
        }
        tokens.append(
            KeycapToken(
                kind: .mouse, label: label, sfSymbol: "computermouse.fill", isWide: true))
        return tokens
    }

    private static func resolveKeyLabel(
        keyCode: UInt16,
        characters: String?,
        charactersIgnoringModifiers: String?
    ) -> String? {
        if let candidate = printableLabel(from: charactersIgnoringModifiers) {
            return candidate.uppercased()
        }
        if let fallback = ansiKeyLabels[keyCode] {
            return fallback
        }
        if let candidate = printableLabel(from: characters) {
            return candidate.uppercased()
        }
        return nil
    }

    private static func printableLabel(from text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        let cleaned = String(
            text.unicodeScalars.filter { scalar in
                scalar.value > 0x20 && scalar.value != 0x7F
                    && !(0xF700...0xF8FF).contains(scalar.value)
            })
        return cleaned.isEmpty ? nil : cleaned
    }

    private static let specialKeys: [UInt16: SpecialKey] = [
        0x24: SpecialKey(label: "⏎", sfSymbol: "return", isWide: true, impliesFunctionFlag: false),
        0x4C: SpecialKey(label: "⌤", sfSymbol: "return", isWide: true, impliesFunctionFlag: false),
        0x30: SpecialKey(
            label: "⇥", sfSymbol: "arrow.right.to.line", isWide: true, impliesFunctionFlag: false),
        0x33: SpecialKey(
            label: "⌫", sfSymbol: "delete.left", isWide: true, impliesFunctionFlag: false),
        0x75: SpecialKey(
            label: "⌦", sfSymbol: "delete.right", isWide: true, impliesFunctionFlag: true),
        0x35: SpecialKey(label: "⎋", sfSymbol: "escape", isWide: true, impliesFunctionFlag: false),
        0x7B: SpecialKey(
            label: "←", sfSymbol: "arrow.left", isWide: false, impliesFunctionFlag: true),
        0x7C: SpecialKey(
            label: "→", sfSymbol: "arrow.right", isWide: false, impliesFunctionFlag: true),
        0x7D: SpecialKey(
            label: "↓", sfSymbol: "arrow.down", isWide: false, impliesFunctionFlag: true),
        0x7E: SpecialKey(
            label: "↑", sfSymbol: "arrow.up", isWide: false, impliesFunctionFlag: true),
        0x73: SpecialKey(label: "↖", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x77: SpecialKey(label: "↘", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x74: SpecialKey(label: "⇞", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x79: SpecialKey(label: "⇟", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x72: SpecialKey(label: "Help", sfSymbol: nil, isWide: true, impliesFunctionFlag: true),
        0x7A: SpecialKey(label: "F1", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x78: SpecialKey(label: "F2", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x63: SpecialKey(label: "F3", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x76: SpecialKey(label: "F4", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x60: SpecialKey(label: "F5", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x61: SpecialKey(label: "F6", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x62: SpecialKey(label: "F7", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x64: SpecialKey(label: "F8", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x65: SpecialKey(label: "F9", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x6D: SpecialKey(label: "F10", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x67: SpecialKey(label: "F11", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x6F: SpecialKey(label: "F12", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x69: SpecialKey(label: "F13", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x6B: SpecialKey(label: "F14", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x71: SpecialKey(label: "F15", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x6A: SpecialKey(label: "F16", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x40: SpecialKey(label: "F17", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x4F: SpecialKey(label: "F18", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x50: SpecialKey(label: "F19", sfSymbol: nil, isWide: false, impliesFunctionFlag: true),
        0x5A: SpecialKey(label: "F20", sfSymbol: nil, isWide: false, impliesFunctionFlag: true)
    ]

    /// Fallback ANSI labels when Control/Option turns charactersIgnoringModifiers into control bytes.
    private static let ansiKeyLabels: [UInt16: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G", 0x06: "Z", 0x07: "X",
        0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q", 0x0D: "W", 0x0E: "E", 0x0F: "R", 0x10: "Y",
        0x11: "T", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x16: "6", 0x17: "5", 0x18: "=",
        0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0", 0x1E: "]", 0x1F: "O", 0x20: "U",
        0x21: "[", 0x22: "I", 0x23: "P", 0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K", 0x29: ";",
        0x2A: "\\", 0x2B: ",", 0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".", 0x32: "`"
    ]
}
