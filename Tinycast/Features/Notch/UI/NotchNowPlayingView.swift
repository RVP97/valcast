import AppKit
import SwiftUI

struct NotchNowPlayingView: View {
    let service: NotchNowPlayingService

    @State private var scrubFraction: Double?

    var body: some View {
        if let track = service.track {
            trackView(track)
        } else if let player = service.needsAutomation {
            automationView(player)
        } else {
            emptyView
        }
    }

    private func trackView(_ track: NotchNowPlayingTrack) -> some View {
        HStack(spacing: 14) {
            artworkThumbnail
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: track.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(verbatim: track.artist.isEmpty ? track.album : track.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(verbatim: track.player.displayName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.08), in: Capsule())
                }

                TimelineView(
                    .periodic(from: .now, by: track.isPlaying ? 1 : 3600)
                ) { timeline in
                    let now = timeline.date
                    let fraction = scrubFraction ?? track.progressFraction(at: now)
                    let elapsed = scrubFraction.map { $0 * track.duration }
                        ?? track.interpolatedPosition(at: now)
                    VStack(spacing: 4) {
                        scrubBar(fraction: fraction, duration: track.duration)
                        HStack {
                            Text(verbatim: NotchNowPlayingTrack.formatTime(elapsed))
                            Spacer()
                            Text(verbatim: NotchNowPlayingTrack.formatTime(track.duration))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.45))
                    }
                }

                HStack(spacing: 20) {
                    Spacer()
                    transportButton(
                        symbol: "backward.fill",
                        label: String(localized: "Previous Track"),
                        size: 13,
                        action: service.previousTrack)
                    transportButton(
                        symbol: track.isPlaying ? "pause.fill" : "play.fill",
                        label: track.isPlaying
                            ? String(localized: "Pause") : String(localized: "Play"),
                        size: 17,
                        action: service.togglePlayPause)
                    transportButton(
                        symbol: "forward.fill",
                        label: String(localized: "Next Track"),
                        size: 13,
                        action: service.nextTrack)
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private var artworkThumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.white.opacity(0.08))
            if let image = service.artwork {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(width: 68, height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 0.5))
    }

    private func scrubBar(fraction: Double, duration: TimeInterval) -> some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let clamped = min(1, max(0, fraction))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.16))
                    .frame(height: 4)
                Capsule()
                    .fill(.white.opacity(0.92))
                    .frame(width: max(4, width * clamped), height: 4)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        scrubFraction = min(1, max(0, value.location.x / width))
                    }
                    .onEnded { value in
                        guard duration > 0 else { return }
                        let target = min(1, max(0, value.location.x / width)) * duration
                        scrubFraction = nil
                        service.seek(to: target)
                    })
        }
        .frame(height: 12)
    }

    private func transportButton(
        symbol: String, label: String, size: CGFloat, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func automationView(_ player: NotchMediaPlayer) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Allow \(player.displayName) control")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Grant Automation access to display and control playback.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Button("Allow") {
                service.requestAutomation(for: player)
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.white, in: Capsule())
        }
        .padding(.horizontal, 4)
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
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.1), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 4)
    }
}
