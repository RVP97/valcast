import CoreGraphics
import Foundation

struct MenuBarRawWindow: Equatable, Sendable {
    let windowID: CGWindowID
    let ownerPID: pid_t
    let ownerName: String
    let title: String
    let layer: Int
    let alpha: Double
    let isOnScreen: Bool
    let frame: CGRect
}

struct MenuBarAXCandidate: Equatable, Sendable {
    let ownerPID: pid_t
    let ownerName: String
    let title: String
    let identifier: String
    let frame: CGRect
}

struct MenuBarItem: Identifiable, Hashable, Sendable {
    let id: String
    let windowID: CGWindowID?
    let ownerPID: pid_t
    let ownerName: String
    let itemTitle: String
    let identifier: String
    let displayName: String
    let frame: CGRect
    let section: MenuBarSection
    let isOffScreen: Bool

    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    var detail: String {
        if !ownerName.isEmpty, ownerName != displayName, !Self.isSystemHost(ownerName) {
            return "\(ownerName) · \(section.title)"
        }
        return section.title
    }

    var isPinnedSystemItem: Bool {
        Self.pinnedSystemIdentifiers.contains(identifier)
    }

    static let pinnedSystemIdentifiers: Set<String> = [
        "com.apple.menuextra.clock",
        "com.apple.menuextra.controlcenter",
        "com.apple.menuextra.siri"
    ]

    static func isSystemHost(_ ownerName: String) -> Bool {
        ownerName == "Control Center" || ownerName == "MenuBarAgent" || ownerName == "SystemUIServer"
    }
}

/// Lightweight layout snapshot mirrored to Settings for the visual drag-and-drop Menu Bar board.
struct MenuBarLayoutItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String
    let ownerPID: pid_t
    let ownerName: String
    let displayName: String
    let identifier: String
    let bundleID: String?
    let section: MenuBarSection
    let isPinned: Bool
}

enum MenuBarItemParser {
    static let maxStatusItemWidth: CGFloat = 600
    static let menuBarHeightSlack: CGFloat = 14
    private static let matchTolerance: CGFloat = 6

    /// Merges status-layer windows and AX extras so discovery works across macOS 26 and 27.
    static func parse(
        windows: [MenuBarRawWindow],
        axCandidates: [MenuBarAXCandidate],
        ownPID: pid_t,
        dividerWindowIDs: Set<CGWindowID>,
        dividerFrames: MenuBarDividerFrames,
        menuBarHeight: CGFloat,
        screenWidth: CGFloat,
        statusWindowLayer: Int
    ) -> [MenuBarItem] {
        let maxHeight = max(menuBarHeight, 24) + menuBarHeightSlack
        var items: [MenuBarItem] = []

        for window in windows {
            guard window.layer == statusWindowLayer else { continue }
            guard !dividerWindowIDs.contains(window.windowID) else { continue }
            guard isStatusItemFrame(window.frame, maxHeight: maxHeight) else { continue }
            guard window.alpha > 0 else { continue }
            let cleanTitle = cleanedTitle(window.title, ownerName: window.ownerName, identifier: "")
            let display = makeDisplayName(ownerName: window.ownerName, itemTitle: cleanTitle)
            let offScreen = !window.isOnScreen || isOffScreenFrame(
                window.frame, menuBarHeight: maxHeight, screenWidth: screenWidth)
            let section = classifySection(
                frame: window.frame, isOffScreen: offScreen, dividerFrames: dividerFrames)
            items.append(
                MenuBarItem(
                    id: "win:\(window.windowID)",
                    windowID: window.windowID,
                    ownerPID: window.ownerPID,
                    ownerName: window.ownerName,
                    itemTitle: cleanTitle,
                    identifier: "",
                    displayName: display,
                    frame: window.frame,
                    section: section,
                    isOffScreen: offScreen))
        }

        let ownDividerRects = [
            dividerFrames.toggle, dividerFrames.hiddenDivider, dividerFrames.alwaysHiddenDivider
        ].compactMap { $0 }

        let ownDividerLabels: Set<String> = [
            "Toggle Hidden Menu Bar Items",
            "Hidden Items Divider",
            "Always-Hidden Items Divider"
        ]

        for (index, candidate) in axCandidates.enumerated() {
            guard isStatusItemFrame(candidate.frame, maxHeight: maxHeight) else { continue }
            if candidate.ownerPID == ownPID,
                ownDividerRects.contains(where: { framesOverlap($0, candidate.frame) })
                    || ownDividerLabels.contains(candidate.title)
            {
                continue
            }
            if items.contains(where: {
                $0.ownerPID == candidate.ownerPID && framesOverlap($0.frame, candidate.frame)
            }) {
                continue
            }
            let cleanTitle = cleanedTitle(
                candidate.title, ownerName: candidate.ownerName, identifier: candidate.identifier)
            let display = makeDisplayName(ownerName: candidate.ownerName, itemTitle: cleanTitle)
            let offScreen = isOffScreenFrame(
                candidate.frame, menuBarHeight: maxHeight, screenWidth: screenWidth)
            let section = classifySection(
                frame: candidate.frame, isOffScreen: offScreen, dividerFrames: dividerFrames)
            let stableKey =
                candidate.identifier.isEmpty ? "\(index)" : candidate.identifier
            items.append(
                MenuBarItem(
                    id: "ax:\(candidate.ownerPID):\(stableKey)",
                    windowID: nil,
                    ownerPID: candidate.ownerPID,
                    ownerName: candidate.ownerName,
                    itemTitle: cleanTitle,
                    identifier: candidate.identifier,
                    displayName: display,
                    frame: candidate.frame,
                    section: section,
                    isOffScreen: offScreen))
        }

        return sortedLeftToRight(items)
    }

