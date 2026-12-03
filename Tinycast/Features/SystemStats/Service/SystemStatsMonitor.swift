import AppKit
import Foundation

/// Owns System Stats live snapshots, bounded 60-sample ring buffers, and the single sampling loop.
@MainActor
@Observable
final class SystemStatsMonitor {
    private(set) var topology: SystemStatsCPUTopology = .unknown
    private(set) var cpu: SystemStatsCPUSnapshot?
    private(set) var memory: SystemStatsMemorySnapshot?
    private(set) var network: SystemStatsNetworkSnapshot?
    private(set) var disk: SystemStatsDiskSnapshot?
    private(set) var battery: SystemStatsBatterySnapshot?

    private(set) var cpuHistory = SystemStatsRingBuffer<Double>()
    private(set) var cpuSystemHistory = SystemStatsRingBuffer<Double>()
    private(set) var memoryHistory = SystemStatsRingBuffer<Double>()
    private(set) var networkDownloadHistory = SystemStatsRingBuffer<Double>()
    private(set) var networkUploadHistory = SystemStatsRingBuffer<Double>()
    private(set) var diskReadHistory = SystemStatsRingBuffer<Double>()
    private(set) var diskWriteHistory = SystemStatsRingBuffer<Double>()
    private(set) var batteryHistory = SystemStatsRingBuffer<Double>()

    private(set) var topCPUProcesses: [RunningProcess] = []
    private(set) var topMemoryProcesses: [RunningProcess] = []
    private(set) var isDetailActive = false

    @ObservationIgnored private var samplingTask: Task<Void, Never>?
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var activeModules: Set<SystemStatsModule> = []
    @ObservationIgnored private var interval: SystemStatsUpdateInterval = .twoSeconds
    @ObservationIgnored private var hasLoadedTopology = false

    @ObservationIgnored private var previousCPUTicks: [SystemStatsCoreTicks]?
    @ObservationIgnored private var previousNetworkCounters: [String: SystemStatsInterfaceCounters]?
    @ObservationIgnored private var previousNetworkTimestamp: ContinuousClock.Instant?
    @ObservationIgnored private var sessionDownloadedBytes: UInt64 = 0
    @ObservationIgnored private var sessionUploadedBytes: UInt64 = 0
    @ObservationIgnored private var previousDiskCounters: SystemStatsDiskCounters?
    @ObservationIgnored private var previousDiskTimestamp: ContinuousClock.Instant?
    @ObservationIgnored private var cachedVolumes: [SystemStatsVolume] = []
    @ObservationIgnored private var lastVolumeScan: ContinuousClock.Instant?
    @ObservationIgnored private var previousProcessCPU: [Int32: UInt64] = [:]
    @ObservationIgnored private var previousProcessTimestamp: UInt64 = 0

    isolated deinit {
        samplingTask?.cancel()
    }

    func configure(
        modules: Set<SystemStatsModule>,
        interval: SystemStatsUpdateInterval,
        detailActive: Bool,
        shouldRun: Bool
    ) {
        let detailChanged = isDetailActive != detailActive
        let intervalChanged = self.interval != interval
        let modulesChanged = activeModules != modules
        isDetailActive = detailActive
        self.interval = interval
        activeModules = modules

        if !detailActive {
            clearDetailCaches()
        }
        dropDisabledModuleState(keeping: modules)

        guard shouldRun, !modules.isEmpty else {
            pauseSampling()
            return
        }

        if samplingTask == nil || intervalChanged || modulesChanged || detailChanged {
            restartSamplingLoop(fastInitialDetail: detailActive && detailChanged)
        }
    }

    func resetNetworkSession() {
        sessionDownloadedBytes = 0
        sessionUploadedBytes = 0
        if let current = network {
            network = SystemStatsNetworkSnapshot(
                downloadBytesPerSec: current.downloadBytesPerSec,
                uploadBytesPerSec: current.uploadBytesPerSec,
                sessionDownloadedBytes: 0,
                sessionUploadedBytes: 0,
                activeInterfaceName: current.activeInterfaceName,
                ipv4: current.ipv4,
                ipv6: current.ipv6,
                wifi: current.wifi)
        }
    }

    /// Complete teardown: cancels sampling and releases every snapshot, history buffer, and cache.
    func stop() {
        pauseSampling()
        isDetailActive = false
        activeModules = []
        hasLoadedTopology = false
        topology = .unknown
        cpu = nil
        memory = nil
        network = nil
        disk = nil
        battery = nil
        cpuHistory.removeAll()
        cpuSystemHistory.removeAll()
        memoryHistory.removeAll()
        networkDownloadHistory.removeAll()
        networkUploadHistory.removeAll()
        diskReadHistory.removeAll()
        diskWriteHistory.removeAll()
        batteryHistory.removeAll()
        previousCPUTicks = nil
        previousNetworkCounters = nil
        previousNetworkTimestamp = nil
        sessionDownloadedBytes = 0
        sessionUploadedBytes = 0
        previousDiskCounters = nil
        previousDiskTimestamp = nil
        clearDetailCaches()
    }

