import AppKit
import SwiftUI

/// Renders live activities and transient HUD readouts peeking out either side of the closed notch.
struct NotchClosedWingsView: View {
    let presentation: NotchClosedPresentation
    let artwork: NSImage?
    let centerGapWidth: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch presentation {
        case .idle:
            EmptyView()
        case .dragHint:
            wingPair(
                leading: Image(systemName: "tray.and.arrow.down.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor),
                trailing: Text("Drop")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9)))
        case .live(let activity):
            liveWings(activity)
        case .transient(let hud):
            transientWings(hud)
        }
    }

    @ViewBuilder
    private func liveWings(_ activity: NotchLiveActivity) -> some View {
        switch activity {
        case .nowPlaying(_, _, let isPlaying):
            wingPair(
                leading: nowPlayingLeading,
                trailing: AudioEqualizerBars(isPlaying: isPlaying, reduceMotion: reduceMotion))
        case .timer(_, _, let endDate, _):
            wingPair(
                leading: Image(systemName: "timer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange),
                trailing: TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(verbatim: TimerFormatting.clock(max(0, endDate.timeIntervalSince(timeline.date))))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                })
        case .keepAwake(let end):
            wingPair(
                leading: Image(systemName: "cup.and.heat.waves.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange),
                trailing: Text(verbatim: keepAwakeTrailing(end: end))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1))
        case .charging(let percentage, let isCharged):
            wingPair(
                leading: Image(systemName: isCharged ? "battery.100percent" : "bolt.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green),
                trailing: Text(verbatim: "\(percentage)%")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.green)
                    .lineLimit(1))
        }
    }

    @ViewBuilder
    private func transientWings(_ hud: NotchTransientHUD) -> some View {
        switch hud {
        case .volume(let level, let isMuted):
            wingPair(
                leading: Image(systemName: volumeSymbol(level: level, isMuted: isMuted))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isMuted ? .white.opacity(0.5) : .white),
                trailing: HStack(spacing: 4) {
                    GeometryReader { proxy in
                        let fill = isMuted ? 0 : min(1, max(0, level))
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.22))
                            Capsule().fill(.white).frame(width: proxy.size.width * fill)
                        }
                    }
                    .frame(width: 34, height: 4)
                    Text(verbatim: isMuted ? "0%" : "\(Int((level * 100).rounded()))%")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                })
        case .battery(let percentage, let isCharging, let isPluggedIn):
            wingPair(
                leading: Image(systemName: isPluggedIn ? "bolt.fill" : "battery.50percent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPluggedIn ? .green : .white),
                trailing: HStack(spacing: 4) {
                    Text(verbatim: "\(percentage)%")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isCharging || isPluggedIn ? .green : .white)
                    if isPluggedIn {
                        Image(systemName: "powerplug.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.green.opacity(0.85))
                    }
                })
        case .timerFinished(let title):
            wingPair(
                leading: Image(systemName: "bell.badge.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange),
                trailing: Text(verbatim: title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1))
        }
    }

    private func wingPair<Leading: View, Trailing: View>(
        leading: Leading, trailing: Trailing
    ) -> some View {
        HStack(spacing: 0) {
            leading
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.leading, 8)
            Spacer()
                .frame(width: centerGapWidth)
            trailing
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.trailing, 8)
        }
    }

    @ViewBuilder
    private var nowPlayingLeading: some View {
        if let artwork {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: 18, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            Image(systemName: "music.note")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.pink)
        }
    }

    private func keepAwakeTrailing(end: Date?) -> String {
        guard let end else { return "∞" }
        return end.formatted(date: .omitted, time: .shortened)
    }

    private func volumeSymbol(level: Double, isMuted: Bool) -> String {
        if isMuted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.33 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

private struct AudioEqualizerBars: View {
    let isPlaying: Bool
    let reduceMotion: Bool

    var body: some View {
        if isPlaying, !reduceMotion, Motion.isEnabled {
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
                bars(phase: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            bars(phase: 0, staticMode: true)
        }
    }

    private func bars(phase: Double, staticMode: Bool = false) -> some View {
        let frequencies: [Double] = [5.1, 6.8, 4.3, 6.0]
        let offsets: [Double] = [0.0, 1.3, 2.4, 0.7]
        return HStack(alignment: .center, spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                let fraction = staticMode
                    ? (isPlaying ? 0.55 : 0.22)
                    : 0.25 + 0.75 * abs(sin(phase * frequencies[index] + offsets[index]))
                Capsule()
                    .fill(.white.opacity(isPlaying ? 0.9 : 0.45))
                    .frame(width: 2.2, height: 3 + 11 * fraction)
            }
        }
        .frame(height: 16)
    }
}