    static func classifySection(
        frame: CGRect, isOffScreen: Bool, dividerFrames: MenuBarDividerFrames
    ) -> MenuBarSection {
        let hiddenBoundary: CGFloat? = dividerFrames.hiddenDivider.map { hidden in
            guard hidden.width >= MenuBarDividerLengths.collapsedThreshold else { return hidden.minX }
            if let toggle = dividerFrames.toggle {
                return min(hidden.maxX, toggle.minX)
            }
            return hidden.minX > 0 ? hidden.minX : hidden.maxX
        }
        let alwaysBoundary: CGFloat? = dividerFrames.alwaysHiddenDivider.map { always in
            guard always.width >= MenuBarDividerLengths.collapsedThreshold else { return always.minX }
            if let hiddenBoundary {
                return min(always.maxX, hiddenBoundary)
            }
            if let toggle = dividerFrames.toggle {
                return min(always.maxX, toggle.minX)
            }
            return always.minX > 0 ? always.minX : always.maxX
        }
        if isOffScreen {
            if let alwaysBoundary, frame.midX < alwaysBoundary {
                return .alwaysHidden
            }
            return .hidden
        }
        if let alwaysBoundary, frame.midX < alwaysBoundary {
            return .alwaysHidden
        }
        if let hiddenBoundary, frame.midX < hiddenBoundary {
            return .hidden
        }
        return .visible
    }

    static func sortedLeftToRight(_ items: [MenuBarItem]) -> [MenuBarItem] {
        items.sorted { left, right in
            if left.frame.minX != right.frame.minX { return left.frame.minX < right.frame.minX }
            return left.displayName.localizedCaseInsensitiveCompare(right.displayName)
                == .orderedAscending
        }
    }

