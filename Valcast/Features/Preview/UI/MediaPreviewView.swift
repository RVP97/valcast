import AVKit
import SwiftUI

struct MediaPreviewView: View {
    let url: URL
    let metadata: MediaPreviewMetadata
    let isVideo: Bool

    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 0) {
            if isVideo {
                PreviewAVPlayerSurface(player: player, isVideo: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
            } else {
                audioStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            metadataFooter
        }
        .task(id: url) {
            releasePlayer()
            player = AVPlayer(url: url)
        }
        .onDisappear {
            releasePlayer()
        }
    }

    private var audioStage: some View {
        VStack(spacing: Theme.Spacing.xxl) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 112, height: 112)
                Image(systemName: "waveform")
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: Theme.Spacing.xs) {
                Text(verbatim: metadata.title ?? url.deletingPathExtension().lastPathComponent)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if let artist = metadata.artist {
                    Text(verbatim: metadata.album.map { "\(artist) — \($0)" } ?? artist)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Theme.Spacing.xxxl)

            PreviewAVPlayerSurface(player: player, isVideo: false)
                .frame(maxWidth: 460, maxHeight: 48)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            Spacer()
        }
        .padding(Theme.Spacing.xxl)
    }

    private var metadataFooter: some View {
        HStack(spacing: Theme.Spacing.md) {
            if metadata.durationSeconds > 0 {
                Label(formatDuration(metadata.durationSeconds), systemImage: "clock")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let w = metadata.videoWidth, let h = metadata.videoHeight {
                Text(verbatim: "·").foregroundStyle(.quaternary)
                Text(verbatim: "\(w)×\(h)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let fps = metadata.frameRate {
                Text(verbatim: "·").foregroundStyle(.quaternary)
                Text(verbatim: String(format: "%.1f fps", fps))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let vCodec = metadata.videoCodec {
                Text(verbatim: "·").foregroundStyle(.quaternary)
                Text(verbatim: vCodec)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            if let aCodec = metadata.audioCodec {
                Text(verbatim: "·").foregroundStyle(.quaternary)
                Text(verbatim: aCodec)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let kbps = metadata.bitrateKbps {
                Text(verbatim: "\(kbps) kbps")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let hz = metadata.sampleRateHz {
                Text(verbatim: "·").foregroundStyle(.quaternary)
                Text(verbatim: String(format: "%.1f kHz", Double(hz) / 1000.0))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let ch = metadata.channelCount {
                Text(verbatim: "·").foregroundStyle(.quaternary)
                Text("\(ch) ch")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private func releasePlayer() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}

private struct PreviewAVPlayerSurface: NSViewRepresentable {
    let player: AVPlayer?
    let isVideo: Bool

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = isVideo
        view.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        guard view.player !== player else { return }
        view.player = player
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player?.replaceCurrentItem(with: nil)
        view.player = nil
    }
}
