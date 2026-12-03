import Darwin
import Foundation

enum SystemStatsMemoryReader {
    nonisolated static func read() -> SystemStatsRawMemory {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        var pageSize: vm_size_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        if host_page_size(host, &pageSize) != KERN_SUCCESS || pageSize == 0 {
            pageSize = 16_384
        }

        var vmStats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let vmStatus = withUnsafeMutablePointer(to: &vmStats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        let hasSwap = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0

        var pressureLevel: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.stride
        _ = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureLevel, &pressureSize, nil, 0)

        guard vmStatus == KERN_SUCCESS else {
            return SystemStatsRawMemory(
                totalBytes: totalBytes,
                pageSize: UInt64(pageSize),
                activePages: 0,
                inactivePages: 0,
                wiredPages: 0,
                compressedPages: 0,
                speculativePages: 0,
                purgeablePages: 0,
                externalPages: 0,
                internalPages: 0,
                swapTotalBytes: hasSwap ? swap.xsu_total : 0,
                swapUsedBytes: hasSwap ? swap.xsu_used : 0,
                pressureLevelRaw: pressureLevel)
        }

        return SystemStatsRawMemory(
            totalBytes: totalBytes,
            pageSize: UInt64(pageSize),
            activePages: UInt64(vmStats.active_count),
            inactivePages: UInt64(vmStats.inactive_count),
            wiredPages: UInt64(vmStats.wire_count),
            compressedPages: UInt64(vmStats.compressor_page_count),
            speculativePages: UInt64(vmStats.speculative_count),
            purgeablePages: UInt64(vmStats.purgeable_count),
            externalPages: UInt64(vmStats.external_page_count),
            internalPages: UInt64(vmStats.internal_page_count),
            swapTotalBytes: hasSwap ? swap.xsu_total : 0,
            swapUsedBytes: hasSwap ? swap.xsu_used : 0,
            pressureLevelRaw: pressureLevel)
    }
}
