import AppKit

extension NSWindow.Level {
    /// Above `.modalPanel`, where other apps' open panels and sheets-as-windows sit.
    static let palette = NSWindow.Level(rawValue: NSWindow.Level.modalPanel.rawValue + 1)
    /// One step under the palette, so guides clear other apps but not the dragged panel.
    static let paletteDropGuide = NSWindow.Level(rawValue: palette.rawValue - 1)
    /// Above the palette, so a confirmation is never buried under its trigger.
    static let dialog = NSWindow.Level(rawValue: palette.rawValue + 1)
    /// Over the menu bar and the Dock, so a selection can reach every point of every display.
    static let screenCaptureOverlay = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue)
    /// Over ordinary windows like any floating palette, but under the palette and its dialogs.
    static let screenCaptureQuickAccess = NSWindow.Level.floating
    /// Above the menu bar so the Dynamic Island sits flush over the physical notch.
    static let notch = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
}
