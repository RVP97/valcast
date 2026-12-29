import AppKit

@MainActor
@Observable
final class LocalServersSession {
    private(set) var entries: [LocalServerEntry] = []
    private(set) var isLoading = false
    @ObservationIgnored private var generation = 0

    func refresh() async {
        generation += 1
        let expected = generation
        isLoading = true
        let samples = await Self.scan()
        guard !Task.isCancelled, generation == expected else { return }
        let appNames = Dictionary(
            samples.compactMap { item in
                NSRunningApplication(processIdentifier: item.sample.pid)?.localizedName.map {
                    (item.sample.pid, $0)
                }
            }, uniquingKeysWith: { first, _ in first })
        entries = LocalServerRanking.entries(
            samples: samples, appNames: appNames,
            ownPID: ProcessInfo.processInfo.processIdentifier)
        isLoading = false
    }

    @concurrent private static func scan() async -> [ListeningPortSample] {
        ProcessScanner.allListeningTCPPorts()
    }
}
