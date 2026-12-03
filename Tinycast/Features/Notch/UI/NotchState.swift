import CoreGraphics
import Foundation

/// Shared observable presentation state rendered by every NotchPanel.
@MainActor
@Observable
final class NotchState {
    var expandedDisplayID: CGDirectDisplayID?
    var selectedModuleID: String = NotchModuleID.nowPlaying.rawValue
    var isDraggingFiles = false
    var isDropTargeted = false
    var closedPresentation: NotchClosedPresentation = .idle
    var batteryStatus: NotchBatteryStatus = .desktopAC

    func isExpanded(on displayID: CGDirectDisplayID) -> Bool {
        expandedDisplayID == displayID
    }
}
