import AppKit
import CoreGraphics
// `@preconcurrency` downgrades AX diagnostics: the attribute keys are constant C globals.
@preconcurrency import ApplicationServices

/// Reads menu bar items on demand using public CGWindowList and Accessibility extras APIs.
@MainActor
enum MenuBarItemScanner {
    static let statusWindowLayer = Int(CGWindowLevelForKey(.statusWindow))
    static let popUpMenuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))

    static func scan(
        dividerWindowIDs: Set<CGWindowID>,
        dividerFrames: MenuBarDividerFrames
    ) -> [MenuBarItem] {
        let primaryScreen = NSScreen.primary
        let menuBarHeight = menuBarHeight(for: primaryScreen)
        let screenWidth = primaryScreen?.frame.width ?? 1440
        let rawWindows = readWindows(options: [.optionAll])
        let axCandidates = Permissions.isAccessibilityTrusted() ? readAXExtras() : []
        return MenuBarItemParser.parse(
            windows: rawWindows,
            axCandidates: axCandidates,
            ownPID: ProcessInfo.processInfo.processIdentifier,
            dividerWindowIDs: dividerWindowIDs,
            dividerFrames: dividerFrames,
            menuBarHeight: menuBarHeight,
            screenWidth: screenWidth,
            statusWindowLayer: statusWindowLayer)
    }

    /// Scans running apps in parallel off-main so opening the floating bar never freezes the UI.
    static func scanAsync(
        dividerWindowIDs: Set<CGWindowID>,
        dividerFrames: MenuBarDividerFrames
    ) async -> [MenuBarItem] {
        let primaryScreen = NSScreen.primary
        let menuBarHeight = menuBarHeight(for: primaryScreen)
        let screenWidth = primaryScreen?.frame.width ?? 1440
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps: [(pid: pid_t, name: String)] = NSWorkspace.shared.runningApplications.compactMap {
            guard $0.processIdentifier > 0 else { return nil }
            return ($0.processIdentifier, $0.localizedName ?? "")
        }
        let axTrusted = Permissions.isAccessibilityTrusted()
        return await scanOffMain(
            apps: apps,
            axTrusted: axTrusted,
            ownPID: ownPID,
            dividerWindowIDs: dividerWindowIDs,
            dividerFrames: dividerFrames,
            menuBarHeight: menuBarHeight,
            screenWidth: screenWidth,
            statusWindowLayer: statusWindowLayer)
    }

    @concurrent
    private static func scanOffMain(
        apps: [(pid: pid_t, name: String)],
        axTrusted: Bool,
        ownPID: pid_t,
        dividerWindowIDs: Set<CGWindowID>,
        dividerFrames: MenuBarDividerFrames,
        menuBarHeight: CGFloat,
        screenWidth: CGFloat,
        statusWindowLayer: Int
    ) async -> [MenuBarItem] {
        let rawWindows = readWindows(options: [.optionAll])
        let axCandidates: [MenuBarAXCandidate] =
            if axTrusted {
                await withTaskGroup(of: [MenuBarAXCandidate].self) { group in
                    for app in apps {
                        group.addTask {
                            readAXExtras(forPID: app.pid, ownerName: app.name, timeout: 0.08)
                        }
                    }
                    var combined: [MenuBarAXCandidate] = []
                    for await part in group {
                        combined.append(contentsOf: part)
                    }
                    return combined
                }
            } else {
                []
            }
        return MenuBarItemParser.parse(
            windows: rawWindows,
            axCandidates: axCandidates,
            ownPID: ownPID,
            dividerWindowIDs: dividerWindowIDs,
            dividerFrames: dividerFrames,
            menuBarHeight: menuBarHeight,
            screenWidth: screenWidth,
            statusWindowLayer: statusWindowLayer)
    }

    static func isAnyMenuOpen(ignoredWindowIDs: Set<CGWindowID>) -> Bool {
        let menuBarHeight = menuBarHeight(for: NSScreen.primary)
        let onScreen = readWindows(options: [.optionOnScreenOnly, .excludeDesktopElements])
        return MenuBarItemParser.isAnyMenuOpen(
            onScreenWindows: onScreen,
            menuBarHeight: menuBarHeight,
            statusWindowLayer: statusWindowLayer,
            popUpMenuLayer: popUpMenuLayer,
            ignoredWindowIDs: ignoredWindowIDs)
    }

    /// Re-queries only the target item's process so click-forwarding stays sub-millisecond.
    static func liveFrame(for item: MenuBarItem) -> CGRect? {
        if let windowID = item.windowID {
            let list = readWindows(options: [.optionIncludingWindow], relativeTo: windowID)
            if let match = list.first, match.frame.width >= 4, match.frame.height >= 4 {
                return match.frame
            }
        }
        guard Permissions.isAccessibilityTrusted() else { return item.frame }
        let candidates = readAXExtras(forPID: item.ownerPID, ownerName: item.ownerName)
        if !item.identifier.isEmpty,
            let byID = candidates.first(where: { $0.identifier == item.identifier })
        {
            return byID.frame
        }
        if !item.itemTitle.isEmpty,
            let byTitle = candidates.first(where: {
                $0.title.localizedCaseInsensitiveContains(item.itemTitle)
            })
        {
            return byTitle.frame
        }
        return candidates.first?.frame ?? item.frame
    }

    /// Returns the right edge of the frontmost app's menus in AppKit screen coordinates.
    static func frontmostAppMenuRightEdge(on screen: NSScreen) -> CGFloat {
        let fallback = screen.frame.minX + 360
        guard Permissions.isAccessibilityTrusted(),
            let frontmost = NSWorkspace.shared.frontmostApplication
        else { return fallback }
        let appElement = AXUIElementCreateApplication(frontmost.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.15)
        var barRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &barRef)
                == .success,
            let bar = asAXElement(barRef)
        else { return fallback }
        var childrenRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenRef)
                == .success,
            let children = childrenRef as? [AXUIElement], !children.isEmpty
        else { return fallback }
        var maxX = screen.frame.minX
        for child in children {
            if let frame = axFrame(of: child) {
                maxX = max(maxX, frame.maxX)
            }
        }
        return maxX > screen.frame.minX ? maxX + 12 : fallback
    }

    static func appKitItemFrames(
        dividerWindowIDs: Set<CGWindowID>,
        dividerFrames: MenuBarDividerFrames
    ) -> [CGRect] {
        guard let primary = NSScreen.primary else { return [] }
        let primaryHeight = primary.frame.height
        let items = scan(dividerWindowIDs: dividerWindowIDs, dividerFrames: dividerFrames)
        var frames: [CGRect] = items.filter { !$0.isOffScreen }.map { item in
            CGRect(
                x: item.frame.minX,
                y: primaryHeight - item.frame.maxY,
                width: item.frame.width,
                height: item.frame.height)
        }
        for quartz in [
            dividerFrames.toggle, dividerFrames.hiddenDivider, dividerFrames.alwaysHiddenDivider
        ].compactMap({ $0 }) where quartz.width < 120 {
            frames.append(
                CGRect(
                    x: quartz.minX,
                    y: primaryHeight - quartz.maxY,
                    width: quartz.width,
                    height: quartz.height))
        }
        return frames
    }

    static func menuBarHeight(for screen: NSScreen?) -> CGFloat {
        guard let screen else { return 24 }
        let topInset = screen.frame.maxY - screen.visibleFrame.maxY
        if topInset > 0 { return topInset }
        let notchTop = screen.safeAreaInsets.top
        return notchTop > 0 ? notchTop : 24
    }

    static func icon(for item: MenuBarItem) -> NSImage? {
        guard !MenuBarItem.isSystemHost(item.ownerName) else { return nil }
        if item.ownerPID == ProcessInfo.processInfo.processIdentifier,
            ownSymbol(for: item.itemTitle) != nil
        {
            return nil
        }
        return NSRunningApplication(processIdentifier: item.ownerPID)?.icon
    }

    static func fallbackSymbol(for item: MenuBarItem) -> String {
        if item.ownerPID == ProcessInfo.processInfo.processIdentifier,
            let symbol = ownSymbol(for: item.itemTitle)
        {
            return symbol
        }
        switch item.identifier {
        case "com.apple.menuextra.wifi": return "wifi"
        case "com.apple.menuextra.battery": return "battery.100percent"
        case "com.apple.menuextra.clock": return "clock"
        case "com.apple.menuextra.controlcenter": return "switch.2"
        case "com.apple.menuextra.audiovideo": return "video.fill"
        case "com.apple.menuextra.bluetooth": return "dot.radiowaves.left.and.right"
        case "com.apple.menuextra.sound": return "speaker.wave.2.fill"
        case "com.apple.menuextra.focus": return "moon.fill"
        case "com.apple.menuextra.airdrop": return "airplayaudio"
        default: return "menubar.rectangle"
        }
    }

    private static func ownSymbol(for title: String) -> String? {
        if title == String(localized: "Shelf") { return "tray.2.fill" }
        if title == String(localized: "Keep Awake") { return "cup.and.saucer.fill" }
        return nil
    }

    private nonisolated static func readWindows(
        options: CGWindowListOption, relativeTo windowID: CGWindowID = kCGNullWindowID
    ) -> [MenuBarRawWindow] {
        guard
            let list = CGWindowListCopyWindowInfo(options, windowID) as? [[String: Any]]
        else { return [] }
        return list.compactMap { entry in
            guard let id = entry[kCGWindowNumber as String] as? UInt32,
                let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                let layer = entry[kCGWindowLayer as String] as? Int,
                let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: boundsDict)
            else { return nil }
            return MenuBarRawWindow(
                windowID: id,
                ownerPID: pid,
                ownerName: entry[kCGWindowOwnerName as String] as? String ?? "",
                title: entry[kCGWindowName as String] as? String ?? "",
                layer: layer,
                alpha: entry[kCGWindowAlpha as String] as? Double ?? 1,
                isOnScreen: entry[kCGWindowIsOnscreen as String] as? Bool ?? false,
                frame: rect)
        }
    }

    private static func readAXExtras() -> [MenuBarAXCandidate] {
        var found: [MenuBarAXCandidate] = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier > 0 {
            let name = app.localizedName ?? ""
            found.append(contentsOf: readAXExtras(forPID: app.processIdentifier, ownerName: name))
        }
        return found
    }

    private nonisolated static func readAXExtras(
        forPID pid: pid_t, ownerName: String, timeout: Float = 0.15
    ) -> [MenuBarAXCandidate] {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, timeout)
        var extrasRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(appElement, kAXExtrasMenuBarAttribute as CFString, &extrasRef)
                == .success,
            let bar = asAXElement(extrasRef)
        else { return [] }
        var childrenRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenRef)
                == .success,
            let children = childrenRef as? [AXUIElement]
        else { return [] }

        return children.compactMap { element in
            guard let frame = axFrame(of: element) else { return nil }
            let (title, identifier) = axLabels(of: element)
            return MenuBarAXCandidate(
                ownerPID: pid,
                ownerName: ownerName,
                title: title,
                identifier: identifier,
                frame: frame)
        }
    }

    private nonisolated static func axFrame(of element: AXUIElement) -> CGRect? {
        var posRef: AnyObject?
        var sizeRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef)
                == .success,
            AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)
                == .success,
            let posValue = asAXValue(posRef),
            let sizeValue = asAXValue(sizeRef)
        else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue, .cgPoint, &point),
            AXValueGetValue(sizeValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }

    private nonisolated static func asAXElement(_ ref: AnyObject?) -> AXUIElement? {
        guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(ref, to: AXUIElement.self)
    }

    private nonisolated static func asAXValue(_ ref: AnyObject?) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(ref, to: AXValue.self)
    }

    private nonisolated static func axLabels(of element: AXUIElement) -> (title: String, identifier: String) {
        let title = nonEmptyAXString(element, kAXTitleAttribute)
        let desc = nonEmptyAXString(element, kAXDescriptionAttribute)
        let ownTitle = title ?? desc
        let ownID = axString(element, kAXIdentifierAttribute) ?? ""
        if let ownTitle {
            return (ownTitle, ownID)
        }
        // macOS 27 wraps MenuBarAgent extras in an AXHostingView whose first child holds the label.
        var childrenRef: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
            == .success,
            let first = (childrenRef as? [AXUIElement])?.first
        {
            let childTitle =
                nonEmptyAXString(first, kAXDescriptionAttribute)
                ?? nonEmptyAXString(first, kAXTitleAttribute) ?? ""
            let childID = axString(first, kAXIdentifierAttribute) ?? ownID
            return (childTitle, childID)
        }
        return ("", ownID)
    }

    private nonisolated static func nonEmptyAXString(_ element: AXUIElement, _ attribute: String) -> String? {
        guard let raw = axString(element, attribute) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private nonisolated static func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }
}
