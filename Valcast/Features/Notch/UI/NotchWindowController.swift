import AppKit
import SwiftUI

/// Owns one NotchPanel per eligible display and reconciles frames without blocking menu-bar clicks.
@MainActor
final class NotchWindowController {
    private final class Entry {
        let panel: NotchPanel
        let host: NotchHostingView<AnyView>
        var screen: NSScreen
        var metrics: NotchScreenMetrics
        var shrinkTask: Task<Void, Never>?

        init(
            panel: NotchPanel,
            host: NotchHostingView<AnyView>,
            screen: NSScreen,
            metrics: NotchScreenMetrics
        ) {
            self.panel = panel
            self.host = host
            self.screen = screen
            self.metrics = metrics
        }
    }

    private var entries: [CGDirectDisplayID: Entry] = [:]
    private unowned let coordinator: NotchCoordinator

    init(coordinator: NotchCoordinator) {
        self.coordinator = coordinator
    }

    func metrics(for displayID: CGDirectDisplayID) -> NotchScreenMetrics? {
        entries[displayID]?.metrics
    }

    var activeDisplayIDs: [CGDirectDisplayID] {
        Array(entries.keys)
    }

    func preferredDisplayID(near point: NSPoint) -> CGDirectDisplayID? {
        if let hit = entries.values.first(where: { $0.metrics.frame.contains(point) }) {
            return hit.metrics.displayID
        }
        return entries.values.first(where: { $0.metrics.isMain })?.metrics.displayID
            ?? entries.keys.first
    }

    func reconcile(
        mode: NotchScreenMode,
        nonNotchStyle: NotchNonNotchStyle,
        allowsFullScreen: Bool
    ) {
        let live = NotchScreenMonitor.currentMetrics()
        let byID = Dictionary(uniqueKeysWithValues: live.map { ($0.metrics.displayID, $0) })
        let selected = NotchGeometry.selectScreens(
            from: live.map(\.metrics), mode: mode, nonNotchStyle: nonNotchStyle)
        let wantedIDs = Set(selected.map(\.displayID))

        for id in Array(entries.keys) where !wantedIDs.contains(id) {
            removeEntry(for: id)
        }

        for metrics in selected {
            guard let pair = byID[metrics.displayID] else { continue }
            let id = metrics.displayID
            let shouldHideForFullScreen =
                !allowsFullScreen && NotchScreenMonitor.hasFullScreenWindow(on: pair.screen)

            if let entry = entries[id] {
                entry.screen = pair.screen
                entry.metrics = metrics
                entry.panel.applyFullScreenBehavior(allowsFullScreen)
                entry.host.rootView = makeRootView(metrics: metrics, nonNotchStyle: nonNotchStyle)
                if shouldHideForFullScreen {
                    entry.panel.orderOut(nil)
                } else {
                    applyFrame(for: entry, nonNotchStyle: nonNotchStyle, immediate: true)
                    entry.panel.orderFrontRegardless()
                }
            } else {
                let frame = closedPanelFrame(for: metrics, nonNotchStyle: nonNotchStyle)
                let panel = NotchPanel(contentRect: frame, allowsFullScreen: allowsFullScreen)
                let host = NotchHostingView(
                    rootView: makeRootView(metrics: metrics, nonNotchStyle: nonNotchStyle))
                host.frame = NSRect(origin: .zero, size: frame.size)
                host.autoresizingMask = [.width, .height]
                wireHost(host, displayID: id)
                panel.contentView = host
                let entry = Entry(panel: panel, host: host, screen: pair.screen, metrics: metrics)
                entries[id] = entry
                if !shouldHideForFullScreen {
                    applyFrame(for: entry, nonNotchStyle: nonNotchStyle, immediate: true)
                    panel.orderFrontRegardless()
                }
            }
        }
    }

    func updateFrames(nonNotchStyle: NotchNonNotchStyle, immediate: Bool = false) {
        for entry in entries.values {
            applyFrame(for: entry, nonNotchStyle: nonNotchStyle, immediate: immediate)
        }
    }

    func updateFullScreenVisibility(allowsFullScreen: Bool, nonNotchStyle: NotchNonNotchStyle) {
        for entry in entries.values {
            entry.panel.applyFullScreenBehavior(allowsFullScreen)
            let hide = !allowsFullScreen && NotchScreenMonitor.hasFullScreenWindow(on: entry.screen)
            if hide {
                if coordinator.state.expandedDisplayID == entry.metrics.displayID {
                    coordinator.collapse(immediate: true)
                }
                entry.panel.orderOut(nil)
            } else {
                applyFrame(for: entry, nonNotchStyle: nonNotchStyle, immediate: true)
                entry.panel.orderFrontRegardless()
            }
        }
    }

    func teardown() {
        for id in Array(entries.keys) {
            removeEntry(for: id)
        }
    }

