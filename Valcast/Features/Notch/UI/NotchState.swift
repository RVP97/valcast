import CoreGraphics
import Foundation

/// Shared observable presentation state rendered by every NotchPanel.
@MainActor
@Observable
final class NotchState {
    var expandedDisplayID: CGDirectDisplayID?
    var hoveredDisplayID: CGDirectDisplayID?
    var selectedModuleID: String = NotchModuleID.home.rawValue
    var isDraggingFiles = false
    var isDropTargeted = false
    var closedPresentation: NotchClosedPresentation = .idle
    var batteryStatus: NotchBatteryStatus = .desktopAC
    var showsLyrics = false

    func isExpanded(on displayID: CGDirectDisplayID) -> Bool {
        expandedDisplayID == displayID
    }

    func isHovered(on displayID: CGDirectDisplayID) -> Bool {
        hoveredDisplayID == displayID && expandedDisplayID != displayID
    }
}
