import Foundation

enum SystemStatsModule: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case cpu
    case memory
    case network
    case disk
    case battery

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: String(localized: "CPU")
        case .memory: String(localized: "Memory")
        case .network: String(localized: "Network")
        case .disk: String(localized: "Disk")
        case .battery: String(localized: "Battery")
        }
    }

    var shortLabel: String {
        switch self {
        case .cpu: String(localized: "CPU")
        case .memory: String(localized: "RAM")
        case .network: String(localized: "NET")
        case .disk: String(localized: "DSK")
        case .battery: String(localized: "BAT")
        }
    }

    var sfSymbol: String {
        switch self {
        case .cpu: "cpu.fill"
        case .memory: "memorychip.fill"
        case .network: "network"
        case .disk: "internaldrive.fill"
        case .battery: "battery.75percent"
        }
    }
}

enum SystemStatsDisplayStyle: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case sparkline
    case bar
    case numeric
    case combined

    var id: Self { self }

    var title: String {
        switch self {
        case .sparkline: String(localized: "Graph")
        case .bar: String(localized: "Bar")
        case .numeric: String(localized: "Text")
        case .combined: String(localized: "Combined")
        }
    }
}

enum SystemStatsUpdateInterval: Int, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case threeSeconds = 3
    case fiveSeconds = 5

    var id: Self { self }

    var seconds: TimeInterval { TimeInterval(rawValue) }

    var title: String {
        switch self {
        case .oneSecond: String(localized: "1 second")
        case .twoSeconds: String(localized: "2 seconds")
        case .threeSeconds: String(localized: "3 seconds")
        case .fiveSeconds: String(localized: "5 seconds")
        }
    }

    var shortTitle: String {
        "\(rawValue)s"
    }
}

struct SystemStatsSensorConfig: Codable, Equatable, Hashable, Identifiable, Sendable {
    let module: SystemStatsModule
    var isEnabled: Bool
    var style: SystemStatsDisplayStyle?

    var id: SystemStatsModule { module }
}

enum SystemStatsConfiguration {
    static let historyCapacity = 60

    static let defaultSensors: [SystemStatsSensorConfig] = SystemStatsModule.allCases.map {
        SystemStatsSensorConfig(module: $0, isEnabled: true, style: nil)
    }

    /// Keeps every module exactly once, preserving saved order and appending any missing ones.
    static func sanitize(_ configs: [SystemStatsSensorConfig]) -> [SystemStatsSensorConfig] {
        var seen: Set<SystemStatsModule> = []
        var result: [SystemStatsSensorConfig] = []
        result.reserveCapacity(SystemStatsModule.allCases.count)
        for config in configs where seen.insert(config.module).inserted {
            result.append(config)
        }
        for module in SystemStatsModule.allCases where !seen.contains(module) {
            result.append(SystemStatsSensorConfig(module: module, isEnabled: false, style: nil))
        }
        return result
    }

    static func enabledModules(in configs: [SystemStatsSensorConfig]) -> [SystemStatsModule] {
        sanitize(configs).filter(\.isEnabled).map(\.module)
    }

    static func effectiveStyle(
        for module: SystemStatsModule,
        in configs: [SystemStatsSensorConfig],
        defaultStyle: SystemStatsDisplayStyle
    ) -> SystemStatsDisplayStyle {
        configs.first(where: { $0.module == module })?.style ?? defaultStyle
    }

    static func move(
        _ configs: [SystemStatsSensorConfig],
        module: SystemStatsModule,
        offset: Int
    ) -> [SystemStatsSensorConfig] {
        var list = sanitize(configs)
        guard let index = list.firstIndex(where: { $0.module == module }) else { return list }
        let target = index + offset
        guard list.indices.contains(target) else { return list }
        let item = list.remove(at: index)
        list.insert(item, at: target)
        return list
    }
}
