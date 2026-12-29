@preconcurrency import ApplicationServices
import AppKit

/// Opt-in PopClip-style floating bar shown above newly selected text via Accessibility.
@MainActor
final class SelectionBarCoordinator {
    private let settings: AppSettings
    private let panel = SelectionBarPanelController()
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    private var mouseDownMonitor: Any?
    private var mouseUpMonitor: Any?
    private var dragStart: NSPoint?
    private var readTask: Task<Void, Never>?

    var isEnabled: Bool { settings.selectionBarEnabled }

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    isolated deinit {
        stopMonitors()
    }

    func start() {
        if settings.selectionBarEnabled { startMonitors() }
    }

    func toggle() {
        paletteCoordinator.hidePalette(restoreFocus: true)
        if settings.selectionBarEnabled {
            settings.selectionBarEnabled = false
            stopMonitors()
            panel.dismiss()
            core.showMessage(String(localized: "Text Selection Bar Disabled"), tone: .neutral)
            return
        }
        guard Permissions.isAccessibilityTrusted() else {
            core.showMessage(
                String(localized: "Grant Accessibility permission to enable Text Selection Bar"),
                tone: .neutral)
            Permissions.ensureAccessibility()
            return
        }
        settings.selectionBarEnabled = true
        startMonitors()
        core.showMessage(String(localized: "Text Selection Bar Enabled"))
    }

    private func startMonitors() {
        guard mouseDownMonitor == nil else { return }
        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) {
            [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let point = NSEvent.mouseLocation
                if self.panel.isVisible, !self.panel.contains(screenPoint: point) {
                    self.panel.dismiss()
                }
                self.dragStart = point
            }
        }
        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) {
            [weak self] event in
            let clicks = event.clickCount
            Task { @MainActor [weak self] in
                self?.handleMouseUp(clickCount: clicks)
            }
        }
    }

    private func stopMonitors() {
        for token in [mouseDownMonitor, mouseUpMonitor].compactMap({ $0 }) {
            NSEvent.removeMonitor(token)
        }
        mouseDownMonitor = nil
        mouseUpMonitor = nil
        readTask?.cancel()
        readTask = nil
    }

    private func handleMouseUp(clickCount: Int) {
        let endPoint = NSEvent.mouseLocation
        let dragged: Bool
        if let start = dragStart {
            dragged = hypot(endPoint.x - start.x, endPoint.y - start.y)
                >= SelectionBarPolicy.minimumDragDistance
        } else {
            dragged = false
        }
        dragStart = nil
        guard dragged || clickCount >= 2 else { return }
        guard !paletteCoordinator.isVisible else { return }

        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }
        let sourceBundleID = frontApp.bundleIdentifier
        let sourcePID = frontApp.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        guard sourceBundleID != ownBundleID else { return }
        if let sourceBundleID, settings.clipboardDisabledApps.contains(sourceBundleID) { return }

        readTask?.cancel()
        readTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, let self else { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == sourcePID else {
                return
            }
            let read = await Self.readSelectedText(pid: sourcePID)
            guard !Task.isCancelled, let read else { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == sourcePID else {
                return
            }
            guard let context = SelectionBarPolicy.evaluate(
                rawText: read.text,
                sourceBundleID: sourceBundleID,
                ownBundleID: ownBundleID,
                isSecureField: read.isSecure,
                quickActionsEnabled: self.settings.quickActionsEnabled)
            else { return }
            self.panel.show(
                context: context,
                near: endPoint,
                metrics: self.settings.interfaceSize.metrics
            ) { [weak self] action in
                self?.perform(action, context: context)
            }
        }
    }

    private func perform(_ action: SelectionBarAction, context: SelectionBarContext) {
        switch action {
        case .copy:
            Paster.copyPlainText(context.text)
            core.showMessage(String(localized: "Copied"))
        case .translate:
            core.translateCoordinator.show(initialText: context.text)
        case .openURL:
            if let url = context.detectedURL { AppLauncher.open(url) }
        case .define:
            core.dictionaryCoordinator.show(term: context.text)
        case .fixGrammar:
            core.quickActionCoordinator.run(.builtIn(.fixGrammar))
        case .summarize:
            core.quickActionCoordinator.run(.builtIn(.summarize))
        }
    }

    /// Sets the timeout on the target application's element, never the shared system-wide element.
    @concurrent private static func readSelectedText(pid: pid_t) async -> (text: String, isSecure: Bool)? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.2)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            appElement, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
            let focusedRef, CFGetTypeID(focusedRef) == AXUIElementGetTypeID()
        else { return nil }
        let element = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.2)
        var subroleRef: CFTypeRef?
        let isSecure =
            AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
                == .success
            && (subroleRef as? String) == kAXSecureTextFieldSubrole
        if isSecure { return ("", true) }
        var selectedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
            let text = selectedRef as? String, !text.isEmpty
        else { return nil }
        return (text, false)
    }
}
