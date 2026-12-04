import AppKit
import SwiftUI

/// Fullscreen solid-color display cycle (Red, Green, Blue, White, Black, Gray) to spot dead pixels.
@MainActor
final class DeadPixelTestController {
    private static let colors: [(name: String, color: NSColor)] = [
        ("Red", .systemRed),
        ("Green", .systemGreen),
        ("Blue", .systemBlue),
        ("White", .white),
        ("Black", .black),
        ("50% Gray", NSColor(white: 0.5, alpha: 1))
    ]

    private var windows: [NSWindow] = []
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var colorIndex = 0

    var isActive: Bool { !windows.isEmpty }

    func start() {
        stop()
        colorIndex = 0
        for screen in NSScreen.screens {
            let win = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false)
            win.backgroundColor = Self.colors[0].color
            win.isOpaque = true
            win.hasShadow = false
            win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.isReleasedWhenClosed = false
            win.makeKeyAndOrderFront(nil)
            windows.append(win)
        }
        NSApp.activate(ignoringOtherApps: true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                self.stop()
                return nil
            }
            if event.keyCode == 123 {
                self.step(-1)
                return nil
            }
            self.step(1)
            return nil
        }

        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.step(1)
            return nil
        }
    }

    func stop() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
        for win in windows {
            win.orderOut(nil)
            win.close()
        }
        windows.removeAll()
    }

    private func step(_ delta: Int) {
        let count = Self.colors.count
        colorIndex = (colorIndex + delta + count) % count
        let next = Self.colors[colorIndex].color
        for win in windows {
            win.backgroundColor = next
        }
    }
}
