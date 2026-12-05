import AppKit
import Carbon.HIToolbox

/// Types text into another app one key at a time, for fields that block pasting.
@MainActor
final class KeystrokeTyper {
    /// Slow enough that a web page's key handlers keep up, fast enough that a paragraph is seconds.
    private static let keystrokeInterval = Duration.milliseconds(12)
    private static let pollInterval = Duration.milliseconds(20)
    private static let activationAttempts = 50
    private static let modifierReleaseAttempts = 100
    private static let heldModifiers: CGEventFlags = [
        .maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn,
    ]

    private var task: Task<Void, Never>?
    private var escapeMonitor: Any?

    var isTyping: Bool { task != nil }

    func cancel() {
        task?.cancel()
        finish()
    }

    func type(_ text: String, into app: NSRunningApplication) {
        cancel()
        let keystrokes = TypedKeystroke.script(for: text)
        guard !keystrokes.isEmpty, Permissions.ensureAccessibility() else { return }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return }
            MainActor.assumeIsolated { self?.cancel() }
        }
        task = Task { [weak self] in
            await self?.run(keystrokes, into: app)
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    private func finish() {
        task = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    private func run(_ keystrokes: [TypedKeystroke], into app: NSRunningApplication) async {
        app.activate()
        guard await poll(attempts: Self.activationAttempts, until: { Self.isFrontmost(app) }) else {
            return
        }
        // A chord's keys are still down; typing under ⌘ or ⌃ would fire the app's shortcuts.
        _ = await poll(attempts: Self.modifierReleaseAttempts) {
            CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: Self.heldModifiers)
        }
        for keystroke in keystrokes {
            guard !Task.isCancelled, Self.isFrontmost(app), Permissions.isAccessibilityTrusted(),
                let events = Self.events(for: keystroke)
            else { return }
            for event in events { event.postToPid(app.processIdentifier) }
            guard await sleep(Self.keystrokeInterval) else { return }
        }
    }

    private static func events(for keystroke: TypedKeystroke) -> [CGEvent]? {
        switch keystroke {
        case .text(let chunk): SyntheticKeyEvent.unicode(chunk)
        case .returnKey: SyntheticKeyEvent.key(CGKeyCode(kVK_Return))
        case .tab: SyntheticKeyEvent.key(CGKeyCode(kVK_Tab))
        }
    }

    private static func isFrontmost(_ app: NSRunningApplication) -> Bool {
        !app.isTerminated
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    private func poll(attempts: Int, until condition: () -> Bool) async -> Bool {
        for _ in 0..<attempts {
            if condition() { return true }
            guard await sleep(Self.pollInterval) else { return false }
        }
        return condition()
    }

    private func sleep(_ duration: Duration) async -> Bool {
        do {
            try await Task.sleep(for: duration)
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}
