import AppKit
@preconcurrency import ApplicationServices

@MainActor
enum WindowGestureLiveTarget {
    case externalWindow(
        pid: pid_t,
        bundleID: String?,
        appName: String,
        application: AXUIElement,
        window: AXUIElement,
        frame: CGRect,
        isFullScreen: Bool
    )
    case dockApp(app: NSRunningApplication, appName: String, cursor: CGPoint)

    var appName: String {
        switch self {
        case .externalWindow(_, _, let name, _, _, _, _), .dockApp(_, let name, _):
            return name
        }
    }
}

@MainActor
enum WindowGestureTargetResolver {
    private static let frameMatchTolerance: CGFloat = 8
    private static let hitTestTimeout: Float = 0.4

    static func resolve(
        zone: WindowGestureTargetZone,
        cursor: CGPoint,
        excludedBundleIDs: [String]
    ) -> WindowGestureLiveTarget? {
        guard Permissions.isAccessibilityTrusted() else { return nil }

        switch zone {
        case .none:
            return nil
        case .menuBar:
            return resolveFrontmostWindow(excludedBundleIDs: excludedBundleIDs)
        case .dock(let dockCursor):
            return resolveDockApp(at: dockCursor, excludedBundleIDs: excludedBundleIDs)
        case .titlebar(let candidate), .supercharge(let candidate):
            return resolveCandidateWindow(candidate, cursor: cursor)
        }
    }

    private static func resolveFrontmostWindow(
        excludedBundleIDs: [String]
    ) -> WindowGestureLiveTarget? {
        guard let app = FrontmostApp.current ?? NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            !app.isTerminated
        else { return nil }

        if WindowGestureExclusionPolicy.isExcluded(
            bundleID: app.bundleIdentifier,
            excludedBundleIDs: excludedBundleIDs
        ) {
            return nil
        }

        let application = AXWindowAccess.application(for: app.processIdentifier, timeout: hitTestTimeout)
        guard let window = AXWindowAccess.targetWindow(in: application),
            let frame = AXWindowAccess.frame(of: window)
        else { return nil }

        AXUIElementSetMessagingTimeout(window, hitTestTimeout)
        return .externalWindow(
            pid: app.processIdentifier,
            bundleID: app.bundleIdentifier,
            appName: app.localizedName ?? app.bundleIdentifier ?? "",
            application: application,
            window: window,
            frame: frame,
            isFullScreen: AXWindowAccess.isFullScreen(window)
        )
    }

    private static func resolveCandidateWindow(
        _ candidate: WindowGestureCandidate,
        cursor: CGPoint
    ) -> WindowGestureLiveTarget? {
        let pid = pid_t(candidate.pid)
        guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }

        let runningApp = NSRunningApplication(processIdentifier: pid)
        let appName = runningApp?.localizedName ?? candidate.bundleID ?? ""
        let application = AXWindowAccess.application(for: pid, timeout: hitTestTimeout)

        let window =
            windowMatching(candidate, in: application)
            ?? hitTestWindow(at: cursor, expectedPID: pid)
            ?? AXWindowAccess.targetWindow(in: application)

        guard let window else { return nil }
        AXUIElementSetMessagingTimeout(window, hitTestTimeout)
        let frame = AXWindowAccess.frame(of: window) ?? candidate.frame
        return .externalWindow(
            pid: pid,
            bundleID: candidate.bundleID ?? runningApp?.bundleIdentifier,
            appName: appName,
            application: application,
            window: window,
            frame: frame,
            isFullScreen: AXWindowAccess.isFullScreen(window)
        )
    }

    private static func windowMatching(
        _ candidate: WindowGestureCandidate,
        in application: AXUIElement
    ) -> AXUIElement? {
        let windows = AXWindowAccess.windows(in: application)
        if candidate.windowID != 0,
            let byID = windows.first(where: { AXWindowAccess.windowID(of: $0) == candidate.windowID })
        {
            return byID
        }
        return windows.first { element in
            guard let frame = AXWindowAccess.frame(of: element) else { return false }
            return abs(frame.minX - candidate.frame.minX) <= frameMatchTolerance
                && abs(frame.minY - candidate.frame.minY) <= frameMatchTolerance
                && abs(frame.width - candidate.frame.width) <= frameMatchTolerance
                && abs(frame.height - candidate.frame.height) <= frameMatchTolerance
        }
    }

    private static func hitTestWindow(at cursor: CGPoint, expectedPID: pid_t) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, hitTestTimeout)
        var rawElement: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(systemWide, Float(cursor.x), Float(cursor.y), &rawElement)
                == .success,
            let element = rawElement
        else { return nil }

        var elementPID: pid_t = 0
        guard AXUIElementGetPid(element, &elementPID) == .success, elementPID == expectedPID else {
            return nil
        }

        if let window = AXWindowAccess.element(element, kAXWindowAttribute),
            AXWindowAccess.isEligible(window)
        {
            return window
        }

        var current: AXUIElement? = element
        for _ in 0..<8 {
            guard let node = current else { break }
            if AXWindowAccess.string(node, kAXRoleAttribute) == (kAXWindowRole as String),
                AXWindowAccess.isEligible(node)
            {
                return node
            }
            current = AXWindowAccess.element(node, kAXParentAttribute)
        }
        return nil
    }

    private static func resolveDockApp(
        at cursor: CGPoint,
        excludedBundleIDs: [String]
    ) -> WindowGestureLiveTarget? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, hitTestTimeout)
        var rawElement: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(systemWide, Float(cursor.x), Float(cursor.y), &rawElement)
                == .success,
            let element = rawElement
        else { return nil }

        guard let dockItem = findDockItem(startingAt: element) else { return nil }
        let title = AXWindowAccess.string(dockItem, kAXTitleAttribute)
        let itemURL = dockItemURL(dockItem)

        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }

        let matchedApp: NSRunningApplication? =
            if let itemURL {
                runningApps.first {
                    $0.bundleURL?.standardizedFileURL == itemURL.standardizedFileURL
                } ?? title.flatMap { name in runningApps.first { $0.localizedName == name } }
            } else if let title {
                runningApps.first { $0.localizedName == title }
            } else {
                nil
            }

        guard let app = matchedApp,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }

        if WindowGestureExclusionPolicy.isExcluded(
            bundleID: app.bundleIdentifier,
            excludedBundleIDs: excludedBundleIDs
        ) {
            return nil
        }

        return .dockApp(
            app: app,
            appName: app.localizedName ?? title ?? app.bundleIdentifier ?? "",
            cursor: cursor
        )
    }

    private static func findDockItem(startingAt element: AXUIElement) -> AXUIElement? {
        var current: AXUIElement? = element
        for _ in 0..<6 {
            guard let node = current else { break }
            if AXWindowAccess.string(node, kAXRoleAttribute) == "AXDockItem" {
                return node
            }
            current = AXWindowAccess.element(node, kAXParentAttribute)
        }
        return nil
    }

    private static func dockItemURL(_ element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value) == .success
        else { return nil }
        return value as? URL
    }
}
