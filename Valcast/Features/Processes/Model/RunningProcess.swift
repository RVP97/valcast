import Foundation

/// One process as the kernel reported it at one instant. Nil readings belong to another user.
struct ProcessSample: Equatable, Sendable {
    let pid: Int32
    let name: String
    let path: String?
    /// User plus system CPU time, in nanoseconds.
    let cpuTime: UInt64?
    /// Physical footprint, what Activity Monitor's Memory column shows.
    let memory: UInt64?
}

/// A row of the process list: a sample plus what two samples and the app list say about it.
struct RunningProcess: Equatable, Identifiable, Sendable {
    let pid: Int32
    let name: String
    let path: String?
    /// One core fully busy is 100%, as in Activity Monitor; nil until a second sample arrives.
    let cpuPercent: Double?
    let memory: UInt64?
    let isApplication: Bool
    let isProtected: Bool

    var id: Int32 { pid }
}

enum ProcessSort: String, CaseIterable, Identifiable, Sendable {
    case cpu
    case memory

    var id: Self { self }
}

enum ProcessRanking {
    /// Joins a fresh sample to the previous one's CPU times; `elapsed` is nanoseconds between them.
    static func rows(
        samples: [ProcessSample], previousCPU: [Int32: UInt64], elapsed: UInt64,
        appNames: [Int32: String], ownPID: Int32
    ) -> [RunningProcess] {
        samples.map { sample in
            var percent: Double?
            if let now = sample.cpuTime, let before = previousCPU[sample.pid], elapsed > 0 {
                percent = Double(now >= before ? now - before : 0) / Double(elapsed) * 100
            }
            let name = appNames[sample.pid] ?? sample.name
            return RunningProcess(
                pid: sample.pid, name: name, path: sample.path, cpuPercent: percent,
                memory: sample.memory, isApplication: appNames[sample.pid] != nil,
                isProtected: ProcessProtection.isProtected(
                    pid: sample.pid, name: sample.name, ownPID: ownPID))
        }
    }

    /// Filters by name, path or PID, then orders by the chosen column, heaviest first.
    static func ranked(_ processes: [RunningProcess], query: String, sort: ProcessSort)
        -> [RunningProcess]
    {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let matching =
            needle.isEmpty
            ? processes
            : processes.filter { process in
                process.name.localizedStandardContains(needle)
                    || String(process.pid) == needle
                    || (process.path.map { ($0 as NSString).lastPathComponent }?
                        .localizedStandardContains(needle) ?? false)
            }
        return matching.sorted { lhs, rhs in
            let left = key(lhs, sort)
            let right = key(rhs, sort)
            if left != right { return left > right }
            let byName = lhs.name.localizedStandardCompare(rhs.name)
            return byName == .orderedSame ? lhs.pid < rhs.pid : byName == .orderedAscending
        }
    }

    private static func key(_ process: RunningProcess, _ sort: ProcessSort) -> Double {
        switch sort {
        case .cpu: process.cpuPercent ?? -1
        case .memory: process.memory.map(Double.init) ?? -1
        }
    }
}

/// Processes no action may quit: the ones macOS cannot run without, and Valcast itself.
enum ProcessProtection {
    static let protectedNames: Set<String> = ["kernel_task", "launchd", "WindowServer", "loginwindow"]

    static func isProtected(pid: Int32, name: String, ownPID: Int32) -> Bool {
        pid <= 1 || pid == ownPID || protectedNames.contains(name)
    }
}

enum ProcessFormatting {
    static func cpu(_ percent: Double?, locale: Locale) -> String {
        guard let percent else { return "–" }
        return (percent / 100).formatted(
            .percent.precision(.fractionLength(1)).locale(locale))
    }

    static func memory(_ bytes: UInt64?, locale: Locale) -> String {
        guard let bytes else { return "–" }
        return Int64(clamping: bytes).formatted(.byteCount(style: .memory).locale(locale))
    }
}

/// A port as typed into Free Port: "3000", ":8080", "localhost:5173".
enum PortNumber {
    static func parse(_ text: String) -> UInt16? {
        var trimmed = text.trimmingCharacters(in: .whitespaces)
        if let colon = trimmed.lastIndex(of: ":") { trimmed = String(trimmed[trimmed.index(after: colon)...]) }
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
            let value = Int(trimmed), (1...65535).contains(value)
        else { return nil }
        return UInt16(value)
    }

    /// Root-search syntax requires a leading colon (":3000") so plain numbers stay calculator input.
    static func parseInlineQuery(_ text: String) -> UInt16? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(":") else { return nil }
        let digits = trimmed.dropFirst()
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
            let value = Int(digits), (1...65535).contains(value)
        else { return nil }
        return UInt16(value)
    }
}
