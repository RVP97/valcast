import AppKit
import CoreGraphics

/// The on-screen windows the picker can choose, front to back, read once per selection.
@MainActor
enum ScreenCaptureWindowScanner {
    /// Layer 0 is the normal window band; menus, the Dock and overlays sit above it.
    private static let normalLayer = 0

    static func windows(primaryHeight: CGFloat) -> [ScreenCaptureWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let listing = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return listing.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == normalLayer,
                window[kCGWindowOwnerPID as String] as? pid_t != ownPID,
                window[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                let number = window[kCGWindowNumber as String] as? UInt32,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let display = CGRect(dictionaryRepresentation: bounds),
                ScreenCaptureGeometry.isCapturable(display)
            else { return nil }
            let frame = ScreenCaptureGeometry.flipped(display, primaryHeight: primaryHeight)
            return ScreenCaptureWindow(id: number, frame: frame)
        }
    }
}
