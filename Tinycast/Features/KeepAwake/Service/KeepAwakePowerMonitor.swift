import Foundation
import IOKit.ps

/// Watches IOKit power-source changes on demand; attaches zero run-loop sources while stopped.
@MainActor
final class KeepAwakePowerMonitor {
    private final class CallbackBox: @unchecked Sendable {
        weak var monitor: KeepAwakePowerMonitor?
    }

    private var runLoopSource: CFRunLoopSource?
    private var callbackBox: CallbackBox?
    private var onChange: ((KeepAwakePowerSource) -> Void)?

    var isRunning: Bool { runLoopSource != nil }

    isolated deinit {
        stop()
    }

    func start(onChange: @escaping (KeepAwakePowerSource) -> Void) {
        self.onChange = onChange
        guard runLoopSource == nil else { return }
        let box = CallbackBox()
        box.monitor = self
        callbackBox = box
        let context = Unmanaged.passUnretained(box).toOpaque()
        let callback: IOPowerSourceCallbackType = { raw in
            guard let raw else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(raw).takeUnretainedValue()
            Task { @MainActor in box.monitor?.notifyChange() }
        }
        guard let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue()
        else {
            callbackBox = nil
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        runLoopSource = source
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            CFRunLoopSourceInvalidate(source)
            runLoopSource = nil
        }
        callbackBox?.monitor = nil
        callbackBox = nil
        onChange = nil
    }

    private func notifyChange() {
        onChange?(Self.currentPowerSource())
    }

    static func currentPowerSource() -> KeepAwakePowerSource {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return .unknown }

        if list.isEmpty {
            // Desktop Macs have no battery power sources and are always on AC power.
            return .ac
        }

        var batteryPercent: Int?
        for item in list {
            guard
                let description = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue()
                    as? [String: Any]
            else { continue }
            let state = description[kIOPSPowerSourceStateKey as String] as? String
            if state == kIOPSACPowerValue as String {
                return .ac
            }
            if let current = description[kIOPSCurrentCapacityKey as String] as? Int,
                let maxCapacity = description[kIOPSMaxCapacityKey as String] as? Int,
                maxCapacity > 0
            {
                batteryPercent = min(max((current * 100) / maxCapacity, 0), 100)
            }
        }
        if let batteryPercent { return .battery(percent: batteryPercent) }
        return .unknown
    }
}
