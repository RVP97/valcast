import AppKit

/// The process list while Search Processes is up: resampled every two seconds, dropped on close.
@MainActor
@Observable
final class ProcessSession {
    static let interval: Duration = .seconds(2)

    private(set) var processes: [RunningProcess] = []
    private(set) var isLoaded = false
    var sort: ProcessSort = .cpu
    @ObservationIgnored private var previousCPU: [Int32: UInt64] = [:]
    @ObservationIgnored private var previousUptime: UInt64 = 0

    /// Owned by the screen's `.task`, so it stops when the screen or the palette goes away.
    func run() async {
        await refresh()
        // A rate needs two samples; the first follows quickly so the CPU column fills at once.
        if !Task.isCancelled { try? await Task.sleep(for: .milliseconds(400)) }
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: Self.interval)
        }
        reset()
    }

    func refresh() async {
        let samples = await Self.scan()
        guard !Task.isCancelled else { return }
        let uptime = DispatchTime.now().uptimeNanoseconds
        let appNames = Dictionary(
            NSWorkspace.shared.runningApplications.compactMap { app in
                app.localizedName.map { (app.processIdentifier, $0) }
            }, uniquingKeysWith: { first, _ in first })
        processes = ProcessRanking.rows(
            samples: samples, previousCPU: previousCPU,
            elapsed: previousUptime == 0 ? 0 : uptime - previousUptime, appNames: appNames,
            ownPID: ProcessInfo.processInfo.processIdentifier)
        previousCPU = Dictionary(
            samples.compactMap { sample in sample.cpuTime.map { (sample.pid, $0) } },
            uniquingKeysWith: { first, _ in first })
        previousUptime = uptime
        isLoaded = true
    }

    func reset() {
        processes = []
        previousCPU = [:]
        previousUptime = 0
        isLoaded = false
    }

    @concurrent private static func scan() async -> [ProcessSample] {
        ProcessScanner.sample()
    }
}
