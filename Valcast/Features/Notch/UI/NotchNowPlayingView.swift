import AppKit
import SwiftUI

extension NotchArtworkTint {
    var color: Color {
        Color(red: red, green: green, blue: blue)
    }
}

/// Springs for the island's small state changes; the open/close morph keeps its own `NotchMotion`.
@MainActor
enum NotchMicroMotion {
    static let state = Animation.spring(response: 0.3, dampingFraction: 0.86)
    static let pop = Animation.spring(response: 0.32, dampingFraction: 0.7)
    static let tick = Animation.snappy(duration: 0.28)
    static let crossfade = Animation.easeInOut(duration: 0.28)

    static func ifEnabled(_ animation: Animation) -> Animation? {
        Motion.isEnabled ? animation : nil
    }

    /// Reduce Motion keeps the fade and drops the scale and blur.
    static func swap(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }
}

/// The shared press with a lighter dim, so white glyphs on black never flash grey.
struct NotchTactileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .pressScale(configuration.isPressed)
    }
}

struct NotchNowPlayingView: View {
    let service: NotchNowPlayingService
    var compact: Bool = false
    /// Nil while Synced Lyrics is off, which also hides the toggle.
    var lyrics: NotchLyricsStore?
    var state: NotchState?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrubFraction: Double?

    var body: some View {
        if let track = service.track {
            trackCard(track)
        } else if let player = service.needsAutomation {
            automationView(player)
        } else {
            emptyView
        }
    }