    private func pauseSampling() {
        generation &+= 1
        samplingTask?.cancel()
        samplingTask = nil
    }

    private func clearDetailCaches() {
        topCPUProcesses = []
        topMemoryProcesses = []
        previousProcessCPU = [:]
        previousProcessTimestamp = 0
        cachedVolumes = []
        lastVolumeScan = nil
    }

    private func dropDisabledModuleState(keeping modules: Set<SystemStatsModule>) {
        if !modules.contains(.cpu) {
            cpu = nil
            cpuHistory.removeAll()
            cpuSystemHistory.removeAll()
            previousCPUTicks = nil
            topCPUProcesses = []
        }
        if !modules.contains(.memory) {
            memory = nil
            memoryHistory.removeAll()
            topMemoryProcesses = []
        }
        if !modules.contains(.network) {
            network = nil
            networkDownloadHistory.removeAll()
            networkUploadHistory.removeAll()
            previousNetworkCounters = nil
            previousNetworkTimestamp = nil
            sessionDownloadedBytes = 0
            sessionUploadedBytes = 0
        }
        if !modules.contains(.disk) {
            disk = nil
            diskReadHistory.removeAll()
            diskWriteHistory.removeAll()
            previousDiskCounters = nil
            previousDiskTimestamp = nil
            cachedVolumes = []
            lastVolumeScan = nil
        }
        if !modules.contains(.battery) {
            battery = nil
            batteryHistory.removeAll()
        }
    }

    private func restartSamplingLoop(fastInitialDetail: Bool) {
        pauseSampling()
        let token = generation
        let sleepDuration = Duration.seconds(interval.rawValue)
        samplingTask = Task { [weak self] in
            var pendingFastFollowUp = fastInitialDetail
            while !Task.isCancelled {
                guard let self, self.generation == token else { return }
                await self.performSingleSample(expectedGeneration: token)
                guard !Task.isCancelled, self.generation == token else { return }

                // One quick follow-up when opening the panel gives immediate per-process CPU %.
                let delay: Duration = pendingFastFollowUp ? .milliseconds(650) : sleepDuration
                pendingFastFollowUp = false
                try? await Task.sleep(for: delay)
            }
        }
    }

    private func performSingleSample(expectedGeneration: UInt64) async {
        let modules = activeModules
        let detailActive = isDetailActive
        let needsTopology = !hasLoadedTopology && modules.contains(.cpu)
        let nowInstant = ContinuousClock.now
        let shouldScanVolumes =
            detailActive && modules.contains(.disk)
            && (lastVolumeScan == nil || (nowInstant - lastVolumeScan!) >= .seconds(10))
        let shouldSampleProcesses =
            detailActive && (modules.contains(.cpu) || modules.contains(.memory))

        let request = SampleRequest(
            modules: modules,
            needsTopology: needsTopology,
            detailActive: detailActive,
            scanVolumes: shouldScanVolumes,
            sampleProcesses: shouldSampleProcesses)

        let raw = await Self.readOffMain(request)
        guard !Task.isCancelled, generation == expectedGeneration else { return }
        apply(raw, timestamp: nowInstant)
    }

    private func apply(_ raw: RawBatch, timestamp: ContinuousClock.Instant) {
        if let loadedTopology = raw.topology {
            topology = loadedTopology
            hasLoadedTopology = true
        }

        if let ticks = raw.cpuTicks {
            let snapshot = SystemStatsCPUMath.compute(
                previous: previousCPUTicks,
                current: ticks,
                topology: topology,
                loadAverage: raw.loadAverage ?? .zero,
                uptimeSeconds: raw.uptimeSeconds ?? 0,
                includePerCore: isDetailActive)
            previousCPUTicks = ticks
            cpu = snapshot
            cpuHistory.append(snapshot.totalPercent)
            cpuSystemHistory.append(snapshot.systemPercent)
        }

        if let rawMemory = raw.memory {
            let snapshot = SystemStatsMemoryMath.compute(rawMemory)
            memory = snapshot
            memoryHistory.append(snapshot.usedPercent)
        }

        if let interfaces = raw.networkInterfaces {
            let elapsed = previousNetworkTimestamp.map { durationSeconds(timestamp - $0) } ?? 0
            let result = SystemStatsNetworkMath.compute(
                previous: previousNetworkCounters,
                current: interfaces,
                elapsedSeconds: elapsed,
                sessionDownloaded: sessionDownloadedBytes,
                sessionUploaded: sessionUploadedBytes,
                wifi: raw.wifi)
            previousNetworkCounters = Dictionary(
                uniqueKeysWithValues: interfaces.map { ($0.name, $0) })
            previousNetworkTimestamp = timestamp
            sessionDownloadedBytes = result.sessionDownloaded
            sessionUploadedBytes = result.sessionUploaded
            network = result.snapshot
            networkDownloadHistory.append(result.snapshot.downloadBytesPerSec)
            networkUploadHistory.append(result.snapshot.uploadBytesPerSec)
        }

        if let diskCounters = raw.diskCounters {
            if let scannedVolumes = raw.volumes {
                cachedVolumes = scannedVolumes
                lastVolumeScan = timestamp
            }
            let elapsed = previousDiskTimestamp.map { durationSeconds(timestamp - $0) } ?? 0
            let snapshot = SystemStatsDiskMath.compute(
                previous: previousDiskCounters,
                current: diskCounters,
                elapsedSeconds: elapsed,
                volumes: isDetailActive ? cachedVolumes : [])
            previousDiskCounters = diskCounters
            previousDiskTimestamp = timestamp
            disk = snapshot
            diskReadHistory.append(snapshot.readBytesPerSec)
            diskWriteHistory.append(snapshot.writeBytesPerSec)
        }

        if let rawBattery = raw.battery {
            let snapshot = SystemStatsBatteryMath.compute(rawBattery)
            battery = snapshot
            batteryHistory.append(Double(snapshot.chargePercent))
        }

        if isDetailActive, let processSamples = raw.processes {
            applyProcesses(processSamples, sampledAtNanoseconds: raw.processTimestamp)
        }
    }

