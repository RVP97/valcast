import AppKit
import SwiftUI

struct NotchIslandView: View {
    let screen: NotchScreenMetrics
    let nonNotchStyle: NotchNonNotchStyle
    let coordinator: NotchCoordinator

    @Namespace private var tabNamespace

    var body: some View {
        let state = coordinator.state
        let expanded = state.isExpanded(on: screen.displayID)
        let silhouette = NotchGeometry.silhouette(for: screen, nonNotchStyle: nonNotchStyle)
            ?? .attachedNotch
        let isPill = silhouette == .floatingPill
        let corners = NotchGeometry.corners(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: expanded)
        let closedBase = NotchGeometry.closedSize(for: screen, nonNotchStyle: nonNotchStyle)
        let wing = CGFloat(state.closedPresentation.wingWidth)
        let closedTotalWidth = min(
            closedBase.width + wing * 2 + (isPill ? 0 : corners.top * 2),
            max(closedBase.width, screen.frame.width - 24))
        let expandedSize = NotchGeometry.expandedSize(for: screen)
        let width = expanded ? expandedSize.width + (isPill ? 0 : corners.top * 2) : closedTotalWidth
        let height = expanded ? expandedSize.height : closedBase.height
        let topInset = NotchGeometry.topInset(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: expanded)
        let shape = NotchShape(
            topCornerRadius: corners.top,
            bottomCornerRadius: corners.bottom,
            isFloatingPill: isPill)
        let borderShape = NotchBorderShape(
            topCornerRadius: corners.top,
            bottomCornerRadius: corners.bottom,
            isFloatingPill: isPill)

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if expanded {
                    expandedContent(
                        topClearance: topClearance(isPill: isPill),
                        sideInset: isPill ? 14 : corners.top + 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else if state.closedPresentation != .idle {
                    NotchClosedWingsView(
                        presentation: state.closedPresentation,
                        artwork: coordinator.nowPlaying.artwork,
                        artworkTint: coordinator.nowPlaying.artworkTint,
                        centerGapWidth: isPill ? 24 : closedBase.width)
                        .padding(.horizontal, isPill ? 4 : corners.top)
                        .frame(width: width, height: height)
                        .transition(.opacity)
                }
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .background {
                shape
                    .fill(.black)
                    .overlay {
                        if expanded || isPill {
                            borderShape
                                .stroke(
                                    LinearGradient(
                                        colors: [
                                            .white.opacity(expanded ? 0.22 : 0.18),
                                            .white.opacity(expanded ? 0.11 : 0.12)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom),
                                    lineWidth: 0.5)
                        }
                    }
                    .shadow(
                        color: .black.opacity(expanded ? 0.56 : (isPill ? 0.34 : 0)),
                        radius: expanded ? 22 : 8,
                        y: expanded ? 10 : 3)
            }
            .padding(.top, topInset)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(
            Motion.isEnabled ? .spring(response: 0.34, dampingFraction: 0.80) : nil,
            value: expanded)
        .animation(
            Motion.isEnabled ? .spring(response: 0.28, dampingFraction: 0.84) : nil,
            value: state.closedPresentation)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Notch"))
    }

    private func topClearance(isPill: Bool) -> CGFloat {
        if screen.hasHardwareNotch { return max(28, ceil(screen.safeAreaTop) + 2) }
        return isPill ? 10 : 12
    }

    private func expandedContent(topClearance: CGFloat, sideInset: CGFloat) -> some View {
        let modules = coordinator.modules
        let activeModule = modules.first { $0.id == coordinator.state.selectedModuleID } ?? modules.first
        return VStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(modules, id: \.id) { module in
                    NotchTabPillButton(
                        module: module,
                        isSelected: module.id == activeModule?.id,
                        namespace: tabNamespace
                    ) {
                        if Motion.isEnabled {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                coordinator.selectModule(id: module.id)
                            }
                        } else {
                            coordinator.selectModule(id: module.id)
                        }
                    }
                }
                Spacer(minLength: 4)
                NotchSettingsIconButton {
                    coordinator.openSettings()
                }
            }
            .padding(.top, topClearance)

            if let activeModule {
                activeModule.makePageView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.bottom, 14)
    }
}

private struct NotchTabPillButton: View {
    let module: any NotchModule
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let fg: Color = isSelected ? .black : .white.opacity(isHovered ? 0.92 : 0.68)
        Button(action: action) {
            HStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Text(Image(systemName: module.systemImage))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(fg)
                    if module.hasActiveBadge && !isSelected {
                        Circle()
                            .fill(badgeColor)
                            .frame(width: 5, height: 5)
                            .offset(x: 2.5, y: -2)
                    }
                }
                if isSelected {
                    Text(verbatim: module.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .environment(\.colorScheme, isSelected ? .light : .dark)
            .padding(.horizontal, isSelected ? 9 : 7)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(.white)
                        .matchedGeometryEffect(id: "notchActiveTab", in: namespace)
                } else {
                    Capsule()
                        .fill(.white.opacity(isHovered ? 0.13 : 0.06))
                }
            }
        }
        .buttonStyle(NotchTactileButtonStyle(pressedScale: 0.95))
        .onHover { isHovered = $0 }
        .accessibilityLabel(module.title)
    }

    private var badgeColor: Color {
        switch module.id {
        case NotchModuleID.nowPlaying.rawValue: .pink
        case NotchModuleID.battery.rawValue: .green
        case NotchModuleID.dropTray.rawValue: .accentColor
        default: .orange
        }
    }
}