    private func trackCard(_ track: NotchNowPlayingTrack) -> some View {
        let tint = service.artworkTint?.color ?? .white
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return Group {
            if compact {
                compactTrackLayout(track, tint: tint)
            } else {
                fullTrackLayout(track, tint: tint)
            }
        }
        .padding(compact ? 10 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(.white.opacity(0.05))
                RadialGradient(
                    colors: [
                        tint.opacity(service.artwork != nil ? 0.34 : 0.08),
                        tint.opacity(service.artwork != nil ? 0.11 : 0.0),
                        .clear
                    ],
                    center: UnitPoint(x: 0.18, y: 0.32),
                    startRadius: 6,
                    endRadius: compact ? 165 : 240)
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            tint.opacity(service.artwork != nil ? 0.26 : 0.12),
                            .white.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing),
                    lineWidth: 0.5))
        }
        .animation(Motion.isEnabled ? .easeInOut(duration: 0.35) : nil, value: service.artworkTint)
    }

    private func compactTrackLayout(_ track: NotchNowPlayingTrack, tint: Color) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                artworkThumbnail(size: 48, cornerRadius: 10, isPlaying: track.isPlaying, tint: tint)
                NotchTrackLabels(track: track, subtitleOpacity: 0.64, reduceMotion: reduceMotion)
                Spacer(minLength: 4)
                NotchEqualizerBars(
                    isPlaying: track.isPlaying,
                    tint: tint,
                    barWidth: 2.2,
                    maxHeight: 13,
                    reduceMotion: reduceMotion)
            }

            progressSection(track, tint: tint)

            HStack(spacing: 16) {
                Spacer(minLength: 0)
                NotchTransportButton(
                    symbol: "backward.fill",
                    label: String(localized: "Previous Track"),
                    symbolSize: 12,
                    buttonSize: 26,
                    prominent: false,
                    action: service.previousTrack)
                NotchTransportButton(
                    symbol: track.isPlaying ? "pause.fill" : "play.fill",
                    label: track.isPlaying
                        ? String(localized: "Pause") : String(localized: "Play"),
                    symbolSize: 14,
                    buttonSize: 30,
                    prominent: true,
                    action: service.togglePlayPause)
                NotchTransportButton(
                    symbol: "forward.fill",
                    label: String(localized: "Next Track"),
                    symbolSize: 12,
                    buttonSize: 26,
                    prominent: false,
                    action: service.nextTrack)
                Spacer(minLength: 0)
            }
        }
    }

    private func fullTrackLayout(_ track: NotchNowPlayingTrack, tint: Color) -> some View {
        HStack(spacing: 14) {
            artworkThumbnail(size: 76, cornerRadius: 13, isPlaying: track.isPlaying, tint: tint)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 8) {
                    NotchTrackLabels(track: track, subtitleOpacity: 0.65, reduceMotion: reduceMotion)
                    Spacer(minLength: 6)
                    HStack(spacing: 6) {
                        NotchEqualizerBars(
                            isPlaying: track.isPlaying,
                            tint: tint,
                            barWidth: 2.2,
                            maxHeight: 12,
                            reduceMotion: reduceMotion)
                        Text(verbatim: track.player.displayName)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(.white.opacity(0.09), in: Capsule())
                        if lyrics != nil, let state { NotchLyricsToggle(state: state) }
                    }
                }

                if let lyrics, state?.showsLyrics == true {
                    NotchLyricsView(track: track, store: lyrics, onSeek: service.seek(to:))
                } else {
                    transportSection(track, tint: tint)
                }
            }
        }
    }

    private func transportSection(_ track: NotchNowPlayingTrack, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            progressSection(track, tint: tint)

            HStack(spacing: 20) {
                Spacer(minLength: 0)
                NotchTransportButton(
                    symbol: "backward.fill",
                    label: String(localized: "Previous Track"),
                    symbolSize: 13,
                    buttonSize: 28,
                    prominent: false,
                    action: service.previousTrack)
                NotchTransportButton(
                    symbol: track.isPlaying ? "pause.fill" : "play.fill",
                    label: track.isPlaying
                        ? String(localized: "Pause") : String(localized: "Play"),
                    symbolSize: 15,
                    buttonSize: 32,
                    prominent: true,
                    action: service.togglePlayPause)
                NotchTransportButton(
                    symbol: "forward.fill",
                    label: String(localized: "Next Track"),
                    symbolSize: 13,
                    buttonSize: 28,
                    prominent: false,
                    action: service.nextTrack)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func progressSection(_ track: NotchNowPlayingTrack, tint: Color) -> some View {
        if track.isPlaying {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                progressRow(track: track, now: timeline.date, tint: tint)
            }
        } else {
            progressRow(track: track, now: track.capturedAt, tint: tint)
        }
    }

    private func progressRow(track: NotchNowPlayingTrack, now: Date, tint: Color) -> some View {
        let fraction = scrubFraction ?? track.progressFraction(at: now)
        let elapsed = scrubFraction.map { $0 * track.duration }
            ?? track.interpolatedPosition(at: now)
        return VStack(spacing: 3) {
            NotchScrubBar(
                fraction: fraction,
                tint: tint,
                duration: track.duration,
                onScrubChanged: { scrubFraction = $0 },
                onScrubEnded: { target in
                    scrubFraction = nil
                    service.seek(to: target)
                })
            HStack {
                Text(verbatim: NotchNowPlayingTrack.formatTime(elapsed))
                Spacer()
                Text(verbatim: NotchNowPlayingTrack.formatTime(track.duration))
            }
            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.48))
        }
    }

    private func artworkThumbnail(
        size: CGFloat, cornerRadius: CGFloat, isPlaying: Bool, tint: Color
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return ZStack {
            shape.fill(.white.opacity(0.08))
            if let image = service.artwork {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .font(compact ? .body : .title2)
                    .foregroundStyle(.white.opacity(0.48))
                    .transition(.opacity)
            }
        }
        .animation(
            NotchMicroMotion.ifEnabled(NotchMicroMotion.crossfade),
            value: service.artwork.map(ObjectIdentifier.init))
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
        .shadow(color: tint.opacity(service.artwork != nil ? 0.42 : 0.2), radius: 8, y: 3)
        .scaleEffect(isPlaying ? 1.0 : 0.93)
        .animation(Motion.isEnabled ? .spring(response: 0.34, dampingFraction: 0.72) : nil, value: isPlaying)
    }

    private func automationView(_ player: NotchMediaPlayer) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 42, height: 42)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Allow \(player.displayName) control")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("Grant Automation access to display and control playback.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button("Allow") {
                service.requestAutomation(for: player)
            }
            .buttonStyle(NotchTactileButtonStyle())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.white, in: Capsule())
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.white.opacity(0.09), lineWidth: 0.5))
    }

    private var emptyView: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Nothing Playing")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Play audio in Music or Spotify to control it here.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(NotchMediaPlayer.allCases, id: \.self) { player in
                    Button(player.displayName) {
                        service.launchPlayer(player)
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.1), in: Capsule())
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.white.opacity(0.09), lineWidth: 0.5))
    }
}