    private func applyProcesses(_ samples: [ProcessSample], sampledAtNanoseconds now: UInt64) {
        let elapsed = previousProcessTimestamp > 0 && now >= previousProcessTimestamp
            ? now - previousProcessTimestamp : 0
        var appNames: [Int32: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let name = app.localizedName, !name.isEmpty {
                appNames[app.processIdentifier] = name
            }
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let rows = ProcessRanking.rows(
            samples: samples,
            previousCPU: previousProcessCPU,
            elapsed: elapsed,
            appNames: appNames,
            ownPID: ownPID)

        var nextCPU: [Int32: UInt64] = [:]
        nextCPU.reserveCapacity(samples.count)
        for sample in samples {
            if let cpuTime = sample.cpuTime { nextCPU[sample.pid] = cpuTime }
        }
        previousProcessCPU = nextCPU
        previousProcessTimestamp = now

        if activeModules.contains(.cpu) {
            topCPUProcesses = Array(
                ProcessRanking.ranked(rows, query: "", sort: .cpu)
                    .filter { ($0.cpuPercent ?? 0) > 0.05 }
                    .prefix(5))
        }
        if activeModules.contains(.memory) {
            topMemoryProcesses = Array(
                ProcessRanking.ranked(rows, query: "", sort: .memory)
                    .filter { ($0.memory ?? 0) > 0 }
                    .prefix(5))
        }
    }

    private func durationSeconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }

    private struct SampleRequest: Sendable {
        let modules: Set<SystemStatsModule>
        let needsTopology: Bool
        let detailActive: Bool
        let scanVolumes: Bool
        let sampleProcesses: Bool
    }

    private struct RawBatch: Sendable {
        var topology: SystemStatsCPUTopology?
        var cpuTicks: [SystemStatsCoreTicks]?
        var loadAverage: SystemStatsLoadAverage?
        var uptimeSeconds: TimeInterval?
        var memory: SystemStatsRawMemory?
        var networkInterfaces: [SystemStatsInterfaceCounters]?
        var wifi: SystemStatsWiFiInfo?
        var diskCounters: SystemStatsDiskCounters?
        var volumes: [SystemStatsVolume]?
        var battery: SystemStatsRawBattery?
        var processes: [ProcessSample]?
        var processTimestamp: UInt64 = 0
    }

    @concurrent
    private static func readOffMain(_ request: SampleRequest) async -> RawBatch {
        var batch = RawBatch()
        if request.needsTopology {
            batch.topology = SystemStatsCPUReader.readTopology()
        }
        if request.modules.contains(.cpu) {
            batch.cpuTicks = SystemStatsCPUReader.readCoreTicks()
            if request.detailActive {
                batch.loadAverage = SystemStatsCPUReader.readLoadAverage()
                batch.uptimeSeconds = SystemStatsCPUReader.readUptimeSeconds()
            }
        }
        if request.modules.contains(.memory) {
            batch.memory = SystemStatsMemoryReader.read()
        }
        if request.modules.contains(.network) {
            batch.networkInterfaces = SystemStatsNetworkReader.readInterfaces()
            if request.detailActive {
                batch.wifi = SystemStatsNetworkReader.readWiFiInfo()
            }
        }
        if request.modules.contains(.disk) {
            batch.diskCounters = SystemStatsDiskReader.readCounters()
            if request.scanVolumes {
                batch.volumes = SystemStatsDiskReader.readVolumes()
            }
        }
        if request.modules.contains(.battery) {
            batch.battery = SystemStatsBatteryReader.read()
        }
        if request.sampleProcesses {
            batch.processTimestamp = DispatchTime.now().uptimeNanoseconds
            batch.processes = ProcessScanner.sample()
        }
        return batch
    }
}
