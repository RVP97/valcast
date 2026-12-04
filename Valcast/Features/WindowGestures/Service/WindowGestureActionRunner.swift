import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox

@MainActor
final class WindowGestureActionRunner {
    private let windowMover: WindowMover
    private let spaceSwitcher: SpaceSwitcher
    private let settings: AppSettings

    init(windowMover: WindowMover, spaceSwitcher: SpaceSwitcher, settings: AppSettings) {
        self.windowMover = windowMover
        self.spaceSwitcher = spaceSwitcher
        self.settings = settings
    }

    @discardableResult
    func perform(
        _ action: WindowGestureAction,
        on target: WindowGestureLiveTarget
    ) -> Bool {
        switch action {
        case .none:
            return false
        case .previousSpace:
            spaceSwitcher.perform(.previous)
            return true
        case .nextSpace:
            spaceSwitcher.perform(.next)
            return true
        default:
            break
        }

        guard case .externalWindow(let pid, _, _, let application, let window, _, _) = target else {
            return false
        }

        switch action {
        case .minimize, .minimizeOrHide:
            return AXWindowAccess.minimize(window)
        case .hideApp:
            return hideApplication(pid: pid, application: application)
        case .closeWindow:
            return closeWindow(window, pid: pid, application: application)
        case .quitApp:
            return NSRunningApplication(processIdentifier: pid)?.terminate() ?? false
        default:
            guard let command = action.windowCommand else { return false }
            return windowMover.perform(
                command,
                onExternalWindow: window,
                inApplication: application,
                pid: pid,
                gap: CGFloat(settings.windowGap),
                cycle: settings.windowCycle,
                wrapsDisplays: settings.windowWrapsDisplays,
                keepsProportions: settings.windowKeepsProportions
            )
        }
    }

    @discardableResult
    func performDockAction(_ action: WindowGestureDockAction, on app: NSRunningApplication) -> Bool {
        guard !app.isTerminated else { return false }
        let application = AXWindowAccess.application(for: app.processIdentifier)

        switch action {
        case .none:
            return false
        case .unhideOrActivate:
            if app.isHidden {
                app.unhide()
                AXWindowAccess.setHidden(false, application: application)
            }
            for window in AXWindowAccess.windows(in: application)
            where AXWindowAccess.bool(window, kAXMinimizedAttribute) == true {
                _ = AXWindowAccess.unminimize(window)
            }
            app.activate()
            return true
        case .minimizeAll:
            let windows = AXWindowAccess.windows(in: application).filter {
                AXWindowAccess.isEligible($0)
            }
            var changed = false
            for window in windows where AXWindowAccess.minimize(window) {
                changed = true
            }
            return changed
        case .hideApp:
            return hideApplication(pid: app.processIdentifier, application: application)
        case .quitApp:
            return app.terminate()
        }
    }

    private func hideApplication(pid: pid_t, application: AXUIElement) -> Bool {
        if let app = NSRunningApplication(processIdentifier: pid), app.hide() {
            return true
        }
        AXWindowAccess.setHidden(true, application: application)
        return true
    }

    private func closeWindow(_ window: AXUIElement, pid: pid_t, application: AXUIElement) -> Bool {
        if let closeButton = AXWindowAccess.element(window, kAXCloseButtonAttribute),
            AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success
        {
            return true
        }
        // Fallback for apps without an AXCloseButton: raise that window and post ⌘W.
        if let app = NSRunningApplication(processIdentifier: pid) {
            AXWindowAccess.focus(window, in: application, of: app)
        } else {
            AXWindowAccess.raise(window, in: application)
        }
        return postCommandW()
    }

    private func postCommandW() -> Bool {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard
            let down = CGEvent(
                keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_W), keyDown: true),
            let up = CGEvent(
                keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_W), keyDown: false)
        else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        return true
    }
}