private struct NotchSettingsIconButton: View {
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(isHovered ? 0.88 : 0.52))
                .frame(width: 24, height: 24)
                .background(.white.opacity(isHovered ? 0.14 : 0.06), in: Circle())
        }
        .buttonStyle(NotchTactileButtonStyle(pressedScale: 0.92))
        .onHover { isHovered = $0 }
        .accessibilityLabel(String(localized: "Notch Settings"))
    }
}

/// Default 2-column unified dashboard pairing Now Playing / Calendar Glance with Live Drop Tray + utilities.
struct NotchHomeDashboardView: View {
    let coordinator: NotchCoordinator

    var body: some View {
        HStack(spacing: 10) {
            leftColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            rightColumn
                .frame(width: 204)
                .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var leftColumn: some View {
        if coordinator.nowPlaying.track != nil || coordinator.nowPlaying.needsAutomation != nil {
            NotchNowPlayingView(service: coordinator.nowPlaying, compact: true)
        } else {
            NotchHomeGlanceCard(
                calendarStore: coordinator.calendarStore,
                calendarCoordinator: coordinator.calendarCoordinator,
                nowPlaying: coordinator.nowPlaying,
                onOpenCalendar: { coordinator.selectModule(id: NotchModuleID.calendar.rawValue) })
        }
    }

    private var rightColumn: some View {
        VStack(spacing: 7) {
            NotchCompactDropTrayCard(
                target: coordinator.dropTarget,
                isDropTargeted: coordinator.state.isDropTargeted,
                isShelfEnabled: coordinator.isShelfEnabled,
                onOpenFullTray: { coordinator.selectModule(id: NotchModuleID.dropTray.rawValue) },
                onSendToShelf: { coordinator.sendTrayToShelf() },
                onSendItemToShelf: { coordinator.sendItemToShelf($0) })

            NotchQuickUtilityPillsRow(coordinator: coordinator)
        }
    }
}

/// Shown in the Home dashboard's left column when no media is active: upcoming calendar + quick player launch.
private struct NotchHomeGlanceCard: View {
    let calendarStore: CalendarStore
    let calendarCoordinator: CalendarCoordinator
    let nowPlaying: NotchNowPlayingService
    let onOpenCalendar: () -> Void

    var body: some View {
        let now = Date()
        let nextEvent = nextUpcomingEvent(at: now)
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                dateBadge(for: now)
                if calendarStore.access != .granted {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Calendar Access Needed")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("Enable Calendar to view today’s and tomorrow’s events.")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Button("Enable") {
                        Task { _ = await calendarCoordinator.setCalendarEnabled(true) }
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.white, in: Capsule())
                } else if let event = nextEvent {
                    eventSummary(event, now: now)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No Upcoming Events")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("Your schedule for today and tomorrow is clear.")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.54))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.42))
                ForEach(NotchMediaPlayer.allCases, id: \.self) { player in
                    Button(player.displayName) {
                        nowPlaying.launchPlayer(player)
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.84))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.09), in: Capsule())
                }
                Spacer(minLength: 0)
                if calendarStore.access == .granted {
                    Button(action: onOpenCalendar) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: 22, height: 22)
                            .background(.white.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .accessibilityLabel(String(localized: "Calendar"))
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                shape.fill(.white.opacity(0.05))
                RadialGradient(
                    colors: [
                        accentGlow(for: nextEvent).opacity(0.16),
                        .clear
                    ],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: 150)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.09), lineWidth: 0.5))
        }
    }

    private func dateBadge(for date: Date) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.red.opacity(0.95))
            Text(verbatim: date.formatted(.dateTime.day()))
                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(width: 44, height: 46)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 0.5))
    }

    private func eventSummary(_ event: MeetingEvent, now: Date) -> some View {
        let inProgress = event.isInProgress(now: now)
        let color = calendarColor(event)
        return HStack(spacing: 7) {
            Capsule()
                .fill(color)
                .frame(width: 3, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: event.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if inProgress {
                        Circle()
                            .fill(.green)
                            .frame(width: 5, height: 5)
                    }
                    Text(verbatim: eventTime(event, now: now))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(inProgress ? .green : .white.opacity(0.58))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if event.link != nil {
                Button("Join") {
                    calendarCoordinator.join(event)
                }
                .buttonStyle(NotchTactileButtonStyle())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.white, in: Capsule())
            } else {
                Button {
                    calendarCoordinator.openInCalendar(event)
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.09), in: Circle())
                }
                .buttonStyle(NotchTactileButtonStyle())
                .accessibilityLabel(String(localized: "Open in Calendar"))
            }
        }
    }

    private func nextUpcomingEvent(at now: Date) -> MeetingEvent? {
        guard calendarStore.access == .granted else { return nil }
        let endOfTomorrow = Calendar.current.date(
            byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) ?? now
        return UpcomingWindow.agenda(from: calendarStore.events, now: now)
            .first { $0.start < endOfTomorrow }
    }

    private func calendarColor(_ event: MeetingEvent) -> Color {
        guard let color = event.calendarColor else { return .red }
        return Color(red: color.red, green: color.green, blue: color.blue)
    }

    private func accentGlow(for event: MeetingEvent?) -> Color {
        if let event { return calendarColor(event) }
        return .red
    }

    private func eventTime(_ event: MeetingEvent, now: Date) -> String {
        let isToday = Calendar.current.isDate(event.start, inSameDayAs: now)
        if event.isAllDay {
            return isToday ? String(localized: "Today, All Day") : String(localized: "Tomorrow, All Day")
        }
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let end = event.end.formatted(date: .omitted, time: .shortened)
        return isToday ? "\(start) – \(end)" : String(localized: "Tomorrow, \(start) – \(end)")
    }
}