    static func rank(_ items: [MenuBarItem], query: String) -> [MenuBarItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return items.sorted { left, right in
                if left.section.sortRank != right.section.sortRank {
                    return left.section.sortRank < right.section.sortRank
                }
                return left.displayName.localizedCaseInsensitiveCompare(right.displayName)
                    == .orderedAscending
            }
        }
        let parsed = FuzzyMatch.Query(trimmed)
        return items.compactMap { item -> (MenuBarItem, Int)? in
            let primary = FuzzyMatch.score(parsed, candidate: item.displayName)
            let owner = FuzzyMatch.score(parsed, candidate: item.ownerName)
            let secondary = FuzzyMatch.score(parsed, candidate: item.itemTitle)
            let sectionScore = FuzzyMatch.score(parsed, candidate: item.section.title)
            let best = [primary.map { $0 + 100 }, owner, secondary, sectionScore].compactMap { $0 }
                .max()
            guard let best else { return nil }
            return (item, best)
        }
        .sorted { left, right in
            if left.1 != right.1 { return left.1 > right.1 }
            return left.0.displayName.localizedCaseInsensitiveCompare(right.0.displayName)
                == .orderedAscending
        }
        .map(\.0)
    }

    /// Detects open menus or status popovers so auto-rehide waits until the user finishes.
    static func isAnyMenuOpen(
        onScreenWindows: [MenuBarRawWindow],
        menuBarHeight: CGFloat,
        statusWindowLayer: Int,
        popUpMenuLayer: Int,
        ignoredWindowIDs: Set<CGWindowID>
    ) -> Bool {
        let tallPopoverFloor = max(menuBarHeight, 24) + 16
        return onScreenWindows.contains { window in
            guard window.isOnScreen, window.alpha > 0, !ignoredWindowIDs.contains(window.windowID)
            else { return false }
            if window.layer >= popUpMenuLayer && window.layer <= popUpMenuLayer + 4 {
                return window.frame.width > 10 && window.frame.height > 10
            }
            if window.layer == statusWindowLayer && window.frame.height > tallPopoverFloor {
                return true
            }
            return false
        }
    }

    private static func isStatusItemFrame(_ frame: CGRect, maxHeight: CGFloat) -> Bool {
        frame.width >= 4 && frame.width <= maxStatusItemWidth
            && frame.height >= 4 && frame.height <= maxHeight
    }

    private static func isOffScreenFrame(
        _ frame: CGRect, menuBarHeight: CGFloat, screenWidth: CGFloat
    ) -> Bool {
        frame.maxX <= 0 || frame.minX >= screenWidth || frame.minY > menuBarHeight
    }

    private static func framesOverlap(_ left: CGRect, _ right: CGRect) -> Bool {
        abs(left.midX - right.midX) <= matchTolerance
            && abs(left.midY - right.midY) <= matchTolerance
    }

    private static func cleanedTitle(
        _ rawTitle: String, ownerName: String, identifier: String
    ) -> String {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if let comma = trimmed.firstIndex(of: ",") {
                return String(trimmed[..<comma]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return trimmed
        }
        guard !identifier.isEmpty else { return "" }
        switch identifier {
        case "com.apple.menuextra.wifi": return String(localized: "Wi-Fi")
        case "com.apple.menuextra.battery": return String(localized: "Battery")
        case "com.apple.menuextra.clock": return String(localized: "Clock")
        case "com.apple.menuextra.controlcenter": return String(localized: "Control Center")
        case "com.apple.menuextra.audiovideo": return String(localized: "Audio & Video")
        case "com.apple.menuextra.bluetooth": return String(localized: "Bluetooth")
        case "com.apple.menuextra.sound": return String(localized: "Sound")
        case "com.apple.menuextra.focus": return String(localized: "Focus")
        case "com.apple.menuextra.airdrop": return String(localized: "AirDrop")
        default:
            if let last = identifier.split(separator: ".").last {
                return String(last).capitalized
            }
            return ownerName
        }
    }

    private static func makeDisplayName(ownerName: String, itemTitle: String) -> String {
        if MenuBarItem.isSystemHost(ownerName), !itemTitle.isEmpty {
            return itemTitle
        }
        if itemTitle.isEmpty || itemTitle.caseInsensitiveCompare(ownerName) == .orderedSame {
            return ownerName.isEmpty ? String(localized: "Menu Bar Item") : ownerName
        }
        if ownerName.isEmpty { return itemTitle }
        return "\(ownerName) — \(itemTitle)"
    }
}
