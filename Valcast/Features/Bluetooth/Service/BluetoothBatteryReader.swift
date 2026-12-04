import Foundation
import IOKit
import IOKit.ps

enum BluetoothBatteryReader {
    struct RegistrySnapshot: Sendable {
        var batteryByAddress: [String: BluetoothBattery] = [:]
        var batteryByName: [String: BluetoothBattery] = [:]
        var hardwareByAddress: [String: HardwareID] = [:]
    }

    struct HardwareID: Sendable {
        let vendorID: Int
        let productID: Int
    }

    private static let serviceClasses = [
        "AppleDeviceManagementHIDEventService",
        "IOBluetoothDevice",
        "AppleHSBluetoothDevice",
        "IOBluetoothHIDDriver",
        "BNBMouseDevice",
        "BNBTrackpadDevice",
        "AppleBluetoothHIDKeyboard"
    ]

    private static let batteryKeys = [
        "BatteryPercent",
        "BatteryPercentSingle",
        "BatteryPercentMain",
        "BatteryPercentCombined",
        "BatteryPercentLeft",
        "BatteryPercentRight",
        "BatteryPercentCase"
    ]

    nonisolated static func readRegistry() -> RegistrySnapshot {
        var snapshot = RegistrySnapshot()
        for className in serviceClasses {
            scanServiceClass(className, into: &snapshot)
        }
        return snapshot
    }

    nonisolated static func readMacBattery() -> MacBatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                let type = desc[kIOPSTypeKey as String] as? String,
                type == kIOPSInternalBatteryType as String,
                let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                let maxCapacity = desc[kIOPSMaxCapacityKey as String] as? Int,
                maxCapacity > 0
            else { continue }

            let percentage = Int((Double(current) / Double(maxCapacity) * 100.0).rounded())
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let powerState = desc[kIOPSPowerSourceStateKey as String] as? String
            let isPluggedIn = powerState == (kIOPSACPowerValue as String)
            let timeKey = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let timeRemaining = desc[timeKey as String] as? Int
            let name = Host.current().localizedName ?? String(localized: "This Mac")
            return MacBatteryStatus(
                percentage: percentage,
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                timeRemainingMinutes: timeRemaining,
                deviceName: name
            )
        }
        return nil
    }

    nonisolated private static func scanServiceClass(_ className: String, into snapshot: inout RegistrySnapshot) {
        guard let matching = IOServiceMatching(className) else { return }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }

        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
            guard let props = properties(of: entry) else { continue }
            let address = extractAddress(from: props, entry: entry)
            let productName = extractProductName(from: props, entry: entry)

            if let address, let vendor = intValue(props["VendorID"]), let product = intValue(props["ProductID"]) {
                snapshot.hardwareByAddress[address] = HardwareID(vendorID: vendor, productID: product)
            }

            var rawBattery: [String: Int] = [:]
            for key in batteryKeys {
                if let value = intValue(props[key]) {
                    rawBattery[key] = value
                }
            }
            let charging = (props["BatteryCharging"] as? Bool) ?? (intValue(props["BatteryCharging"]) == 1)
            guard let battery = BluetoothBattery.parse(properties: rawBattery, isCharging: charging) else {
                continue
            }

            if let address {
                snapshot.batteryByAddress[address] =
                    snapshot.batteryByAddress[address]?.merged(with: battery) ?? battery
            }
            if let productName {
                let key = productName.lowercased()
                snapshot.batteryByName[key] = snapshot.batteryByName[key]?.merged(with: battery) ?? battery
            }
        }
    }

    nonisolated private static func properties(of entry: io_registry_entry_t) -> [String: Any]? {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
            let dict = unmanaged?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return dict
    }

    nonisolated private static func extractAddress(
        from props: [String: Any], entry: io_registry_entry_t
    ) -> String? {
        if let direct = addressString(in: props) { return direct }
        var current = entry
        var shouldReleaseCurrent = false
        for _ in 0..<3 {
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            if shouldReleaseCurrent { IOObjectRelease(current) }
            guard status == KERN_SUCCESS, parent != 0 else { return nil }
            current = parent
            shouldReleaseCurrent = true
            if let parentProps = properties(of: current), let found = addressString(in: parentProps) {
                IOObjectRelease(current)
                return found
            }
        }
        if shouldReleaseCurrent { IOObjectRelease(current) }
        return nil
    }

    nonisolated private static func addressString(in props: [String: Any]) -> String? {
        let keys = ["DeviceAddress", "BD_ADDR", "BluetoothAddress", "SerialNumber"]
        for key in keys {
            if let string = props[key] as? String, looksLikeAddress(string) {
                return BluetoothBattery.normalizeAddress(string)
            }
            if let data = props[key] as? Data, data.count == 6 {
                let formatted = data.map { String(format: "%02X", $0) }.joined(separator: "-")
                return BluetoothBattery.normalizeAddress(formatted)
            }
        }
        return nil
    }

    nonisolated private static func looksLikeAddress(_ raw: String) -> Bool {
        let hex = raw.filter(\.isHexDigit)
        return hex.count == 12 && (raw.contains("-") || raw.contains(":") || raw.count == 12)
    }

    nonisolated private static func extractProductName(
        from props: [String: Any], entry: io_registry_entry_t
    ) -> String? {
        for key in ["Product", "DeviceName", "Name"] {
            if let value = props[key] as? String, !value.isEmpty { return value }
        }
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS, parent != 0
        else { return nil }
        defer { IOObjectRelease(parent) }
        if let parentProps = properties(of: parent), let product = parentProps["Product"] as? String,
            !product.isEmpty
        {
            return product
        }
        return nil
    }

    nonisolated private static func intValue(_ raw: Any?) -> Int? {
        if let int = raw as? Int { return int }
        if let number = raw as? NSNumber { return number.intValue }
        return nil
    }
}
