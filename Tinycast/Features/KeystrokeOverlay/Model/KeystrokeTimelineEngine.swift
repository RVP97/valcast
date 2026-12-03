import Foundation

struct KeystrokeOverlayLine: Identifiable, Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case shortcut([KeycapToken])
        case typedText(String)
        case mouse([KeycapToken])
    }

    let id: UUID
    var content: Content
    var repeatCount: Int
    let createdAt: TimeInterval
    var updatedAt: TimeInterval
    var expiresAt: TimeInterval
    let fadeDuration: TimeInterval

    var accessibleText: String {
        let base: String
        switch content {
        case .shortcut(let tokens), .mouse(let tokens):
            base = tokens.map(\.label).joined(separator: " ")
        case .typedText(let text):
            base = text
        }
        return repeatCount > 1 ? "\(base) ×\(repeatCount)" : base
    }

    func opacity(at now: TimeInterval) -> Double {
        guard now < expiresAt else { return 0 }
        let fadeStart = expiresAt - fadeDuration
        guard now > fadeStart, fadeDuration > 0 else { return 1 }
        let remaining = (expiresAt - now) / fadeDuration
        return min(max(remaining, 0), 1)
    }
}

struct KeystrokeTimelineEngine: Equatable, Sendable {
    static let defaultFadeDuration: TimeInterval = 0.28

    private(set) var lines: [KeystrokeOverlayLine] = []

    @discardableResult
    mutating func ingest(
        _ event: KeystrokeInputEvent,
        secureInputEnabled: Bool,
        frontmostBundleID: String?,
        at now: TimeInterval,
        config: KeystrokeOverlayConfig
    ) -> Bool {
        guard
            !KeystrokeExclusionPolicy.shouldSuppress(
                secureInputEnabled: secureInputEnabled,
                frontmostBundleID: frontmostBundleID,
                excludedBundleIDs: config.excludedBundleIDs)
        else { return false }

        pruneExpired(at: now)
        let linger = config.clampedLingerDuration
        let maxLines = config.clampedMaxLines

        switch event {
        case .mouseClick(let button, let clickCount, let modifiers):
            guard config.showMouseClicks,
                KeystrokeGlyphFormatter.shouldShowMouseBadge(
                    button: button, clickCount: clickCount, modifiers: modifiers)
            else { return false }
            let tokens = KeystrokeGlyphFormatter.mouseTokens(
                button: button, clickCount: clickCount, modifiers: modifiers)
            appendOrRepeat(
                content: .mouse(tokens), at: now, linger: linger, repeatGap: config.repeatGap,
                maxLines: maxLines)
            return true

        case .keyDown(let keyCode, let modifiers, let characters, let charactersIgnoringModifiers):
            let isShortcut = KeystrokeGlyphFormatter.isShortcut(keyCode: keyCode, modifiers: modifiers)
            if config.captureMode == .shortcutsOnly, !isShortcut {
                return false
            }

            if isShortcut {
                guard
                    let tokens = KeystrokeGlyphFormatter.shortcutTokens(
                        keyCode: keyCode, modifiers: modifiers, characters: characters,
                        charactersIgnoringModifiers: charactersIgnoringModifiers)
                else { return false }
                appendOrRepeat(
                    content: .shortcut(tokens), at: now, linger: linger, repeatGap: config.repeatGap,
                    maxLines: maxLines)
                return true
            }

            guard let typed = KeystrokeGlyphFormatter.typedCharacter(keyCode: keyCode, characters: characters)
            else { return false }
            appendTypedText(
                typed, at: now, linger: linger, coalesceGap: config.coalesceGap,
                maxCharacters: config.maxTypedCharacters, maxLines: maxLines)
            return true
        }
    }

    @discardableResult
    mutating func pruneExpired(at now: TimeInterval) -> Bool {
        let before = lines.count
        lines.removeAll { $0.expiresAt <= now }
        return lines.count != before
    }

    mutating func clear() {
        lines.removeAll()
    }

    func nextExpirationTime() -> TimeInterval? {
        lines.map(\.expiresAt).min()
    }

    static func sampleLines(at now: TimeInterval, lingerDuration: Double) -> [KeystrokeOverlayLine] {
        let expires = now + lingerDuration
        return [
            KeystrokeOverlayLine(
                id: UUID(),
                content: .shortcut([
                    KeycapToken(kind: .modifier, label: "⇧", sfSymbol: "shift"),
                    KeycapToken(kind: .modifier, label: "⌘", sfSymbol: "command"),
                    KeycapToken(kind: .character, label: "P")
                ]),
                repeatCount: 1,
                createdAt: now,
                updatedAt: now,
                expiresAt: expires,
                fadeDuration: defaultFadeDuration),
            KeystrokeOverlayLine(
                id: UUID(),
                content: .shortcut([
                    KeycapToken(kind: .specialKey, label: "↓", sfSymbol: "arrow.down")
                ]),
                repeatCount: 3,
                createdAt: now,
                updatedAt: now,
                expiresAt: expires,
                fadeDuration: defaultFadeDuration)
        ]
    }

    private mutating func appendOrRepeat(
        content: KeystrokeOverlayLine.Content,
        at now: TimeInterval,
        linger: TimeInterval,
        repeatGap: TimeInterval,
        maxLines: Int
    ) {
        if var last = lines.last, last.content == content, (now - last.updatedAt) <= repeatGap {
            last.repeatCount += 1
            last.updatedAt = now
            last.expiresAt = now + linger
            lines[lines.count - 1] = last
            return
        }
        lines.append(
            KeystrokeOverlayLine(
                id: UUID(),
                content: content,
                repeatCount: 1,
                createdAt: now,
                updatedAt: now,
                expiresAt: now + linger,
                fadeDuration: Self.defaultFadeDuration))
        trimToMaxLines(maxLines)
    }

    private mutating func appendTypedText(
        _ text: String,
        at now: TimeInterval,
        linger: TimeInterval,
        coalesceGap: TimeInterval,
        maxCharacters: Int,
        maxLines: Int
    ) {
        if var last = lines.last,
            case .typedText(let existing) = last.content,
            (now - last.updatedAt) <= coalesceGap,
            existing.count + text.count <= maxCharacters
        {
            last.content = .typedText(existing + text)
            last.updatedAt = now
            last.expiresAt = now + linger
            lines[lines.count - 1] = last
            return
        }
        lines.append(
            KeystrokeOverlayLine(
                id: UUID(),
                content: .typedText(text),
                repeatCount: 1,
                createdAt: now,
                updatedAt: now,
                expiresAt: now + linger,
                fadeDuration: Self.defaultFadeDuration))
        trimToMaxLines(maxLines)
    }

    private mutating func trimToMaxLines(_ maxLines: Int) {
        guard lines.count > maxLines else { return }
        lines.removeFirst(lines.count - maxLines)
    }
}
