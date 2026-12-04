import AppKit
@preconcurrency import ApplicationServices
import Foundation
import Synchronization

private func finderSpaceTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<FilePreviewFinderSpaceMonitor.Session>.fromOpaque(userInfo)
        .takeUnretainedValue()
        .handle(type, event)
}

/// Intercepts unmodified Space in Finder when a file is selected, routing it to Universal Preview.
@MainActor
final class FilePreviewFinderSpaceMonitor {
    private static let finderBundleID = "com.apple.finder"

    private var session: Session?
    private var activationToken: NotificationToken?
    private var terminationToken: NotificationToken?
    private var permissionRetryTask: Task<Void, Never>?

    var onFinderSpacePressed: (@MainActor @Sendable ([URL]) -> Void)?

    isolated deinit {
        stop()
    }

    var isRunning: Bool { session != nil }

    func start() {
        guard session == nil, let onFinderSpacePressed else { return }
        let initialPID = Self.frontmostFinderPID()
        guard let created = Session(initialFinderPID: initialPID, onTrigger: onFinderSpacePressed) else {
            schedulePermissionRetry()
            return
        }
        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        session = created
        installWorkspaceObservers()
    }

    func stop() {
        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        activationToken = nil
        terminationToken = nil
        session?.stop()
        session = nil
    }

