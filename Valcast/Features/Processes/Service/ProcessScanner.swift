import Darwin
import Foundation

/// Reads the process table and listening sockets straight from libproc, never through `ps` or `lsof`.
enum ProcessScanner {
    /// Every process this user may see; another user's report a name but no CPU or memory.
    nonisolated static func sample() -> [ProcessSample] {
        allPIDs().compactMap(sample(pid:))
    }

    /// Processes with a TCP socket listening, or a UDP socket bound, on `port`.
    nonisolated static func listeners(on port: UInt16) -> [ProcessSample] {
        allPIDs().filter { listens(pid: $0, port: port) }.compactMap(sample(pid:))
    }

    /// Every listening TCP port across readable processes, for the Local Servers dashboard.
    nonisolated static func allListeningTCPPorts() -> [ListeningPortSample] {
        var results: [ListeningPortSample] = []
        for pid in allPIDs() {
            let ports = listeningTCPPorts(pid: pid)
            guard !ports.isEmpty, let info = sample(pid: pid) else { continue }
            for port in ports {
                results.append(ListeningPortSample(port: port, sample: info))
            }
        }
        return results
    }

    nonisolated private static func allPIDs() -> [Int32] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        // Headroom for processes started between the count and the read.
        var pids = [Int32](repeating: 0, count: Int(estimate) + 64)
        let bytes = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard bytes > 0 else { return [] }
        return Array(pids.prefix(Int(bytes))).filter { $0 >= 0 }
    }

    nonisolated private static func sample(pid: Int32) -> ProcessSample? {
        let path = self.path(of: pid)
        let shortName = name(of: pid)
        guard let display = shortName ?? path.map({ ($0 as NSString).lastPathComponent }) else {
            return pid == 0 ? ProcessSample(pid: 0, name: "kernel_task", path: nil, cpuTime: nil, memory: nil) : nil
        }
        var usage = rusage_info_v4()
        let readable = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        } == 0
        return ProcessSample(
            pid: pid, name: display, path: path,
            cpuTime: readable ? nanoseconds(usage.ri_user_time + usage.ri_system_time) : nil,
            memory: readable ? usage.ri_phys_footprint : nil)
    }

    nonisolated private static func name(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let name = string(buffer)
        return name.isEmpty ? nil : name
    }

    nonisolated private static func path(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return string(buffer)
    }

    nonisolated private static func string(_ buffer: [CChar]) -> String {
        String(bytes: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), encoding: .utf8) ?? ""
    }

    /// rusage CPU times are Mach ticks, which are nanoseconds only on Intel.
    nonisolated private static func nanoseconds(_ ticks: UInt64) -> UInt64 {
        var timebase = mach_timebase_info_data_t()
        guard mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom != 0 else { return ticks }
        return ticks.multipliedReportingOverflow(by: UInt64(timebase.numer)).partialValue
            / UInt64(timebase.denom)
    }

    nonisolated private static func listens(pid: Int32, port: UInt16) -> Bool {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return false }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let filled = fds.withUnsafeMutableBytes { buffer in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard filled > 0 else { return false }
        for fd in fds.prefix(Int(filled) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            if socket(pid: pid, fd: fd.proc_fd, listensOn: port) { return true }
        }
        return false
    }

    nonisolated private static func listeningTCPPorts(pid: Int32) -> [UInt16] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let filled = fds.withUnsafeMutableBytes { buffer in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard filled > 0 else { return [] }
        var ports: [UInt16] = []
        for fd in fds.prefix(Int(filled) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let infoSize = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, infoSize) == infoSize
            else { continue }
            let socket = info.psi
            guard socket.soi_family == AF_INET || socket.soi_family == AF_INET6,
                Int(socket.soi_kind) == Int(SOCKINFO_TCP),
                socket.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
            else { continue }
            let port = UInt16(
                bigEndian: UInt16(truncatingIfNeeded: socket.soi_proto.pri_tcp.tcpsi_ini.insi_lport))
            if port > 0, !ports.contains(port) { ports.append(port) }
        }
        return ports
    }

    nonisolated private static func socket(pid: Int32, fd: Int32, listensOn port: UInt16) -> Bool {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { return false }
        let socket = info.psi
        guard socket.soi_family == AF_INET || socket.soi_family == AF_INET6 else { return false }
        switch Int(socket.soi_kind) {
        case Int(SOCKINFO_TCP):
            let tcp = socket.soi_proto.pri_tcp
            return tcp.tcpsi_state == TSI_S_LISTEN
                && UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)) == port
        case Int(SOCKINFO_IN):
            guard socket.soi_protocol == IPPROTO_UDP else { return false }
            let local = socket.soi_proto.pri_in.insi_lport
            return UInt16(bigEndian: UInt16(truncatingIfNeeded: local)) == port
        default:
            return false
        }
    }
}