private struct NotchScrubBar: View {
    let fraction: Double
    let tint: Color
    let duration: TimeInterval
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (TimeInterval) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverX: CGFloat?
    @State private var isDragging = false

    private static let knob: CGFloat = 10

    var body: some View {
        let active = hoverX != nil || isDragging
        let trackHeight: CGFloat = active ? 6 : 3.5
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let clamped = min(1, max(0, fraction))
            let fillWidth = max(trackHeight, width * clamped)
            // Dragging pins the knob to the playhead it moves; hovering puts it under the pointer.
            let knobX = isDragging ? width * clamped : (hoverX ?? width * clamped)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(active ? 0.22 : 0.16))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.95), .white],
                            startPoint: .leading,
                            endPoint: .trailing))
                    .frame(width: fillWidth, height: trackHeight)
                Circle()
                    .fill(.white)
                    .frame(width: Self.knob, height: Self.knob)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .scaleEffect(active ? 1 : 0.2)
                    .opacity(active ? 1 : 0)
                    .offset(x: min(max(0, knobX - Self.knob / 2), width - Self.knob))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): hoverX = min(max(0, location.x), width)
                case .ended: hoverX = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        isDragging = true
                        onScrubChanged(min(1, max(0, value.location.x / width)))
                    }
                    .onEnded { value in
                        isDragging = false
                        guard duration > 0 else { return }
                        let target = min(1, max(0, value.location.x / width)) * duration
                        onScrubEnded(target)
                    })
        }
        .frame(height: 12)
        .animation(
            Motion.isEnabled && !reduceMotion ? .spring(response: 0.26, dampingFraction: 0.68) : nil,
            value: active)
    }
}

private struct NotchTransportButton: View {
    let symbol: String
    let label: String
    let symbolSize: CGFloat
    let buttonSize: CGFloat
    let prominent: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var taps = 0

    var body: some View {
        Button {
            // Play/pause already morphs its glyph; a bounce on top would read as a double hit.
            if Motion.isEnabled, !reduceMotion, !prominent { taps += 1 }
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce.down, options: .speed(1.4), value: taps)
                .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.tick), value: symbol)
                .frame(width: buttonSize, height: buttonSize)
                .background(
                    Color.white.opacity(backgroundOpacity),
                    in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NotchTactileButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
    }

    private var backgroundOpacity: Double {
        if prominent { return isHovered ? 0.24 : 0.14 }
        return isHovered ? 0.13 : 0.0
    }
}

/// Title and artist blur-replace as one block when the track changes, so neither line hard-swaps.
private struct NotchTrackLabels: View {
    let track: NotchNowPlayingTrack
    let subtitleOpacity: Double
    let reduceMotion: Bool

    var body: some View {
        let subtitle = track.artist.isEmpty ? track.album : track.artist
        ZStack(alignment: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: track.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(verbatim: subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(subtitleOpacity))
                    .lineLimit(1)
            }
            .id([track.title, subtitle])
            .transition(NotchMicroMotion.swap(reduceMotion: reduceMotion))
        }
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: [track.title, subtitle])
    }
}

/// Swaps the transport for lyrics; the choice holds across tracks until Valcast quits.
private struct NotchLyricsToggle: View {
    let state: NotchState

    var body: some View {
        Button {
            state.showsLyrics.toggle()
        } label: {
            Image(systemName: "quote.bubble.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(state.showsLyrics ? .black : .white.opacity(0.7))
                .frame(width: 20, height: 18)
                .background(.white.opacity(state.showsLyrics ? 0.9 : 0.09), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(NotchTactileButtonStyle())
        .help(state.showsLyrics ? String(localized: "Hide Lyrics") : String(localized: "Show Lyrics"))
        .accessibilityLabel(
            state.showsLyrics ? String(localized: "Hide Lyrics") : String(localized: "Show Lyrics"))
    }
}
