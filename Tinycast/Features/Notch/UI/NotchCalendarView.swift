import SwiftUI

struct NotchCalendarView: View {
    let store: CalendarStore
    let coordinator: CalendarCoordinator

    var body: some View {
        if store.access != .granted {
            accessPrompt
        } else {
            let events = upcomingEvents
            if events.isEmpty {
                emptyView
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(events) { event in
                            eventRow(event)
                        }
                    }
                }
                .frame(maxHeight: 112)
            }
        }
    }

    private var upcomingEvents: [MeetingEvent] {
        let now = Date()
        let endOfTomorrow = Calendar.current.date(
            byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) ?? now
        return UpcomingWindow.agenda(from: store.events, now: now)
            .filter { $0.start < endOfTomorrow }
            .prefix(4)
            .map { $0 }
    }

    private func eventRow(_ event: MeetingEvent) -> some View {
        let now = Date()
        let inProgress = event.isInProgress(now: now)
        return HStack(spacing: 8) {
            Circle()
                .fill(calendarColor(event))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: event.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(verbatim: timeSummary(event, now: now))
                    .font(.caption2)
                    .foregroundStyle(inProgress ? .green : .white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if event.link != nil {
                Button("Join") {
                    coordinator.join(event)
                }
                .buttonStyle(.plain)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.white, in: Capsule())
            } else {
                Button {
                    coordinator.openInCalendar(event)
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 22, height: 22)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Open in Calendar"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func calendarColor(_ event: MeetingEvent) -> Color {
        guard let color = event.calendarColor else { return .red }
        return Color(red: color.red, green: color.green, blue: color.blue)
    }

    private func timeSummary(_ event: MeetingEvent, now: Date) -> String {
        let isToday = Calendar.current.isDate(event.start, inSameDayAs: now)
        if event.isAllDay {
            return isToday ? String(localized: "Today, All Day") : String(localized: "Tomorrow, All Day")
        }
        let range = "\(event.start.formatted(date: .omitted, time: .shortened)) – "
            + "\(event.end.formatted(date: .omitted, time: .shortened))"
        return isToday ? range : String(localized: "Tomorrow, \(range)")
    }

    private var accessPrompt: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar")
                .font(.title2)
                .foregroundStyle(.red)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Calendar Access Needed")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Enable Calendar to view today’s and tomorrow’s events.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Button("Enable") {
                Task { _ = await coordinator.setCalendarEnabled(true) }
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
            Image(systemName: "calendar.badge.checkmark")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("No Upcoming Events")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Your schedule for today and tomorrow is clear.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}
