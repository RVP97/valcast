import Foundation
import IOKit

enum SystemStatsBatteryReader {
    nonisolated static func read() -> SystemStatsRawBattery {
        let thermalState = SystemStatsThermalState(processInfoState: ProcessInfo.processInfo.thermalState)
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return desktopFallback(thermalState: thermalState)
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return desktopFallback(thermalState: thermalState)
        }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != 0 else {
            return desktopFallback(thermalState: thermalState)
        }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        guard
            IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0)
                == KERN_SUCCESS,
            let properties = propertiesRef?.takeRetainedValue() as? [String: Any]
        else {
            return desktopFallback(thermalState: thermalState)
        }

        let batteryData = properties["BatteryData"] as? [String: Any]
        let adapterDetails = properties["AdapterDetails"] as? [String: Any]

        let currentCapacity = intValue(properties["CurrentCapacity"]) ?? 0
        let maxCapacity = intValue(properties["MaxCapacity"]) ?? 100
        let percent =
            maxCapacity > 0 && maxCapacity != 100
            ? Int((Double(currentCapacity) / Double(maxCapacity) * 100).rounded())
            : currentCapacity

        let nominalMax =
            intValue(properties["AppleRawMaxCapacity"])
            ?? intValue(properties["NominalChargeCapacity"])
            ?? intValue(batteryData?["NominalChargeCapacity"])
            ?? intValue(batteryData?["FullChargeCapacity"])
        let design =
            intValue(properties["DesignCapacity"])
            ?? intValue(batteryData?["DesignCapacity"])

        let amperage =
            signedInt64(properties["InstantAmperage"])
            ?? signedInt64(properties["Amperage"])

        return SystemStatsRawBattery(
            hasBattery: true,
            currentCapacityPercent: percent,
            isCharging: boolValue(properties["IsCharging"]),
            isFullyCharged: boolValue(properties["FullyCharged"]),
            externalConnected: boolValue(properties["ExternalConnected"]),
            voltageMillivolts: intValue(properties["Voltage"]),
            amperageMilliamps: amperage,
            cycleCount: intValue(properties["CycleCount"]),
            nominalMaxCapacity: nominalMax,
            designCapacity: design,
            timeRemainingMinutes: intValue(properties["TimeRemaining"]),
            temperatureRaw: intValue(properties["Temperature"]),
            adapterWatts: intValue(adapterDetails?["Watts"]),
            adapterName: adapterDetails?["Name"] as? String,
            thermalState: thermalState)
    }

    nonisolated private static func desktopFallback(thermalState: SystemStatsThermalState)
        -> SystemStatsRawBattery
    {
        SystemStatsRawBattery(
            hasBattery: false,
            currentCapacityPercent: 100,
            isCharging: false,
            isFullyCharged: true,
            externalConnected: true,
            voltageMillivolts: nil,
            amperageMilliamps: nil,
            cycleCount: nil,
            nominalMaxCapacity: nil,
            designCapacity: nil,
            timeRemainingMinutes: nil,
            temperatureRaw: nil,
            adapterWatts: nil,
            adapterName: nil,
            thermalState: thermalState)
    }

    nonisolated private static func boolValue(_ value: Any?) -> Bool {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return false
    }

    nonisolated private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    /// Negative discharging currents from IOKit often arrive as unsigned 64-bit two's complement.
    nonisolated private static func signedInt64(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber else { return nil }
        return Int64(bitPattern: number.uint64Value)
    }
}
