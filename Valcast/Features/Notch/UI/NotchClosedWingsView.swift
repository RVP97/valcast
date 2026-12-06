import AppKit
import SwiftUI

/// Renders live activities and transient HUD readouts peeking out either side of the closed notch.
struct NotchClosedWingsView: View {
    let presentation: NotchClosedPresentation
    let artwork: NSImage?
    let artworkTint: NotchArtworkTint?
    let microphoneApp: NotchMicrophoneApp?
    let centerGapWidth: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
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
                    .foregroundStyle(.white.opacity(0.92)))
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
                trailing: NotchEqualizerBars(
                    isPlaying: isPlaying,
                    tint: artworkTint?.color ?? .white,
                    reduceMotion: reduceMotion))
        case .timer(_, _, let endDate, _):
            wingPair(
                leading: Image(systemName: "timer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 20, height: 20)
                    .background(.orange.opacity(0.16), in: Circle()),
                trailing: TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let label = TimerFormatting.clock(max(0, endDate.timeIntervalSince(timeline.date)))
                    Text(verbatim: label)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.tick), value: label)
                        .lineLimit(1)
                })
        case .keepAwake(let end):
            wingPair(
                leading: Image(systemName: "cup.and.heat.waves.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 20, height: 20)
                    .background(.orange.opacity(0.16), in: Circle()),
                trailing: Text(verbatim: keepAwakeTrailing(end: end))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.orange.opacity(0.9))
                    .lineLimit(1))
        case .charging(let percentage, let isCharged):
            wingPair(
                leading: Image(systemName: isCharged ? "battery.100percent" : "bolt.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, height: 20)
                    .background(.green.opacity(0.16), in: Circle()),
                trailing: Text(verbatim: "\(percentage)%")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.green)
                    .contentTransition(.numericText(value: Double(percentage)))
                    .lineLimit(1))
        case .agents(let needsYou, let working, let mood?):
            agentFaceWings(mood: mood, needsYou: needsYou, working: working)
        case .agents(let needsYou, let working, nil):
            let tint: Color = needsYou > 0 ? .orange : .blue
            wingPair(
                leading: Image(systemName: needsYou > 0 ? "hand.raised.fill" : "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, height: 20)
                    .background(tint.opacity(0.16), in: Circle()),
                trailing: Text(verbatim: "\(needsYou > 0 ? needsYou : working)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                needsYou > 0
                    ? Text("\(needsYou) agent sessions need you")
                    : Text("\(working) agent sessions working"))
        case .microphone(let session):
            wingPair(
                leading: NotchMicrophoneGlyph(icon: microphoneApp?.icon, size: 20),
                trailing: TimelineView(.periodic(from: session.startedAt, by: 1)) { timeline in
                    Text(verbatim: NotchCallSession.clock(session.elapsed(at: timeline.date)))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Text("\(microphoneApp?.name ?? String(localized: "An app")) is using the microphone"))
        }
    }

    @ViewBuilder
    private func transientWings(_ hud: NotchTransientHUD) -> some View {
        switch hud {
        case .volume(let level, let isMuted):
            wingPair(
                leading: Image(systemName: volumeSymbol(level: level, isMuted: isMuted))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isMuted ? .white.opacity(0.5) : .white)
                    .contentTransition(.symbolEffect(.replace)),
                trailing: HStack(spacing: 5) {
                    GeometryReader { proxy in
                        let fill = isMuted ? 0 : min(1, max(0, level))
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.2))
                            Capsule().fill(.white).frame(width: max(fill > 0 ? 4 : 0, proxy.size.width * fill))
                        }
                    }
                    .frame(width: 34, height: 4)
                    Text(verbatim: "\(volumePercent(level: level, isMuted: isMuted))%")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.88))
                        .contentTransition(.identity)
                })
        case .battery(let percentage, let isCharging, let isPluggedIn):
            wingPair(
                leading: Image(systemName: isPluggedIn ? "bolt.fill" : "battery.50percent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPluggedIn ? .green : .white)
                    .contentTransition(.symbolEffect(.replace)),
                trailing: HStack(spacing: 4) {
                    Text(verbatim: "\(percentage)%")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isCharging || isPluggedIn ? .green : .white)
                        .contentTransition(.numericText(value: Double(percentage)))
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
        case .agentFinished(let banner):
            wingPair(
                leading: HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    Text(verbatim: banner.project)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                },
                trailing: HStack(spacing: 4) {
                    if let duration = banner.duration {
                        Text(verbatim: Self.agentDuration(duration))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    if let insertions = banner.insertions, let deletions = banner.deletions,
                        insertions + deletions > 0
                    {
                        Text(verbatim: "+\(insertions)")
                            .foregroundStyle(.green)
                        Text(verbatim: "−\(deletions)")
                            .foregroundStyle(.red.opacity(0.9))
                    }
                }
                .font(.caption2.weight(.semibold).monospacedDigit())
                .lineLimit(1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(banner.project) finished"))
        case .fileArrived(let arrival):
            wingPair(
                leading: NotchArrivalThumbnail(url: arrival.url),
                trailing: HStack(spacing: 4) {
                    Image(systemName: arrival.kind == .download
                        ? "arrow.down.circle.fill" : "camera.viewfinder")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(arrival.kind == .download ? .blue : .white.opacity(0.85))
                    Text(verbatim: arrival.name)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                arrival.kind == .download
                    ? Text("Downloaded \(arrival.name)") : Text("Screenshot \(arrival.name)"))
        }
    }

    private func agentFaceWings(mood: NotchAgentMood, needsYou: Int, working: Int) -> some View {
        wingPair(
            leading: NotchAgentFaceView(mood: mood, reduceMotion: reduceMotion),
            trailing: agentFaceTrailing(mood: mood, needsYou: needsYou, working: working)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .contentTransition(.symbolEffect(.replace)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(agentFaceLabel(mood: mood, needsYou: needsYou, working: working))
    }

    @ViewBuilder
    private func agentFaceTrailing(mood: NotchAgentMood, needsYou: Int, working: Int) -> some View {
        switch mood {
        case .needsYou: Text(verbatim: "\(needsYou)").foregroundStyle(.orange)
        case .working: Text(verbatim: "\(working)").foregroundStyle(.blue)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .idle: Image(systemName: "moon.zzz.fill").foregroundStyle(.white.opacity(0.5))
        }
    }

    private func agentFaceLabel(mood: NotchAgentMood, needsYou: Int, working: Int) -> Text {
        switch mood {
        case .needsYou: Text("\(needsYou) agent sessions need you")
        case .working: Text("\(working) agent sessions working")
        case .done: Text("An agent finished its turn")
        case .error: Text("An agent stopped on an error")
        case .idle: Text("Agents are idle")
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
        .transition(NotchMicroMotion.swap(reduceMotion: reduceMotion))
    }

    private var nowPlayingLeading: some View {
        ZStack {
            nowPlayingGlyph
        }
        .animation(
            NotchMicroMotion.ifEnabled(NotchMicroMotion.crossfade), value: artwork.map(ObjectIdentifier.init))
    }

    @ViewBuilder
    private var nowPlayingGlyph: some View {
        if let artwork {
            let glow = artworkTint?.color ?? .white
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(.white.opacity(0.22), lineWidth: 0.5))
                .shadow(color: glow.opacity(0.45), radius: 4, y: 1)
                .id(ObjectIdentifier(artwork))
                .transition(.opacity)
        } else {
            Image(systemName: "music.note")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.pink)
                .frame(width: 20, height: 20)
                .background(.pink.opacity(0.18), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .transition(.opacity)
        }
    }

    static func agentDuration(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(1, seconds.rounded())).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }

    private func keepAwakeTrailing(end: Date?) -> String {
        guard let end else { return "∞" }
        return end.formatted(date: .omitted, time: .shortened)
    }

    private func volumePercent(level: Double, isMuted: Bool) -> Int {
        isMuted ? 0 : Int((level * 100).rounded())
    }

    private func volumeSymbol(level: Double, isMuted: Bool) -> String {
        if isMuted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.33 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// A new file's QuickLook thumbnail, or its icon while that renders.
private struct NotchArrivalThumbnail: View {
    let url: URL

    @State private var thumbnail: NotchDropThumbnail?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail.image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .task(id: url) {
            thumbnail = await NotchDropThumbnailCache.load(for: url, pixelSize: 44)
        }
    }
}

/// Fluid 4-bar visualizer used in closed wings and expanded Now Playing; zero wakeups when paused.
struct NotchEqualizerBars: View {
    let isPlaying: Bool
    var tint: Color = .white
    var barWidth: CGFloat = 2.2
    var maxHeight: CGFloat = 14
    let reduceMotion: Bool

    var body: some View {
        if isPlaying, !reduceMotion, Motion.isEnabled {
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { timeline in
                bars(phase: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            bars(phase: 0, staticMode: true)
        }
    }

    private func bars(phase: Double, staticMode: Bool = false) -> some View {
        let frequencies: [Double] = [5.4, 7.1, 4.6, 6.3]
        let offsets: [Double] = [0.0, 1.4, 2.5, 0.8]
        let staticHeights: [Double] = [0.38, 0.72, 0.52, 0.32]
        return HStack(alignment: .center, spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                let fraction: Double = if staticMode {
                    isPlaying ? staticHeights[index] : 0.20
                } else {
                    0.22 + 0.78 * pow(abs(sin(phase * frequencies[index] + offsets[index])), 0.85)
                }
                Capsule()
                    .fill(tint.opacity(isPlaying ? 0.92 : 0.38))
                    .frame(width: barWidth, height: max(2.5, maxHeight * fraction))
            }
        }
        .frame(height: maxHeight + 2)
    }
}
