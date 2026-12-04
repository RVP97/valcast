import AppKit
import CoreGraphics

/// Watches display topology changes on demand; detaches completely when no display trigger needs it.
@MainActor
final class KeepAwakeDisplayMonitor {
    private var token: NotificationToken?
    private var onChange: (() -> Void)?

    var isRunning: Bool { token != nil }

    func start(onChange: @escaping () -> Void) {
        self.onChange = onChange
        guard token == nil else { return }
        let center = NotificationCenter.default
        let observer = center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onChange?() }
        }
        token = NotificationToken(observer, center: center)
    }

    func stop() {
        token = nil
        onChange = nil
    }

    static func hasExternalDisplay() -> Bool {
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber
            else { continue }
            if CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) == 0 {
                return true
            }
        }
        return false
    }
}
