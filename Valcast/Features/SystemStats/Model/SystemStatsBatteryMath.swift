import Foundation

enum SystemStatsThermalState: String, Equatable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    var title: String {
        switch self {
        case .nominal: String(localized: "Nominal")
        case .fair: String(localized: "Fair")
        case .serious: String(localized: "Serious")
        case .critical: String(localized: "Critical")
        }
    }

    init(processInfoState: ProcessInfo.ThermalState) {
        switch processInfoState {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }
}

enum SystemStatsPowerState: String, Equatable, Sendable {
    case charging
    case discharging
    case charged
    case pluggedNotCharging
    case desktopAC

    var title: String {
        switch self {
        case .charging: String(localized: "Charging")
        case .discharging: String(localized: "On Battery")
        case .charged: String(localized: "Fully Charged")
        case .pluggedNotCharging: String(localized: "Power Adapter")
        case .desktopAC: String(localized: "AC Power")
        }
    }
}

struct SystemStatsRawBattery: Equatable, Sendable {
    let hasBattery: Bool
    let currentCapacityPercent: Int
    let isCharging: Bool
    let isFullyCharged: Bool
    let externalConnected: Bool
    let voltageMillivolts: Int?
    let amperageMilliamps: Int64?
    let cycleCount: Int?
    let nominalMaxCapacity: Int?
    let designCapacity: Int?
    let timeRemainingMinutes: Int?
    let temperatureRaw: Int?
    let adapterWatts: Int?
    let adapterName: String?
    let thermalState: SystemStatsThermalState
}

struct SystemStatsBatterySnapshot: Equatable, Sendable {
    let hasBattery: Bool
    let chargePercent: Int
    let powerState: SystemStatsPowerState
    let watts: Double?
    let cycleCount: Int?
    let healthPercent: Double?
    let timeRemainingMinutes: Int?
    let temperatureCelsius: Double?
    let adapterWatts: Int?
    let adapterName: String?
    let thermalState: SystemStatsThermalState
}

enum SystemStatsBatteryMath {
    /// IOKit reports `TimeRemaining` as 65535 while estimating.
    private static let invalidTimeSentinel = 65535

    static func compute(_ raw: SystemStatsRawBattery) -> SystemStatsBatterySnapshot {
        guard raw.hasBattery else {
            return SystemStatsBatterySnapshot(
                hasBattery: false,
                chargePercent: 100,
                powerState: .desktopAC,
                watts: nil,
                cycleCount: nil,
                healthPercent: nil,
                timeRemainingMinutes: nil,
                temperatureCelsius: nil,
                adapterWatts: raw.adapterWatts,
                adapterName: raw.adapterName,
                thermalState: raw.thermalState)
        }

        let charge = min(max(raw.currentCapacityPercent, 0), 100)
        let powerState: SystemStatsPowerState
        if raw.isCharging {
            powerState = .charging
        } else if raw.externalConnected {
            powerState = raw.isFullyCharged || charge >= 100 ? .charged : .pluggedNotCharging
        } else {
            powerState = .discharging
        }

        let watts = computeWatts(
            voltageMillivolts: raw.voltageMillivolts,
            amperageMilliamps: raw.amperageMilliamps)
        let health = computeHealth(
            nominalMaxCapacity: raw.nominalMaxCapacity,
            designCapacity: raw.designCapacity)
        let validTime = raw.timeRemainingMinutes.flatMap { minutes in
            (minutes > 0 && minutes < invalidTimeSentinel) ? minutes : nil
        }
        let temperature = raw.temperatureRaw.flatMap(convertTemperature)

        return SystemStatsBatterySnapshot(
            hasBattery: true,
            chargePercent: charge,
            powerState: powerState,
            watts: watts,
            cycleCount: raw.cycleCount,
            healthPercent: health,
            timeRemainingMinutes: validTime,
            temperatureCelsius: temperature,
            adapterWatts: raw.adapterWatts,
            adapterName: raw.adapterName,
            thermalState: raw.thermalState)
    }

    static func computeWatts(voltageMillivolts: Int?, amperageMilliamps: Int64?) -> Double? {
        guard let voltage = voltageMillivolts, voltage > 0, let amps = amperageMilliamps else {
            return nil
        }
        return (Double(voltage) * Double(amps)) / 1_000_000.0
    }

    static func computeHealth(nominalMaxCapacity: Int?, designCapacity: Int?) -> Double? {
        guard let maxCap = nominalMaxCapacity, let design = designCapacity, maxCap > 0, design > 0 else {
            return nil
        }
        return min(max(Double(maxCap) / Double(design) * 100.0, 0), 100)
    }

    /// Handles both centi-Kelvin (e.g. 30315 = 30.0 C) and centi-Celsius (e.g. 3020 = 30.2 C).
    static func convertTemperature(_ raw: Int) -> Double? {
        guard raw > 0 else { return nil }
        let celsius: Double
        if raw >= 20_000 {
            celsius = Double(raw) / 100.0 - 273.15
        } else {
            celsius = Double(raw) / 100.0
        }
        guard (-20...120).contains(celsius) else { return nil }
        return celsius
    }
}
