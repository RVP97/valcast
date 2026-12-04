import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
@Observable
final class DictationDisplayState {
    enum Phase { case listening, transcribing }
    var phase: Phase = .listening
    var levels = [Float](repeating: 0, count: DictationSpectrum.barCount)
}

/// Eases each bar toward the latest capture frame per display frame, so 20 Hz levels never step.
private final class DictationLevelFollower {
    private static let attack: Double = 0.045
    private static let release: Double = 0.16

    private var levels = [Float](repeating: 0, count: DictationSpectrum.barCount)
    private var lastTime: TimeInterval?

    func advance(toward target: [Float], at time: TimeInterval) -> [Float] {
        let elapsed = lastTime.map { min(max(time - $0, 0), 0.1) } ?? 0
        lastTime = time
        let rise = Float(1 - exp(-elapsed / Self.attack))
        let fall = Float(1 - exp(-elapsed / Self.release))
        for index in levels.indices where index < target.count {
            let goal = target[index]
            levels[index] += (goal - levels[index]) * (goal > levels[index] ? rise : fall)
        }
        return levels
    }
}

private enum DictationBars {
    static func draw(
        _ levels: [Float], processing: Bool, in context: GraphicsContext, size: CGSize
    ) {
        let bar = Theme.Size.dictationWaveBar
        let gap = Theme.Spacing.dictationWaveGap
        let count = CGFloat(levels.count)
        var x = (size.width - (count * bar + (count - 1) * gap)) / 2
        for index in levels.indices {
            let level = CGFloat(levels[index])
            let emphasis =
                processing
                ? Double(level)
                : min(1, Double(min(index, levels.count - 1 - index)) / 3)
            let height = 3 + (processing ? 9 : 25) * level
            let rect = CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height)
            context.fill(
                Path(roundedRect: rect, cornerRadius: bar / 2),
                with: .color(Theme.Colors.textPrimary.opacity(0.4 + 0.6 * emphasis)))
            x += bar + gap
        }
    }
}

private struct DictationListeningWave: View {
    let state: DictationDisplayState
    @State private var follower = DictationLevelFollower()

    var body: some View {
        TimelineView(.animation) { timeline in
            let target = state.levels
            Canvas { context, size in
                let levels = follower.advance(
                    toward: target, at: timeline.date.timeIntervalSinceReferenceDate)
                let tapered = levels.enumerated().map { index, level in
                    let edge = min(1, Float(min(index, levels.count - 1 - index)) / 4)
                    return level * (0.2 + 0.8 * edge * edge * (3 - 2 * edge))
                }
                DictationBars.draw(tapered, processing: false, in: context, size: size)
            }
        }
    }
}

private struct DictationProcessingWave: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { timeline in
            let progress =
                timeline.date.timeIntervalSince(startedAt)
                .truncatingRemainder(dividingBy: 1.2) / 1.2
            let center = (reduceMotion ? 0.5 : progress) * 28 - 4
            Canvas { context, size in
                let levels = (0..<DictationSpectrum.barCount).map { index in
                    Float(max(0, 1 - abs(Double(index) - center) / 4))
                }
                DictationBars.draw(levels, processing: true, in: context, size: size)
            }
        }
    }
}

private struct DictationPanelView: View {
    let state: DictationDisplayState

    var body: some View {
        ZStack {
            if state.phase == .listening {
                DictationListeningWave(state: state)
                    .transition(.opacity)
                    .accessibilityLabel("Dictation listening")
            } else {
                DictationProcessingWave()
                    .transition(.opacity)
                    .accessibilityLabel("Transcribing dictation")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.phase)
        .frame(width: Theme.Size.dictationPanel.width, height: Theme.Size.dictationPanel.height)
        .glassEffect(.regular, in: .capsule)
    }
}

private final class DictationPanel: NSPanel, AnimatedPanel {
    var onAccept: (() -> Void)?
    var onCancel: (() -> Void)?

    init(content: NSView) {
        super.init(
            contentRect: NSRect(origin: .zero, size: Theme.Size.dictationPanel),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = content
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        followMotion()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !event.isARepeat {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter: onAccept?(); return
            case kVK_Escape: onCancel?(); return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class DictationPanelController {
    let state = DictationDisplayState()
    private var panel: DictationPanel?
    var onAccept: (() -> Void)?
    var onCancel: (() -> Void)?

    func show() {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let panel =
            panel
            ?? DictationPanel(
                content: NSHostingView(rootView: DictationPanelView(state: state).motionScope()))
        panel.onAccept = onAccept
        panel.onCancel = onCancel
        self.panel = panel
        let size = Theme.Size.dictationPanel
        panel.setFrameOrigin(
            NSPoint(
                x: frame.midX - size.width / 2,
                y: frame.minY + frame.height * 0.1 - size.height / 2))
        state.phase = .listening
        state.levels = [Float](repeating: 0, count: DictationSpectrum.barCount)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}