    private func installWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let activate = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.session?.updateFinderPID(Self.frontmostFinderPID())
            }
        }
        activationToken = NotificationToken(activate, center: center)

        let terminate = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.session?.updateFinderPID(Self.frontmostFinderPID())
            }
        }
        terminationToken = NotificationToken(terminate, center: center)
    }

    private func schedulePermissionRetry() {
        guard permissionRetryTask == nil else { return }
        permissionRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, self.session == nil else { break }
                guard Permissions.isAccessibilityTrusted() else { continue }
                self.permissionRetryTask = nil
                self.start()
                return
            }
            self?.permissionRetryTask = nil
        }
    }

    private static func frontmostFinderPID() -> pid_t? {
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.bundleIdentifier == finderBundleID
        else { return nil }
        return app.processIdentifier
    }

    // MARK: - Dedicated Tap Thread

    /// Dedicated tap thread so main-actor UI work never stalls global keyboard event delivery.
    fileprivate final class Session: Sendable {
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            var source: CFRunLoopSource?
            var runLoop: CFRunLoop?
        }

        private struct State {
            var finderPID: pid_t?
            var installation: Installation?
            var isRunning = true
        }

        private let state: Mutex<State>
        private let onTrigger: @MainActor @Sendable ([URL]) -> Void

        init?(
            initialFinderPID: pid_t?,
            onTrigger: @escaping @MainActor @Sendable ([URL]) -> Void
        ) {
            self.state = Mutex(State(finderPID: initialFinderPID))
            self.onTrigger = onTrigger

            let mask: CGEventMask = 1 << CGEventType.keyDown.rawValue
            guard
                let port = CGEvent.tapCreate(
                    tap: .cgSessionEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: finderSpaceTapCallback,
                    userInfo: Unmanaged.passUnretained(self).toOpaque()
                )
            else { return nil }

            state.withLock { $0.installation = Installation(port: port) }
            let thread = Thread { [self] in run() }
            thread.name = "com.rovapin.valcast.finder-space-preview"
            thread.qualityOfService = .userInteractive
            thread.start()
        }

        func updateFinderPID(_ pid: pid_t?) {
            state.withLock { $0.finderPID = pid }
        }

        func stop() {
            state.withLock { state in
                state.isRunning = false
                if let port = state.installation?.port {
                    CGEvent.tapEnable(tap: port, enable: false)
                }
                guard let runLoop = state.installation?.runLoop else { return }
                CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) {
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
                CFRunLoopWakeUp(runLoop)
            }
        }

        private func run() {
            autoreleasepool {
                guard let port = state.withLock({ $0.installation })?.port else { return }
                defer {
                    CGEvent.tapEnable(tap: port, enable: false)
                    CFMachPortInvalidate(port)
                }
                guard
                    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
                    let runLoop = CFRunLoopGetCurrent()
                else { return }
                CFRunLoopAddSource(runLoop, source, .defaultMode)
                defer { CFRunLoopRemoveSource(runLoop, source, .defaultMode) }
                let shouldRun = state.withLock { state in
                    guard state.isRunning else { return false }
                    state.installation = Installation(port: port, source: source, runLoop: runLoop)
                    return true
                }
                guard shouldRun else { return }
                CFRunLoopRun()
            }
        }

        func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
            let unchanged = Unmanaged.passUnretained(event)

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                state.withLock { state in
                    if state.isRunning, let port = state.installation?.port {
                        CGEvent.tapEnable(tap: port, enable: true)
                    }
                }
                return unchanged
            }

            guard type == .keyDown else { return unchanged }

            let finderPID = state.withLock { $0.isRunning ? $0.finderPID : nil }
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

            guard
                FinderSpacePolicy.shouldInterceptKeyDown(
                    keyCode: keyCode,
                    modifierFlags: event.flags.rawValue,
                    isAutoRepeat: isRepeat,
                    isFinderFrontmost: finderPID != nil
                ),
                let finderPID
            else { return unchanged }

            guard let selection = Self.inspectFinderSelection(pid: finderPID),
                selection.hasSelection
            else { return unchanged }

            let urls = selection.urls
            Task { @MainActor [onTrigger] in
                onTrigger(urls)
            }
            return nil
        }

        private struct AXSelectionResult {
            let hasSelection: Bool
            let urls: [URL]
        }

        /// Bounded AX check (< 50 ms) that rejects text editing, dialogs, and empty selections.
        private static func inspectFinderSelection(pid: pid_t) -> AXSelectionResult? {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.05)

            var focusedWindowRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focusedWindowRef)
                == .success,
                let windowEl = axElement(from: focusedWindowRef)
            {
                let windowSubrole = stringAttribute(kAXSubroleAttribute, on: windowEl)
                if FinderSpacePolicy.isModalWindowSubrole(windowSubrole) {
                    return nil
                }
            }

            var focusedRef: CFTypeRef?
            guard
                AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedRef)
                    == .success,
                let focused = axElement(from: focusedRef)
            else { return nil }

            let role = stringAttribute(kAXRoleAttribute, on: focused)
            let subrole = stringAttribute(kAXSubroleAttribute, on: focused)
            if FinderSpacePolicy.isEditableOrControlRole(role, subrole: subrole) {
                return nil
            }

            let selectedElements = selectedItems(from: focused)
            guard !selectedElements.isEmpty else {
                return AXSelectionResult(hasSelection: false, urls: [])
            }

            var urls: [URL] = []
            urls.reserveCapacity(selectedElements.count)
            for item in selectedElements.prefix(32) {
                if let url = extractURL(from: item, depth: 0) {
                    urls.append(url)
                }
            }
            return AXSelectionResult(hasSelection: true, urls: urls)
        }

        private static func selectedItems(from element: AXUIElement) -> [AXUIElement] {
            for attr in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute] {
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success,
                    let array = value as? [AXUIElement],
                    !array.isEmpty
                {
                    return array
                }
            }
            return []
        }

        private static func extractURL(from element: AXUIElement, depth: Int) -> URL? {
            var urlRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &urlRef) == .success {
                if let url = urlRef as? URL, url.isFileURL {
                    return url
                }
                if let str = urlRef as? String, let url = URL(string: str), url.isFileURL {
                    return url
                }
            }
            guard depth < 2 else { return nil }
            var childrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
                == .success,
                let children = childrenRef as? [AXUIElement]
            {
                for child in children.prefix(6) {
                    if let found = extractURL(from: child, depth: depth + 1) {
                        return found
                    }
                }
            }
            return nil
        }

        private static func axElement(from ref: CFTypeRef?) -> AXUIElement? {
            guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
            return unsafeDowncast(ref, to: AXUIElement.self)
        }

        private static func stringAttribute(_ attribute: String, on element: AXUIElement) -> String? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
            else { return nil }
            return value as? String
        }
    }
}