    private func removeEntry(for id: CGDirectDisplayID) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        entry.shrinkTask?.cancel()
        entry.shrinkTask = nil
        entry.panel.orderOut(nil)
        entry.panel.contentView = nil
        entry.panel.close()
    }

    private func makeRootView(
        metrics: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> AnyView {
        AnyView(
            NotchIslandView(
                screen: metrics,
                nonNotchStyle: nonNotchStyle,
                coordinator: coordinator
            )
            .motionScope())
    }

    private func wireHost(_ host: NotchHostingView<AnyView>, displayID: CGDirectDisplayID) {
        host.onMouseEntered = { [weak coordinator] in
            coordinator?.handleMouseEntered(displayID: displayID)
        }
        host.onMouseExited = { [weak coordinator] in
            coordinator?.handleMouseExited(displayID: displayID)
        }
        host.onClosedClick = { [weak coordinator] modifiers in
            coordinator?.handleClosedClick(on: displayID, modifiers: modifiers)
        }
        host.closedDragFile = { [weak coordinator] in
            coordinator?.flashedFile
        }
        host.onDragEntered = { [weak coordinator] in
            coordinator?.handleDirectDragEntered(displayID: displayID)
        }
        host.onDragExited = { [weak coordinator] in
            coordinator?.handleDirectDragExited()
        }
        host.onFilesDropped = { [weak coordinator] urls in
            coordinator?.handleFilesDropped(urls, on: displayID)
        }
    }

    private func applyFrame(
        for entry: Entry,
        nonNotchStyle: NotchNonNotchStyle,
        immediate: Bool
    ) {
        let isExpanded = coordinator.state.isExpanded(on: entry.metrics.displayID)
        entry.host.isExpanded = isExpanded

        if isExpanded {
            entry.shrinkTask?.cancel()
            entry.shrinkTask = nil
            let hostFrame = NotchGeometry.expandedHostFrame(
                on: entry.metrics, nonNotchStyle: nonNotchStyle)
            if entry.panel.frame != hostFrame {
                entry.panel.setFrame(hostFrame, display: false)
                entry.panel.contentView?.layoutSubtreeIfNeeded()
            }
            let expandedFrame = NotchGeometry.expandedFrame(
                on: entry.metrics, nonNotchStyle: nonNotchStyle)
            entry.host.interactiveRect = localRect(expandedFrame, inside: hostFrame)
            return
        }

        let targetFrame = closedPanelFrame(for: entry.metrics, nonNotchStyle: nonNotchStyle)
        let localClosed = closedInteractiveRect(in: targetFrame, hovered: isHovered(entry))

        if immediate || entry.panel.frame.height <= targetFrame.height + 2 {
            entry.shrinkTask?.cancel()
            entry.shrinkTask = nil
            if entry.panel.frame != targetFrame {
                entry.panel.setFrame(targetFrame, display: false)
            }
            entry.host.interactiveRect = localClosed
            return
        }

        // Keep the host frame during the collapse spring, then tighten to free the menu bar.
        let currentFrame = entry.panel.frame
        entry.host.interactiveRect = localRect(
            localClosed.offsetBy(dx: targetFrame.minX, dy: targetFrame.minY), inside: currentFrame)
        entry.shrinkTask?.cancel()
        let settleSeconds = Motion.duration(0.55)
        entry.shrinkTask = Task { [weak self, weak entry] in
            if settleSeconds > 0 {
                try? await Task.sleep(for: .seconds(settleSeconds))
            }
            guard !Task.isCancelled, let self, let entry else { return }
            guard !self.coordinator.state.isExpanded(on: entry.metrics.displayID) else { return }
            let settled = self.closedPanelFrame(
                for: entry.metrics, nonNotchStyle: nonNotchStyle)
            entry.panel.setFrame(settled, display: false)
            entry.host.interactiveRect = self.closedInteractiveRect(
                in: settled, hovered: self.isHovered(entry))
            entry.shrinkTask = nil
        }
    }

    private func closedPanelFrame(
        for metrics: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> CGRect {
        let wing = CGFloat(coordinator.state.closedPresentation.wingWidth)
        let silhouette = NotchGeometry.silhouette(for: metrics, nonNotchStyle: nonNotchStyle)
            ?? .attachedNotch
        let corners = NotchGeometry.corners(
            for: metrics, nonNotchStyle: nonNotchStyle, expanded: false)
        let earPad: CGFloat = silhouette == .floatingPill ? 0 : corners.top
        let base = NotchGeometry.closedFrame(
            on: metrics,
            nonNotchStyle: nonNotchStyle,
            leadingWing: wing + earPad,
            trailingWing: wing + earPad)
        let shadowPad: CGFloat = silhouette == .floatingPill ? 8 : 0
        let hover = coordinator.state.isHovered(on: metrics.displayID)
        let padX = shadowPad + (hover ? NotchHoverLift.padX : 0)
        let padBottom = shadowPad + (hover ? NotchHoverLift.padBottom : 0)
        let minY = base.minY - padBottom
        // Pin maxY to screen.maxY just like expandedHostFrame so open/close never shifts vertically.
        return CGRect(
            x: base.minX - padX,
            y: minY,
            width: base.width + padX * 2,
            height: metrics.frame.maxY - minY)
    }

    private func isHovered(_ entry: Entry) -> Bool {
        coordinator.state.isHovered(on: entry.metrics.displayID)
    }

    /// The hover lift's room stays outside the hit rect so the swell never widens what it catches.
    private func closedInteractiveRect(in frame: CGRect, hovered: Bool) -> NSRect {
        let padX: CGFloat = hovered ? NotchHoverLift.padX : 0
        let padBottom: CGFloat = hovered ? NotchHoverLift.padBottom : 0
        return NSRect(
            x: padX,
            y: padBottom,
            width: frame.width - padX * 2,
            height: frame.height - padBottom)
    }

    private func localRect(_ screenRect: CGRect, inside hostFrame: CGRect) -> NSRect {
        NSRect(
            x: screenRect.minX - hostFrame.minX,
            y: screenRect.minY - hostFrame.minY,
            width: screenRect.width,
            height: screenRect.height)
    }
}
