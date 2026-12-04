import CoreWLAN
import Darwin
import Foundation

enum SystemStatsNetworkReader {
    private struct MutableInterface {
        var bytesIn: UInt32 = 0
        var bytesOut: UInt32 = 0
        var isUp = false
        var isRunning = false
        var isLoopback = false
        var ipv4: String?
        var ipv6: String?
    }

    nonisolated static func readInterfaces() -> [SystemStatsInterfaceCounters] {
        var firstAddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&firstAddr) == 0, let head = firstAddr else { return [] }
        defer { freeifaddrs(head) }

        var order: [String] = []
        var table: [String: MutableInterface] = [:]

        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let current = cursor {
            let entry = current.pointee
            let name = String(cString: entry.ifa_name)
            if table[name] == nil {
                order.append(name)
                table[name] = MutableInterface()
            }

            let flags = Int32(entry.ifa_flags)
            if (flags & IFF_UP) != 0 { table[name]?.isUp = true }
            if (flags & IFF_RUNNING) != 0 { table[name]?.isRunning = true }
            if (flags & IFF_LOOPBACK) != 0 { table[name]?.isLoopback = true }

            if let addr = entry.ifa_addr {
                let family = Int32(addr.pointee.sa_family)
                if family == AF_LINK, let data = entry.ifa_data {
                    let linkData = data.assumingMemoryBound(to: if_data.self).pointee
                    table[name]?.bytesIn = linkData.ifi_ibytes
                    table[name]?.bytesOut = linkData.ifi_obytes
                } else if family == AF_INET, let ip = numericAddress(addr) {
                    if table[name]?.ipv4 == nil { table[name]?.ipv4 = ip }
                } else if family == AF_INET6, let ip = numericAddress(addr) {
                    let existing = table[name]?.ipv6
                    let isLinkLocal = ip.hasPrefix("fe80:")
                    if existing == nil || (existing?.hasPrefix("fe80:") == true && !isLinkLocal) {
                        table[name]?.ipv6 = ip
                    }
                }
            }
            cursor = entry.ifa_next
        }

        return order.compactMap { name in
            guard let item = table[name] else { return nil }
            return SystemStatsInterfaceCounters(
                name: name,
                bytesIn: item.bytesIn,
                bytesOut: item.bytesOut,
                isUp: item.isUp,
                isRunning: item.isRunning,
                isLoopback: item.isLoopback,
                ipv4: item.ipv4,
                ipv6: item.ipv6)
        }
    }

    /// Reads radio link metrics only (RSSI, noise, rate, channel); never queries SSID or Location.
    nonisolated static func readWiFiInfo() -> SystemStatsWiFiInfo? {
        guard let interface = CWWiFiClient.shared().interface(),
            interface.powerOn(),
            let name = interface.interfaceName
        else { return nil }
        let rssi = interface.rssiValue()
        let rate = interface.transmitRate()
        guard rssi != 0 || rate > 0 else { return nil }
        return SystemStatsWiFiInfo(
            interfaceName: name,
            rssi: rssi,
            noise: interface.noiseMeasurement(),
            transmitRateMbps: rate,
            channel: interface.wlanChannel()?.channelNumber)
    }

    nonisolated private static func numericAddress(_ addr: UnsafePointer<sockaddr>) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(
            addr,
            socklen_t(addr.pointee.sa_len),
            &host,
            socklen_t(host.count),
            nil,
            0,
            NI_NUMERICHOST)
        guard result == 0 else { return nil }
        let bytes = host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:))
        guard let raw = String(bytes: bytes, encoding: .utf8), !raw.isEmpty else { return nil }
        // Strip `%en0` scope suffix from IPv6 link-local addresses for cleaner display.
        if let percent = raw.firstIndex(of: "%") {
            return String(raw[..<percent])
        }
        return raw
    }
}
