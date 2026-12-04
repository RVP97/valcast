import Darwin
import Foundation

enum SystemStatsCPUReader {
    /// Static topology read once per monitoring session to avoid per-tick sysctl overhead.
    nonisolated static func readTopology() -> SystemStatsCPUTopology {
        let brand = sysctlString("machdep.cpu.brand_string") ?? ""
        let physical = sysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount
        let logical = sysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount
        let levelCount = sysctlInt("hw.nperflevels") ?? 0

        var levels: [SystemStatsPerfLevel] = []
        if levelCount > 0 {
            for level in 0..<levelCount {
                let name = sysctlString("hw.perflevel\(level).name") ?? "Level \(level)"
                let count = sysctlInt("hw.perflevel\(level).physicalcpu") ?? 0
                if count > 0 {
                    levels.append(SystemStatsPerfLevel(name: name, coreCount: count))
                }
            }
        }
        return SystemStatsCPUTopology(
            brand: brand,
            physicalCores: physical,
            logicalCores: logical,
            perfLevels: levels)
    }

    nonisolated static func readCoreTicks() -> [SystemStatsCoreTicks] {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var cpuCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0
        let status = host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &cpuInfoCount)
        guard status == KERN_SUCCESS, let info = cpuInfo else { return [] }
        defer {
            let size = vm_size_t(cpuInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [SystemStatsCoreTicks] = []
        ticks.reserveCapacity(Int(cpuCount))
        for index in 0..<Int(cpuCount) {
            let base = index * stride
            ticks.append(
                SystemStatsCoreTicks(
                    user: UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                    system: UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                    nice: UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]),
                    idle: UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])))
        }
        return ticks
    }

    nonisolated static func readLoadAverage() -> SystemStatsLoadAverage {
        var averages = [Double](repeating: 0, count: 3)
        guard getloadavg(&averages, 3) == 3 else { return .zero }
        return SystemStatsLoadAverage(one: averages[0], five: averages[1], fifteen: averages[2])
    }

    nonisolated static func readUptimeSeconds() -> TimeInterval {
        var boot = timeval()
        var size = MemoryLayout<timeval>.stride
        if sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0, boot.tv_sec > 0 {
            let bootTime = TimeInterval(boot.tv_sec) + TimeInterval(boot.tv_usec) / 1_000_000
            return max(0, Date().timeIntervalSince1970 - bootTime)
        }
        return ProcessInfo.processInfo.systemUptime
    }

    nonisolated private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    nonisolated private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:))
        return String(bytes: bytes, encoding: .utf8)
    }
}
