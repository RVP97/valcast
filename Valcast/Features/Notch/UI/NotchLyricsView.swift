import SwiftUI

/// The Now Playing page's lyrics panel; fetching starts only once it is on screen.
struct NotchLyricsView: View {
    let track: NotchNowPlayingTrack
    let store: NotchLyricsStore
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        let query = NotchLyricsQuery(track: track)
        content(query: query)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .task(id: query?.cacheKey) {
                if let query { await store.load(query) }
            }
    }

    @ViewBuilder
    private func content(query: NotchLyricsQuery?) -> some View {
        if let query {
            let phase = store.queryKey == query.cacheKey ? store.phase : .loading
            switch phase {
            case .idle, .loading:
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                HStack(spacing: Theme.Spacing.md) {
                    message(String(localized: "Couldn’t load lyrics."), symbol: "wifi.exclamationmark")
                    Button("Retry") {
                        Task { await store.retry(query) }
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(.white.opacity(0.12), in: Capsule())
                }
            case .loaded(.synced(let lines)):
                NotchSyncedLyrics(lines: lines, track: track, onSeek: onSeek)
            case .loaded(.plain(let lines)):
                NotchPlainLyrics(lines: lines)
            case .loaded(.instrumental):
                message(String(localized: "Instrumental"), symbol: "music.note")
            case .loaded(.unavailable):
                message(String(localized: "No lyrics found for this track."), symbol: "quote.bubble")
            }
        } else {
            message(String(localized: "No lyrics found for this track."), symbol: "quote.bubble")
        }
    }

    private func message(_ text: String, symbol: String) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: symbol)
                .foregroundStyle(.white.opacity(0.45))
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Wakes once per line start instead of on a timer, from the service's interpolated position.
private struct NotchSyncedLyrics: View {
    let lines: [NotchLyricLine]
    let track: NotchNowPlayingTrack
    let onSeek: (TimeInterval) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if track.isPlaying {
            let now = Date()
            let dates = NotchLyrics.upcomingLineDates(
                in: lines, position: track.interpolatedPosition(at: now), at: now)
            TimelineView(.explicit(dates)) { context in
                list(current: currentIndex(at: context.date))
            }
        } else {
            list(current: currentIndex(at: track.capturedAt))
        }
    }

    private func currentIndex(at date: Date) -> Int? {
        NotchLyrics.currentLineIndex(in: lines, at: track.interpolatedPosition(at: date))
    }

    private func list(current: Int?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(verbatim: line.text.isEmpty ? "♪" : line.text)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white.opacity(index == current ? 1 : 0.36))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { onSeek(line.time) }
                            .id(index)
                    }
                }
                .padding(.vertical, Theme.Spacing.xxxl)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.22),
                        .init(color: .black, location: 0.78),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom))
            .onChange(of: current, initial: true) { _, index in
                let animation = Motion.isEnabled && !reduceMotion ? NotchMicroMotion.state : nil
                withAnimation(animation) { proxy.scrollTo(index ?? 0, anchor: .center) }
            }
        }
    }
}

private struct NotchPlainLyrics: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text("Lyrics aren’t synced for this track.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
            ScrollView(.vertical, showsIndicators: false) {
                Text(verbatim: lines.joined(separator: "\n"))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
