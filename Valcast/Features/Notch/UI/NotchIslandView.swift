import AppKit
import SwiftUI

/// How far a closed island swells under the pointer, and the panel room reserved for it.
enum NotchHoverLift {
    static let growWidth: CGFloat = 8
    static let growHeight: CGFloat = 2
    static let padX: CGFloat = 8
    static let padBottom: CGFloat = 5
}

private enum NotchMotion {
    /// Dynamic Island spring: fluid organic enter/exit without stiffness or wobble.
    static let open = Animation.spring(duration: 0.42, bounce: 0.16)
    static let close = Animation.spring(duration: 0.34, bounce: 0.06)
    static let hover = Animation.spring(duration: 0.24, bounce: 0.12)
    static let presentation = Animation.spring(duration: 0.32, bounce: 0.12)
    static let contentIn = Animation.spring(duration: 0.36, bounce: 0.05).delay(0.05)
    static let contentOut = Animation.easeOut(duration: 0.14)
    static let wingsOut = Animation.easeOut(duration: 0.08)
    static let wingsIn = Animation.easeOut(duration: 0.18).delay(0.14)
}

private struct NotchShellAnimationKey: Equatable {
    let expanded: Bool
    let hovered: Bool
    let presentation: NotchClosedPresentation
}

struct NotchIslandView: View {
    let screen: NotchScreenMetrics
    let nonNotchStyle: NotchNonNotchStyle
    let coordinator: NotchCoordinator

    @Namespace private var tabNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Trails `isExpanded` by one frame on open so the panel host expands before the spring begins.
    @State private var presented = false
    /// Stays mounted briefly on close so `contentOut` plays instead of dropping on frame 0.
    @State private var keepsExpandedContent = false
    @State private var unmountTask: Task<Void, Never>?
    /// Tracks the single active shell curve so hover never hijacks an open or close spring.
    @State private var shellAnimation: Animation = NotchMotion.open