/// Interactive Keep Awake toggle pill, Battery % ring pill, and live Timer countdown pill.
private struct NotchQuickUtilityPillsRow: View {
    let coordinator: NotchCoordinator

    var body: some View {
        let awakeActive = coordinator.keepAwakeCoordinator.session.isActive
        let battery = coordinator.state.batteryStatus
        let runningTimer = TimerOrder.sorted(coordinator.timerCoordinator.store.timers, at: .now)
            .first { !$0.isPaused }

        HStack(spacing: 6) {
            keepAwakePill(isActive: awakeActive)
            batteryPill(status: battery)
            timerPill(running: runningTimer)
        }
        .frame(height: 30)
    }

    private func keepAwakePill(isActive: Bool) -> some View {
        Button {
            coordinator.toggleKeepAwakeFromNotch()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isActive ? "cup.and.heat.waves.fill" : "cup.and.saucer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? .orange : .white.opacity(0.68))
                if isActive {
                    Circle()
                        .fill(.orange)
                        .frame(width: 4.5, height: 4.5)
                        .shadow(color: .orange.opacity(0.75), radius: 3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                isActive ? Color.orange.opacity(0.18) : Color.white.opacity(0.065),
                in: Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        isActive ? Color.orange.opacity(0.45) : Color.white.opacity(0.1),
                        lineWidth: 0.5))
        }
        .buttonStyle(NotchTactileButtonStyle())
        .accessibilityLabel(String(localized: "Keep Awake"))
    }

    private func batteryPill(status: NotchBatteryStatus) -> some View {
        let color = batteryAccent(status)
        return Button {
            coordinator.selectModule(id: NotchModuleID.battery.rawValue)
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.15), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: CGFloat(status.percentage) / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if status.isCharging || !status.hasBattery {
                        Image(systemName: status.hasBattery ? "bolt.fill" : "powerplug.fill")
                            .font(.system(size: 6.5, weight: .bold))
                            .foregroundStyle(color)
                    }
                }
                .frame(width: 15, height: 15)

                Text(verbatim: status.hasBattery ? "\(status.percentage)%" : "AC")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(status.isCharging ? .green : .white.opacity(0.86))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
            .background(.white.opacity(0.065), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(NotchTactileButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(String(localized: "Battery"))
    }

    @ViewBuilder
    private func timerPill(running: TimerItem?) -> some View {
        Button {
            coordinator.selectModule(id: NotchModuleID.timers.rawValue)
        } label: {
            if let running {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        Text(verbatim: TimerFormatting.clock(running.remaining(at: timeline.date)))
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxHeight: .infinity)
                .background(.orange.opacity(0.16), in: Capsule())
                .overlay(Capsule().stroke(.orange.opacity(0.4), lineWidth: 0.5))
            } else {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 34, height: 30)
                    .background(.white.opacity(0.065), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
            }
        }
        .buttonStyle(NotchTactileButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(String(localized: "Timers"))
    }

    private func batteryAccent(_ status: NotchBatteryStatus) -> Color {
        if !status.hasBattery || status.isCharging || status.isCharged { return .green }
        if status.percentage <= 20 { return .red }
        if status.percentage <= 35 { return .orange }
        return .white
    }
}
