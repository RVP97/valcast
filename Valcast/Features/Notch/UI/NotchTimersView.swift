import SwiftUI

struct NotchTimersView: View {
    let coordinator: TimerCoordinator

    private static let presetMinutes = [1, 5, 10, 25]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let timers = coordinator.store.timers
        let hasRunning = timers.contains { !$0.isPaused }
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if timers.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "timer")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        Text("Start a quick timer")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                    }
                    .transition(.opacity)
                } else {
                    TimelineView(NotchSecondsSchedule(ticking: hasRunning)) { timeline in
                        let sorted = TimerOrder.sorted(timers, at: timeline.date)
                        VStack(spacing: 5) {
                            ForEach(sorted.prefix(2)) { timer in
                                timerRow(timer, now: timeline.date)
                                    .transition(NotchMicroMotion.swap(reduceMotion: reduceMotion))
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: timers.map(\.id))

            HStack(spacing: 6) {
                ForEach(Self.presetMinutes, id: \.self) { minutes in
                    Button(TimerFormatting.duration(minutes * 60, locale: .current)) {
                        if let request = TimerRequest.parse("\(minutes)m") {
                            coordinator.start(request)
                        }
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.1), in: Capsule())
                }
                Spacer()
                Button("Custom…") {
                    coordinator.show()
                }
                .buttonStyle(NotchTactileButtonStyle())
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.68))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(.white.opacity(0.07), in: Capsule())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.white.opacity(0.09), lineWidth: 0.5))
    }

    private func timerRow(_ timer: TimerItem, now: Date) -> some View {
        let clock = TimerFormatting.clock(timer.remaining(at: now))
        return HStack(spacing: 8) {
            Image(systemName: timer.isPaused ? "pause.circle.fill" : "timer")
                .font(.callout)
                .foregroundStyle(timer.isPaused ? .white.opacity(0.55) : .orange)
                .contentTransition(.symbolEffect(.replace))
            Text(verbatim: TimerCoordinator.title(timer))
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
            Spacer()
            Text(verbatim: clock)
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.tick), value: clock)
            Button {
                coordinator.togglePause(timer)
            } label: {
                Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 24, height: 24)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(NotchTactileButtonStyle())
            .accessibilityLabel(
                timer.isPaused ? String(localized: "Resume Timer") : String(localized: "Pause Timer"))
            Button {
                coordinator.cancel(timer)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 24, height: 24)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(NotchTactileButtonStyle())
            .accessibilityLabel(String(localized: "Cancel Timer"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: timer.isPaused)
    }
}

/// Holds one entry while all are paused, so pausing the last timer keeps its row's identity.
private struct NotchSecondsSchedule: TimelineSchedule {
    let ticking: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> StrideTo<Date> {
        stride(from: startDate, to: ticking ? .distantFuture : startDate.addingTimeInterval(1), by: 1)
    }
}
