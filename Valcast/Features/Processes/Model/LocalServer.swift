import Foundation

struct ListeningPortSample: Equatable, Sendable {
    let port: UInt16
    let sample: ProcessSample
}

struct LocalServerEntry: Equatable, Identifiable, Sendable {
    let port: UInt16
    let process: RunningProcess

    var id: String { "\(process.pid):\(port)" }
    var urlString: String { "http://localhost:\(port)" }
    var portLabel: String { ":\(port)" }
}

enum LocalServerRanking {
    static func entries(
        samples: [ListeningPortSample], appNames: [Int32: String], ownPID: Int32
    ) -> [LocalServerEntry] {
        var seen = Set<String>()
        var result: [LocalServerEntry] = []
        for item in samples {
            let key = "\(item.sample.pid):\(item.port)"
            guard seen.insert(key).inserted else { continue }
            let rows = ProcessRanking.rows(
                samples: [item.sample], previousCPU: [:], elapsed: 0, appNames: appNames,
                ownPID: ownPID)
            guard let process = rows.first else { continue }
            result.append(LocalServerEntry(port: item.port, process: process))
        }
        return result.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            return lhs.process.name.localizedStandardCompare(rhs.process.name) == .orderedAscending
        }
    }

    static func filtered(_ entries: [LocalServerEntry], query: String) -> [LocalServerEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        let stripped = trimmed.hasPrefix(":") ? String(trimmed.dropFirst()) : trimmed
        return entries.filter { entry in
            String(entry.port).contains(stripped)
                || entry.portLabel.contains(trimmed)
                || entry.process.name.localizedStandardContains(trimmed)
                || String(entry.process.pid) == stripped
        }
    }
}
