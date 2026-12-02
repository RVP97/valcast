import AppKit

/// Free Port's lookup: which processes listen on the port the search field names.
@MainActor
@Observable
final class PortSession {
    private(set) var port: UInt16?
    private(set) var listeners: [RunningProcess] = []
    private(set) var isSearching = false

    /// Called per keystroke by the screen's `.task(id:)`, which cancels the one before.
    func lookUp(_ query: String) async {
        let port = PortNumber.parse(query)
        self.port = port
        guard let port else {
            listeners = []
            isSearching = false
            return
        }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let samples = await Self.scan(port)
        guard !Task.isCancelled, self.port == port else { return }
        listeners = Self.rows(samples)
        isSearching = false
    }

    /// Re-reads the same port, as after a kill, so a process that is gone drops out.
    func refresh() async {
        guard let port else { return }
        let samples = await Self.scan(port)
        guard self.port == port else { return }
        listeners = Self.rows(samples)
    }

    func reset() {
        port = nil
        listeners = []
        isSearching = false
    }

    private static func rows(_ samples: [ProcessSample]) -> [RunningProcess] {
        let appNames = Dictionary(
            samples.compactMap { sample in
                NSRunningApplication(processIdentifier: sample.pid)?.localizedName.map { (sample.pid, $0) }
            }, uniquingKeysWith: { first, _ in first })
        return ProcessRanking.rows(
            samples: samples, previousCPU: [:], elapsed: 0, appNames: appNames,
            ownPID: ProcessInfo.processInfo.processIdentifier)
    }

    @concurrent private static func scan(_ port: UInt16) async -> [ProcessSample] {
        ProcessScanner.listeners(on: port)
    }
}
