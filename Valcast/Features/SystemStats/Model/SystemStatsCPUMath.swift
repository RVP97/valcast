import Foundation

struct SystemStatsCoreTicks: Equatable, Sendable {
    let user: UInt32
    let system: UInt32
    let nice: UInt32
    let idle: UInt32
}

struct SystemStatsPerfLevel: Equatable, Sendable {
    let name: String
    let coreCount: Int
}

struct SystemStatsCPUTopology: Equatable, Sendable {
    let brand: String
    let physicalCores: Int
    let logicalCores: Int
    let perfLevels: [SystemStatsPerfLevel]

    static let unknown = Self(brand: "", physicalCores: 0, logicalCores: 0, perfLevels: [])

    /// Maps a logical core index to its hardware cluster label (e.g. Efficiency / Performance / Super).
    func clusterName(forCoreIndex index: Int) -> String {
        guard perfLevels.count > 1 else {
            return perfLevels.first?.name ?? String(localized: "Core")
        }
        // Apple Silicon enumerates lower perf-level clusters first in `host_processor_info`.
        let ordered = perfLevels.reversed()
        var offset = 0
        for level in ordered {
            let end = offset + level.coreCount
            if index < end { return level.name }
            offset = end
        }
        return perfLevels.first?.name ?? String(localized: "Core")
    }
}

struct SystemStatsCoreLoad: Equatable, Identifiable, Sendable {
    let id: Int
    let clusterName: String
    let userPercent: Double
    let systemPercent: Double
    let totalPercent: Double
}

struct SystemStatsClusterLoad: Equatable, Identifiable, Sendable {
    let name: String
    let coreCount: Int
    let averagePercent: Double

    var id: String { name }
}

struct SystemStatsLoadAverage: Equatable, Sendable {
    let one: Double
    let five: Double
    let fifteen: Double

    static let zero = Self(one: 0, five: 0, fifteen: 0)
}

struct SystemStatsCPUSnapshot: Equatable, Sendable {
    let totalPercent: Double
    let userPercent: Double
    let systemPercent: Double
    let idlePercent: Double
    let cores: [SystemStatsCoreLoad]
    let clusters: [SystemStatsClusterLoad]
    let loadAverage: SystemStatsLoadAverage
    let uptimeSeconds: TimeInterval
}

enum SystemStatsCPUMath {
    /// Computes aggregate and optional per-core CPU utilization from two consecutive tick samples.
    static func compute(
        previous: [SystemStatsCoreTicks]?,
        current: [SystemStatsCoreTicks],
        topology: SystemStatsCPUTopology,
        loadAverage: SystemStatsLoadAverage,
        uptimeSeconds: TimeInterval,
        includePerCore: Bool
    ) -> SystemStatsCPUSnapshot {
        guard let previous, previous.count == current.count, !current.isEmpty else {
            return SystemStatsCPUSnapshot(
                totalPercent: 0,
                userPercent: 0,
                systemPercent: 0,
                idlePercent: 100,
                cores: [],
                clusters: [],
                loadAverage: loadAverage,
                uptimeSeconds: max(0, uptimeSeconds))
        }

        var sumUser: UInt64 = 0
        var sumSystem: UInt64 = 0
        var sumIdle: UInt64 = 0
        var coreLoads: [SystemStatsCoreLoad] = []
        if includePerCore { coreLoads.reserveCapacity(current.count) }

        for index in current.indices {
            let prev = previous[index]
            let now = current[index]
            let userDelta = delta32(prev.user, now.user) + delta32(prev.nice, now.nice)
            let systemDelta = delta32(prev.system, now.system)
            let idleDelta = delta32(prev.idle, now.idle)
            sumUser += userDelta
            sumSystem += systemDelta
            sumIdle += idleDelta

            if includePerCore {
                let total = Double(userDelta + systemDelta + idleDelta)
                let userPct = total > 0 ? clampPercent(Double(userDelta) / total * 100) : 0
                let sysPct = total > 0 ? clampPercent(Double(systemDelta) / total * 100) : 0
                coreLoads.append(
                    SystemStatsCoreLoad(
                        id: index,
                        clusterName: topology.clusterName(forCoreIndex: index),
                        userPercent: userPct,
                        systemPercent: sysPct,
                        totalPercent: clampPercent(userPct + sysPct)))
            }
        }

        let totalTicks = Double(sumUser + sumSystem + sumIdle)
        let userPercent = totalTicks > 0 ? clampPercent(Double(sumUser) / totalTicks * 100) : 0
        let systemPercent = totalTicks > 0 ? clampPercent(Double(sumSystem) / totalTicks * 100) : 0
        let totalPercent = clampPercent(userPercent + systemPercent)
        let idlePercent = clampPercent(100 - totalPercent)

        let clusters = includePerCore ? summarizeClusters(coreLoads) : []

        return SystemStatsCPUSnapshot(
            totalPercent: totalPercent,
            userPercent: userPercent,
            systemPercent: systemPercent,
            idlePercent: idlePercent,
            cores: coreLoads,
            clusters: clusters,
            loadAverage: loadAverage,
            uptimeSeconds: max(0, uptimeSeconds))
    }

    static func delta32(_ previous: UInt32, _ current: UInt32) -> UInt64 {
        if current >= previous {
            return UInt64(current - previous)
        }
        return UInt64(UInt32.max - previous) + UInt64(current) + 1
    }

    private static func clampPercent(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    private static func summarizeClusters(_ cores: [SystemStatsCoreLoad]) -> [SystemStatsClusterLoad] {
        var order: [String] = []
        var totals: [String: Double] = [:]
        var counts: [String: Int] = [:]
        for core in cores {
            if totals[core.clusterName] == nil { order.append(core.clusterName) }
            totals[core.clusterName, default: 0] += core.totalPercent
            counts[core.clusterName, default: 0] += 1
        }
        return order.map { name in
            let count = counts[name, default: 1]
            let avg = totals[name, default: 0] / Double(count)
            return SystemStatsClusterLoad(name: name, coreCount: count, averagePercent: avg)
        }
    }
}
