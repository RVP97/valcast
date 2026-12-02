import Darwin
import Foundation

/// One reading of this process's own cost; every field is what Activity Monitor reports.
struct ProcessUsage: Sendable {
    /// `phys_footprint`, the number Activity Monitor's Memory column shows.
    let footprintBytes: UInt64
    let cpuTime: Duration
    let startDate: Date?
    let instant: ContinuousClock.Instant

    static func current() -> ProcessUsage {
        ProcessUsage(
            footprintBytes: footprint() ?? 0, cpuTime: cpuTime(), startDate: startDate,
            instant: .now)
    }

    /// CPU share between two readings, where 1 is one core fully busy.
    func cpuLoad(since earlier: ProcessUsage) -> Double? {
        let wall = instant - earlier.instant
        guard wall >= .milliseconds(500) else { return nil }
        return max(0, (cpuTime - earlier.cpuTime) / wall)
    }

    private static func footprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : nil
    }

    private static func cpuTime() -> Duration {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return .zero }
        return duration(usage.ru_utime) + duration(usage.ru_stime)
    }

    private static func duration(_ time: timeval) -> Duration {
        .seconds(Int64(time.tv_sec)) + .microseconds(Int64(time.tv_usec))
    }

    /// Fixed for the life of the process, so it is read once.
    private static let startDate: Date? = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(
            timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1e6)
    }()
}
