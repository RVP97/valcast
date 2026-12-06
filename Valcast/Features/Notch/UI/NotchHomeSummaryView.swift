import SwiftUI

/// Type scale for Home tiles: a glanceable headline over a quiet caption, as a live activity reads.
private enum NotchHomeType {
    static let headline = Font.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit()
    static let title = Font.system(size: 15, weight: .semibold, design: .rounded)
    static let caption = Font.system(size: 10.5, weight: .semibold)
    static let detail = Font.system(size: 11, weight: .medium)
    static let glyph: CGFloat = 22
    static let corner: CGFloat = 15
}

/// The Summary home page: one tile per page with something to say, each opening that page.
struct NotchHomeSummaryView: View {
    let coordinator: NotchCoordinator

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let now = Date()
        let tiles = coordinator.homeTiles(now: now)
        Group {
            if tiles.isEmpty {
                emptyState
            } else {
                HStack(spacing: 8) {
                    ForEach(tiles, id: \.moduleID) { tile in
                        NotchHomeTileButton(
                            tile: tile,
                            module: coordinator.modules.first { $0.id == tile.moduleID.rawValue },
                            coordinator: coordinator,
                            now: now,
                            reduceMotion: reduceMotion
                        ) {
                            coordinator.selectModule(id: tile.moduleID.rawValue)
                        }
                        .transition(NotchMicroMotion.swap(reduceMotion: reduceMotion))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: tiles)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: NotchHomeType.glyph, weight: .semibold))
                .foregroundStyle(.white.opacity(0.32))
            Text("Nothing needs you")
                .font(NotchHomeType.title)
                .foregroundStyle(.white.opacity(0.86))
            Text("Music, calls, timers, agents and new files show up here.")
                .font(NotchHomeType.detail)
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct NotchHomeTileButton: View {
    let tile: NotchHomeTile
    let module: (any NotchModule)?
    let coordinator: NotchCoordinator
    let now: Date
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NotchHomeType.corner, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    glyph
                    Text(verbatim: module?.title ?? "")
                        .font(NotchHomeType.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 6)
                headline
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                detail
                    .font(NotchHomeType.detail)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    shape.fill(.white.opacity(isHovered ? 0.09 : 0.05))
                    RadialGradient(
                        colors: [tint.opacity(0.2), .clear],
                        center: .topLeading, startRadius: 4, endRadius: 130)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(isHovered ? 0.14 : 0.09), lineWidth: 0.5))
            }
            .contentShape(shape)
        }
        .buttonStyle(NotchTactileButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var tint: Color {
        switch tile {
        case .agents(let needsYou, _): needsYou > 0 ? .orange : .blue
        case .microphone, .timer, .keepAwake: .orange
        case .nowPlaying: coordinator.nowPlaying.artworkTint?.color ?? .pink
        case .calendar: .red
        case .arrival: .accentColor
        case .charging: .green
        }
    }

    @ViewBuilder
    private var glyph: some View {
        switch tile {
        case .microphone:
            NotchMicrophoneGlyph(icon: coordinator.microphoneApp?.icon, size: NotchHomeType.glyph)
        case .nowPlaying:
            if let artwork = coordinator.nowPlaying.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: NotchHomeType.glyph, height: NotchHomeType.glyph)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                symbol("music.note")
            }
        case .agents(let needsYou, _): symbol(needsYou > 0 ? "hand.raised.fill" : "sparkles")
        case .timer: symbol("timer")
        case .calendar: symbol("calendar")
        case .arrival: symbol("arrow.down.circle.fill")
        case .keepAwake: symbol("cup.and.heat.waves.fill")
        case .charging: symbol("bolt.fill")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: NotchHomeType.glyph * 0.5, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: NotchHomeType.glyph, height: NotchHomeType.glyph)
            .background(tint.opacity(0.16), in: Circle())
    }

    @ViewBuilder
    private var headline: some View {
        switch tile {
        case .agents(let needsYou, let working):
            Text(verbatim: "\(needsYou > 0 ? needsYou : working)")
                .font(NotchHomeType.headline)
                .foregroundStyle(tint)
                .contentTransition(.numericText(value: Double(needsYou > 0 ? needsYou : working)))
        case .microphone:
            if let session = coordinator.microphoneSession {
                TimelineView(.periodic(from: session.startedAt, by: 1)) { timeline in
                    Text(verbatim: NotchCallSession.clock(session.elapsed(at: timeline.date)))
                        .font(NotchHomeType.headline)
                        .foregroundStyle(.orange)
                }
            }
        case .timer:
            if let running = runningTimer, let end = running.endDate, end > now {
                Text(timerInterval: now...end, countsDown: true)
                    .font(NotchHomeType.headline)
                    .foregroundStyle(.orange)
            }
        case .keepAwake:
            if let end = coordinator.keepAwakeCoordinator.session.end, end > now {
                Text(timerInterval: now...end, countsDown: true)
                    .font(NotchHomeType.headline)
                    .foregroundStyle(.orange)
            } else {
                Text("Indefinitely")
                    .font(NotchHomeType.title)
                    .foregroundStyle(.orange)
            }
        case .charging:
            Text(verbatim: "\(coordinator.state.batteryStatus.percentage)%")
                .font(NotchHomeType.headline)
                .foregroundStyle(.green)
        case .nowPlaying:
            Text(verbatim: coordinator.nowPlaying.track?.title ?? "")
                .font(NotchHomeType.title)
                .foregroundStyle(.white)
        case .calendar:
            if let event = coordinator.homeEvent(now: now) {
                Text(verbatim: event.title)
                    .font(NotchHomeType.title)
                    .foregroundStyle(.white)
            }
        case .arrival:
            Text(verbatim: coordinator.homeArrival(now: now)?.displayName ?? "")
                .font(NotchHomeType.title)
                .foregroundStyle(.white)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch tile {
        case .agents(let needsYou, _):
            Text(verbatim: needsYou > 0 ? String(localized: "Needs you") : String(localized: "Working"))
        case .microphone:
            Text(verbatim: coordinator.microphoneApp?.name ?? "")
        case .timer:
            Text(verbatim: runningTimer?.label ?? module?.title ?? "")
        case .keepAwake:
            Text("Running")
        case .charging:
            Text(coordinator.state.batteryStatus.isCharged ? "Fully Charged" : "Charging")
        case .nowPlaying:
            HStack(spacing: 6) {
                if let track = coordinator.nowPlaying.track {
                    NotchEqualizerBars(
                        isPlaying: track.isPlaying, tint: tint, barWidth: 1.8, maxHeight: 9,
                        reduceMotion: reduceMotion)
                    Text(verbatim: track.isPlaying ? track.artist : String(localized: "Paused"))
                }
            }
        case .calendar:
            if let event = coordinator.homeEvent(now: now) {
                Text(verbatim: event.isInProgress(now: now)
                    ? String(localized: "Now")
                    : event.start.formatted(date: .omitted, time: .shortened))
            }
        case .arrival:
            if let item = coordinator.homeArrival(now: now) {
                Text(item.addedAt, format: .relative(presentation: .named))
            }
        }
    }

    private var runningTimer: TimerItem? {
        TimerOrder.sorted(coordinator.timerCoordinator.store.timers, at: now).first { !$0.isPaused }
    }
}
