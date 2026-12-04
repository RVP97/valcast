import Foundation
import IOKit.ps

/// Event-driven IOKit power-source monitor with zero polling timers.
@MainActor
final class NotchBatteryMonitor {
    private final class SignalBox {
        var onSignal: (@MainActor () -> Void)?
    }

    private(set) var status: NotchBatteryStatus = .desktopAC
    var onChange: ((NotchBatteryStatus, Bool) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var signalBox: Unmanaged<SignalBox>?
    private var hasSeeded = false

    isolated deinit {
        stop()
    }

    func start() {
        guard runLoopSource == nil else { return }
        hasSeeded = false
        refresh()

        let box = SignalBox()
        box.onSignal = { [weak self] in self?.refresh() }
        let unmanaged = Unmanaged.passRetained(box)
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let box = Unmanaged<SignalBox>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in box.onSignal?() }
        }
        guard
            let source = IOPSNotificationCreateRunLoopSource(callback, unmanaged.toOpaque())?
                .takeRetainedValue()
        else {
            unmanaged.release()
            return
        }
        signalBox = unmanaged
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            runLoopSource = nil
        }
        if let box = signalBox {
            box.takeUnretainedValue().onSignal = nil
            box.release()
            signalBox = nil
        }
        hasSeeded = false
    }

    func readNow() -> NotchBatteryStatus {
        let next = Self.readHardwareStatus()
        status = next
        return next
    }

    private func refresh() {
        let previous = hasSeeded ? status : nil
        let next = Self.readHardwareStatus()
        hasSeeded = true
        let connectionChanged = NotchBatteryParser.didPowerConnectionChange(from: previous, to: next)
        guard next != status || connectionChanged else { return }
        status = next
        onChange?(next, connectionChanged)
    }

    private static func readHardwareStatus() -> NotchBatteryStatus {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return .desktopAC
        }
        for item in list {
            guard
                let desc = IOPSGetPowerSourceDescription(snapshot, item)?.takeUnretainedValue()
                    as? [String: Any],
                (desc[kIOPSTypeKey as String] as? String) == (kIOPSInternalBatteryType as String)
            else { continue }
            let raw = NotchBatteryParser.RawSource(
                currentCapacity: desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0,
                maxCapacity: desc[kIOPSMaxCapacityKey as String] as? Int ?? 100,
                isCharging: desc[kIOPSIsChargingKey as String] as? Bool ?? false,
                isCharged: desc[kIOPSIsChargedKey as String] as? Bool ?? false,
                powerSourceState: desc[kIOPSPowerSourceStateKey as String] as? String ?? "",
                timeToEmpty: desc[kIOPSTimeToEmptyKey as String] as? Int,
                timeToFullCharge: desc[kIOPSTimeToFullChargeKey as String] as? Int)
            return NotchBatteryParser.parse(raw)
        }
        return .desktopAC
    }
}
