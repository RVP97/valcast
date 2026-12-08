import AppKit
import SwiftUI

/// Floating Recording HUD (timer, MP4/GIF badge, pause/resume, restart, stop, cancel).
@MainActor
final class ScreenCaptureRecordingHUDController {
    @Observable
    final class State {
        var elapsed: TimeInterval = 0
        var isPaused = false
        let format: ScreenCaptureRecordingFormat
        let hasMicrophone: Bool

        init(format: ScreenCaptureRecordingFormat, hasMicrophone: Bool) {
            self.format = format
            self.hasMicrophone = hasMicrophone
        }
    }

    private var panel: NSPanel?
    private var timerTask: Task<Void, Never>?
    private var state: State?

    func show(
        format: ScreenCaptureRecordingFormat,
        hasMicrophone: Bool,
        onTogglePause: @escaping (Bool) -> Void,
        onRestart: @escaping () -> Void,
        onStop: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        dismiss()
        let state = State(format: format, hasMicrophone: hasMicrophone)
        self.state = state

        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: hasMicrophone ? 340 : 316, height: 48)
        let origin = CGPoint(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 20)
        let panel = makeFloatingPanel(rect: NSRect(origin: origin, size: size))
        let view = RecordingHUDView(
            state: state,
            onTogglePause: {
                state.isPaused.toggle()
                onTogglePause(state.isPaused)
            },
            onRestart: onRestart,
            onStop: onStop,
            onCancel: onCancel)
        panel.contentView = NSHostingView(rootView: view)
        panel.orderFrontRegardless()
        self.panel = panel

        timerTask = Task { [weak state] in
            var last = ContinuousClock.now
            while !Task.isCancelled, let state {
                try? await Task.sleep(for: .milliseconds(250))
                let now = ContinuousClock.now
                let step = last.duration(to: now)
                last = now
                if !state.isPaused {
                    state.elapsed += Double(step.components.seconds)
                        + Double(step.components.attoseconds) / 1e18
                }
            }
        }
    }

    func dismiss() {
        timerTask?.cancel()
        timerTask = nil
        panel?.orderOut(nil)
        panel = nil
        state = nil
    }
}

/// Floating Scrolling Capture bar (live pixel dimensions, Auto-Scroll toggle, Done, Cancel).
@MainActor
final class ScreenCaptureScrollHUDController {
    private var panel: NSPanel?

    func show(
        session: ScreenCaptureScrollSession,
        onDone: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        dismiss()
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 390, height: 50)
        let origin = CGPoint(x: screen.midX - size.width / 2, y: screen.minY + 34)
        let panel = makeFloatingPanel(rect: NSRect(origin: origin, size: size))
        let view = ScrollHUDView(session: session, onDone: onDone, onCancel: onCancel)
        panel.contentView = NSHostingView(rootView: view)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// Centered countdown pill for Self-Timer captures (3, 2, 1…).
@MainActor
final class ScreenCaptureCountdownHUDController {
    @Observable
    final class State {
        var remaining: Int
        init(remaining: Int) { self.remaining = remaining }
    }

    private var panel: NSPanel?
    private var cancelled = false

    var isRunning: Bool { panel != nil }

    func run(seconds: Int) async -> Bool {
        guard seconds > 0 else { return true }
        cancelled = false
        let state = State(remaining: seconds)
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 148, height: 148)
        let origin = CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        let panel = makeFloatingPanel(rect: NSRect(origin: origin, size: size))
        panel.contentView = NSHostingView(
            rootView: CountdownHUDView(state: state) { [weak self] in self?.cancelled = true })
        panel.orderFrontRegardless()
        self.panel = panel
        defer { dismiss() }

        for tick in stride(from: seconds, through: 1, by: -1) {
            if cancelled || Task.isCancelled { return false }
            state.remaining = tick
            try? await Task.sleep(for: .seconds(1))
        }
        return !cancelled && !Task.isCancelled
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }

    func cancel() {
        cancelled = true
        dismiss()
    }
}

@MainActor
private func makeFloatingPanel(rect: NSRect) -> NSPanel {
    let panel = NSPanel(
        contentRect: rect,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    panel.level = .screenCaptureQuickAccess
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isMovableByWindowBackground = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    return panel
}

private struct RecordingHUDView: View {
    let state: ScreenCaptureRecordingHUDController.State
    let onTogglePause: () -> Void
    let onRestart: () -> Void
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(state.isPaused ? Color.orange : Color.red)
                .frame(width: 9, height: 9)
            Text(verbatim: ScreenCaptureRecordingFormatters.elapsed(state.elapsed))
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.white)
            Text(verbatim: state.format.rawValue.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.white.opacity(0.75))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.12)))
            if state.hasMicrophone {
                Image(systemName: "mic.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .help(String(localized: "Recording the microphone"))
            }
            Spacer(minLength: 4)
            Button(action: onTogglePause) {
                Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help(state.isPaused ? String(localized: "Resume") : String(localized: "Pause"))

            Button(action: onRestart) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Restart Recording"))

            Button(action: onStop) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.red))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Stop Recording"))

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Cancel"))
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75))
    }
}

private struct ScrollHUDView: View {
    @Bindable var session: ScreenCaptureScrollSession
    let onDone: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.up.and.down.text.horizontal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Colors.brand)
            Text(verbatim: "\(session.stitchedWidth) × \(session.stitchedHeight)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.white)
            Spacer(minLength: 4)
            Toggle("Auto-Scroll", isOn: $session.autoScroll)
                .toggleStyle(.checkbox)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.9))
            Button("Done", action: onDone)
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(Theme.Colors.brand))
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Cancel"))
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75))
    }
}

private struct CountdownHUDView: View {
    let state: ScreenCaptureCountdownHUDController.State
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(verbatim: "\(state.remaining)")
                .font(.system(size: 62, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.white)
                .contentTransition(.numericText())
            Button("Cancel", action: onCancel)
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75)
        )
    }
}