    var body: some View {
        let state = coordinator.state
        let isExpanded = state.isExpanded(on: screen.displayID)
        let expanded = presented
        // Keep hover swell on the 1-frame host-prep tick so opening never recoils before expanding.
        let hovered = state.hoveredDisplayID == screen.displayID && !expanded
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
        let openCorners = NotchGeometry.corners(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: true)
        let openWidth = expandedSize.width + (isPill ? 0 : openCorners.top * 2)
        let width = expanded
            ? openWidth
            : closedTotalWidth + (hovered ? NotchHoverLift.growWidth : 0)
        let height = expanded
            ? expandedSize.height : closedBase.height + (hovered ? NotchHoverLift.growHeight : 0)
        let topInset = NotchGeometry.topInset(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: expanded)
        let shape = NotchShape(
            topCornerRadius: corners.top,
            bottomCornerRadius: corners.bottom,
            isFloatingPill: isPill)
        let closedCorners = NotchGeometry.corners(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: false)
        let housingShape = NotchShape(
            topCornerRadius: closedCorners.top,
            bottomCornerRadius: closedCorners.bottom,
            isFloatingPill: false)
        let borderShape = NotchBorderShape(
            topCornerRadius: corners.top,
            bottomCornerRadius: corners.bottom,
            isFloatingPill: isPill)
        let shellKey = NotchShellAnimationKey(
            expanded: expanded,
            hovered: hovered,
            presentation: state.closedPresentation)
        let motionAllowed = Motion.isEnabled && !reduceMotion

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if state.closedPresentation != .idle {
                    NotchClosedWingsView(
                        presentation: state.closedPresentation,
                        artwork: coordinator.nowPlaying.artwork,
                        artworkTint: coordinator.nowPlaying.artworkTint,
                        microphoneApp: coordinator.microphoneApp,
                        centerGapWidth: isPill ? 24 : closedBase.width)
                        .padding(.horizontal, isPill ? 4 : corners.top)
                        .frame(width: closedTotalWidth, height: closedBase.height)
                        .opacity(expanded ? 0 : 1)
                        .scaleEffect(expanded && motionAllowed ? 0.90 : 1, anchor: .top)
                        .allowsHitTesting(!expanded)
                        .animation(
                            motionAllowed
                                ? (expanded ? NotchMotion.wingsOut : NotchMotion.wingsIn)
                                : nil,
                            value: expanded)
                        .transition(reduceMotion ? .opacity : AnyTransition(NotchWingsTransition()))
                }
                if keepsExpandedContent || isExpanded || expanded {
                    expandedContent(
                        topClearance: topClearance(isPill: isPill),
                        sideInset: isPill ? 14 : openCorners.top + 14)
                        .frame(width: openWidth, height: expandedSize.height)
                        .opacity(expanded ? 1 : 0)
                        .scaleEffect(expanded || !motionAllowed ? 1 : 0.93, anchor: .top)
                        .offset(y: expanded || !motionAllowed ? 0 : -8)
                        .allowsHitTesting(expanded)
                        .animation(
                            motionAllowed
                                ? (expanded ? NotchMotion.contentIn : NotchMotion.contentOut)
                                : nil,
                            value: expanded)
                }
            }
            .frame(width: width, height: height, alignment: .top)
            .clipShape(shape)
            .background {
                NotchIslandSurface(
                    shape: shape,
                    borderShape: borderShape,
                    expanded: expanded,
                    isPill: isPill,
                    housing: screen.hasHardwareNotch && !isPill ? housingShape : nil,
                    housingSize: CGSize(
                        width: closedBase.width + closedCorners.top * 2, height: closedBase.height),
                    mountsGlass: keepsExpandedContent || isExpanded || expanded,
                    material: coordinator.islandMaterial)
            }
            .padding(.top, topInset)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(motionAllowed ? shellAnimation : nil, value: shellKey)
        .onAppear {
            presented = isExpanded
            keepsExpandedContent = isExpanded
        }
        .onDisappear {
            unmountTask?.cancel()
            unmountTask = nil
        }
        .onChange(of: hovered) { _, _ in
            guard !isExpanded, !presented else { return }
            shellAnimation = NotchMotion.hover
        }
        .onChange(of: state.closedPresentation) { _, _ in
            guard !isExpanded, !presented else { return }
            shellAnimation = NotchMotion.presentation
        }
        .onChange(of: isExpanded) { _, open in
            unmountTask?.cancel()
            unmountTask = nil
            guard open else {
                shellAnimation = NotchMotion.close
                presented = false
                guard motionAllowed else {
                    keepsExpandedContent = false
                    return
                }
                let displayID = screen.displayID
                unmountTask = Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled, !coordinator.state.isExpanded(on: displayID) else {
                        return
                    }
                    keepsExpandedContent = false
                    unmountTask = nil
                }
                return
            }
            keepsExpandedContent = true
            // Start on the next display tick so the expanded panel frame is already committed.
            DispatchQueue.main.async {
                guard coordinator.state.isExpanded(on: screen.displayID) else { return }
                shellAnimation = NotchMotion.open
                presented = true
            }
        }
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
                        coordinator.selectModule(id: module.id)
                    }
                }
                Spacer(minLength: 4)
                NotchSettingsIconButton {
                    coordinator.openSettings()
                }
            }
            .padding(.top, topClearance)

            ZStack(alignment: .topLeading) {
                if let activeModule {
                    activeModule.makePageView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .id(activeModule.id)
                        .transition(pageSwap)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, sideInset)
        .padding(.bottom, 14)
        // Dashboard shortcuts select pages too, so the tab slide and page swap animate on the value.
        .animation(
            NotchMicroMotion.ifEnabled(.spring(response: 0.28, dampingFraction: 0.82)),
            value: coordinator.state.selectedModuleID)
    }
}

extension NotchIslandView {
    /// A plain crossfade; the tab indicator carries the spring, so pages don't smear a blur.
    fileprivate var pageSwap: AnyTransition {
        guard Motion.isEnabled, !reduceMotion else { return .identity }
        return .opacity.animation(.easeInOut(duration: 0.18))
    }
}

/// Live-activity wings grow out of the notch: they scale about its centre while blurring in.
private struct NotchWingsTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .scaleEffect(phase.isIdentity ? 1 : 0.85)
            .blur(radius: phase.isIdentity ? 0 : 3)
            .opacity(phase.isIdentity ? 1 : 0)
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
        .buttonStyle(NotchTactileButtonStyle())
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
        .buttonStyle(NotchTactileButtonStyle())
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
                    .contentTransition(.symbolEffect(.replace))
                if isActive {
                    Circle()
                        .fill(.orange)
                        .frame(width: 4.5, height: 4.5)
                        .shadow(color: .orange.opacity(0.75), radius: 3)
                        .transition(.scale.combined(with: .opacity))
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
            .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: isActive)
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
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: 15, height: 15)

                Text(verbatim: status.hasBattery ? "\(status.percentage)%" : "AC")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(status.isCharging ? .green : .white.opacity(0.86))
                    .contentTransition(.numericText(value: Double(status.percentage)))
                    .lineLimit(1)
            }
            .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: status)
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
                        let label = TimerFormatting.clock(running.remaining(at: timeline.date))
                        Text(verbatim: label)
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.orange)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.tick), value: label)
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
