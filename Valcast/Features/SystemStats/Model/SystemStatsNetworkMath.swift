import Foundation

struct SystemStatsInterfaceCounters: Equatable, Sendable {
    let name: String
    let bytesIn: UInt32
    let bytesOut: UInt32
    let isUp: Bool
    let isRunning: Bool
    let isLoopback: Bool
    let ipv4: String?
    let ipv6: String?
}

struct SystemStatsWiFiInfo: Equatable, Sendable {
    let interfaceName: String
    let rssi: Int
    let noise: Int
    let transmitRateMbps: Double
    let channel: Int?
}

struct SystemStatsNetworkSnapshot: Equatable, Sendable {
    let downloadBytesPerSec: Double
    let uploadBytesPerSec: Double
    let sessionDownloadedBytes: UInt64
    let sessionUploadedBytes: UInt64
    let activeInterfaceName: String?
    let ipv4: String?
    let ipv6: String?
    let wifi: SystemStatsWiFiInfo?
}

enum SystemStatsNetworkMath {
    /// Physical interfaces only so VPN tunnels (`utun`) and virtual bridges never double-count traffic.
    static func isPhysicalInterface(_ name: String) -> Bool {
        name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    /// Computes delta for `if_data`'s 32-bit byte counter, handling wraparound at 4 GiB.
    static func delta32(previous: UInt32, current: UInt32) -> UInt64 {
        if current >= previous {
            return UInt64(current - previous)
        }
        return UInt64(UInt32.max - previous) + UInt64(current) + 1
    }

    static func compute(
        previous: [String: SystemStatsInterfaceCounters]?,
        current: [SystemStatsInterfaceCounters],
        elapsedSeconds: TimeInterval,
        sessionDownloaded: UInt64,
        sessionUploaded: UInt64,
        wifi: SystemStatsWiFiInfo?
    ) -> (snapshot: SystemStatsNetworkSnapshot, sessionDownloaded: UInt64, sessionUploaded: UInt64) {
        let active = current.filter { $0.isUp && $0.isRunning && !$0.isLoopback }
        let physical = active.filter { isPhysicalInterface($0.name) }
        let counted = physical.isEmpty ? active : physical

        var deltaIn: UInt64 = 0
        var deltaOut: UInt64 = 0
        if let previous, elapsedSeconds > 0 {
            for iface in counted {
                guard let prev = previous[iface.name] else { continue }
                deltaIn += delta32(previous: prev.bytesIn, current: iface.bytesIn)
                deltaOut += delta32(previous: prev.bytesOut, current: iface.bytesOut)
            }
        }

        let nextDown = sessionDownloaded + deltaIn
        let nextUp = sessionUploaded + deltaOut
        let downRate = elapsedSeconds > 0 ? Double(deltaIn) / elapsedSeconds : 0
        let upRate = elapsedSeconds > 0 ? Double(deltaOut) / elapsedSeconds : 0

        let primary = selectPrimaryInterface(from: counted, wifiName: wifi?.interfaceName)
        let matchingWiFi =
            wifi.flatMap { info in
                primary?.name == info.interfaceName ? info : nil
            }

        let snapshot = SystemStatsNetworkSnapshot(
            downloadBytesPerSec: downRate,
            uploadBytesPerSec: upRate,
            sessionDownloadedBytes: nextDown,
            sessionUploadedBytes: nextUp,
            activeInterfaceName: primary?.name,
            ipv4: primary?.ipv4,
            ipv6: primary?.ipv6,
            wifi: matchingWiFi)
        return (snapshot, nextDown, nextUp)
    }

    private static func selectPrimaryInterface(
        from interfaces: [SystemStatsInterfaceCounters],
        wifiName: String?
    ) -> SystemStatsInterfaceCounters? {
        if let withIPv4 = interfaces.first(where: { $0.ipv4 != nil && $0.name != wifiName }) {
            return withIPv4
        }
        if let wifiName,
            let wifiIface = interfaces.first(where: { $0.name == wifiName && ($0.ipv4 != nil || $0.ipv6 != nil) })
        {
            return wifiIface
        }
        if let anyIP = interfaces.first(where: { $0.ipv4 != nil || $0.ipv6 != nil }) {
            return anyIP
        }
        return interfaces.first
    }
}
