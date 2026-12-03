import Foundation

@main
struct SystemStatsTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        func approx(_ lhs: Double, _ rhs: Double, tolerance: Double = 0.01) -> Bool {
            abs(lhs - rhs) <= tolerance
        }

        // MARK: - Ring Buffer

        var ring = SystemStatsRingBuffer<Double>(capacity: 4)
        check("ring buffer starts empty", ring.isEmpty && ring.count == 0 && ring.latest == nil)
        ring.append(10)
        ring.append(20)
        check("ring buffer stores values before full", ring.values == [10, 20] && ring.latest == 20)
        ring.append(30)
        ring.append(40)
        check("ring buffer hits exact capacity", ring.count == 4 && ring.values == [10, 20, 30, 40])
        ring.append(50)
        ring.append(60)
        check(
            "ring buffer overwrites oldest in chronological order",
            ring.count == 4 && ring.values == [30, 40, 50, 60] && ring.latest == 60)
        check("ring buffer peak respects values and floor", ring.peakValue(minimumFloor: 10) == 60)
        ring.removeAll()
        check("ring buffer removeAll clears completely", ring.isEmpty && ring.count == 0 && ring.values.isEmpty)
        check("ring buffer peak uses floor when empty", ring.peakValue(minimumFloor: 100) == 100)

        var ring60 = SystemStatsRingBuffer<Double>(capacity: 60)
        for index in 0..<250 { ring60.append(Double(index)) }
        check(
            "60-sample ring buffer stays bounded at 60 samples",
            ring60.count == 60 && ring60.values.first == 190 && ring60.values.last == 249)

        // MARK: - Sensor Configuration

        let defaultSensors = SystemStatsConfiguration.defaultSensors
        check("default sensors cover every module", defaultSensors.count == SystemStatsModule.allCases.count)
        let partial = [
            SystemStatsSensorConfig(module: .network, isEnabled: true, style: .sparkline),
            SystemStatsSensorConfig(module: .network, isEnabled: false, style: .bar),
            SystemStatsSensorConfig(module: .cpu, isEnabled: true, style: nil)
        ]
        let sanitized = SystemStatsConfiguration.sanitize(partial)
        check(
            "sanitize deduplicates and appends missing modules disabled",
            sanitized.count == SystemStatsModule.allCases.count
                && sanitized[0].module == .network && sanitized[0].isEnabled
                && sanitized[1].module == .cpu && sanitized[1].isEnabled
                && sanitized[2].isEnabled == false)
        check(
            "effectiveStyle honors per-sensor override and falls back to default",
            SystemStatsConfiguration.effectiveStyle(for: .network, in: sanitized, defaultStyle: .combined)
                == .sparkline
                && SystemStatsConfiguration.effectiveStyle(for: .cpu, in: sanitized, defaultStyle: .combined)
                == .combined)
        let moved = SystemStatsConfiguration.move(sanitized, module: .cpu, offset: -1)
        check(
            "move reorders sensor upward",
            moved[0].module == .cpu && moved[1].module == .network)
        let outOfBounds = SystemStatsConfiguration.move(moved, module: .cpu, offset: -1)
        check("move ignores out-of-bounds shift", outOfBounds == moved)

        // MARK: - CPU Delta Math & Topology

        let topology = SystemStatsCPUTopology(
            brand: "Apple M5 Pro",
            physicalCores: 4,
            logicalCores: 4,
            perfLevels: [
                SystemStatsPerfLevel(name: "Super", coreCount: 2),
                SystemStatsPerfLevel(name: "Performance", coreCount: 2)
            ])
        check(
            "topology maps lower perf level cores first",
            topology.clusterName(forCoreIndex: 0) == "Performance"
                && topology.clusterName(forCoreIndex: 1) == "Performance"
                && topology.clusterName(forCoreIndex: 2) == "Super"
                && topology.clusterName(forCoreIndex: 3) == "Super")

        let prevTicks = [
            SystemStatsCoreTicks(user: 100, system: 50, nice: 0, idle: 1000),
            SystemStatsCoreTicks(user: 200, system: 100, nice: 0, idle: 1000),
            SystemStatsCoreTicks(user: UInt32.max - 10, system: 0, nice: 0, idle: 1000),
            SystemStatsCoreTicks(user: 0, system: 0, nice: 0, idle: 1000)
        ]
        let currTicks = [
            SystemStatsCoreTicks(user: 150, system: 75, nice: 0, idle: 1025),
            SystemStatsCoreTicks(user: 250, system: 125, nice: 0, idle: 1025),
            SystemStatsCoreTicks(user: 40, system: 25, nice: 0, idle: 1024),
            SystemStatsCoreTicks(user: 50, system: 25, nice: 0, idle: 1025)
        ]
        let cpuDetail = SystemStatsCPUMath.compute(
            previous: prevTicks,
            current: currTicks,
            topology: topology,
            loadAverage: SystemStatsLoadAverage(one: 2.5, five: 1.8, fifteen: 1.2),
            uptimeSeconds: 90_060,
            includePerCore: true)
        check(
            "CPU delta math handles user/system split and UInt32 wraparound",
            approx(cpuDetail.userPercent, 50.0, tolerance: 0.5)
                && approx(cpuDetail.systemPercent, 25.0, tolerance: 0.5)
                && approx(cpuDetail.totalPercent, 75.0, tolerance: 0.5)
                && approx(cpuDetail.idlePercent, 25.0, tolerance: 0.5))
        check(
            "CPU per-core detail builds cluster summaries",
            cpuDetail.cores.count == 4 && cpuDetail.clusters.count == 2)
        let cpuBackground = SystemStatsCPUMath.compute(
            previous: prevTicks,
            current: currTicks,
            topology: topology,
            loadAverage: .zero,
            uptimeSeconds: 10,
            includePerCore: false)
        check(
            "CPU background tick skips per-core allocation when detail is closed",
            cpuBackground.cores.isEmpty && cpuBackground.clusters.isEmpty
                && approx(cpuBackground.totalPercent, 75.0, tolerance: 0.5))
        let cpuFirst = SystemStatsCPUMath.compute(
            previous: nil, current: currTicks, topology: topology, loadAverage: .zero,
            uptimeSeconds: 10, includePerCore: true)
        check("CPU first sample without previous reports 0% cleanly", cpuFirst.totalPercent == 0)

        // MARK: - Memory Breakdown & Pressure

        let gib: UInt64 = 1024 * 1024 * 1024
        let pageSize: UInt64 = 16_384
        let pagesPerGiB = gib / pageSize
        let rawMem = SystemStatsRawMemory(
            totalBytes: 32 * gib,
            pageSize: pageSize,
            activePages: 10 * pagesPerGiB,
            inactivePages: 4 * pagesPerGiB,
            wiredPages: 4 * pagesPerGiB,
            compressedPages: 2 * pagesPerGiB,
            speculativePages: 0,
            purgeablePages: 1 * pagesPerGiB,
            externalPages: 5 * pagesPerGiB,
            internalPages: 11 * pagesPerGiB,
            swapTotalBytes: 4 * gib,
            swapUsedBytes: 1 * gib,
            pressureLevelRaw: 2)
        let mem = SystemStatsMemoryMath.compute(rawMem)
        check("memory app bytes subtracts purgeable from internal", mem.appBytes == 10 * gib)
        check("memory wired bytes computed accurately", mem.wiredBytes == 4 * gib)
        check("memory compressed bytes computed accurately", mem.compressedBytes == 2 * gib)
        check("memory cached bytes sums external + purgeable", mem.cachedBytes == 6 * gib)
        check("memory used equals app + wired + compressed", mem.usedBytes == 16 * gib)
        check("memory free equals total - used", mem.freeBytes == 16 * gib)
        check("memory usedPercent is 50%", approx(mem.usedPercent, 50.0))
        check("memory pressure level 2 maps to warning", mem.pressure == .warning)
        check("memory pressure level 4 maps to critical", SystemStatsMemoryPressure(kernelLevel: 4) == .critical)
        check("memory pressure level 1 maps to normal", SystemStatsMemoryPressure(kernelLevel: 1) == .normal)

        // MARK: - Network Throughput & Wraparound

        check(
            "network filters out virtual VPN/loopback interfaces",
            SystemStatsNetworkMath.isPhysicalInterface("en0")
                && SystemStatsNetworkMath.isPhysicalInterface("en5")
                && !SystemStatsNetworkMath.isPhysicalInterface("utun3")
                && !SystemStatsNetworkMath.isPhysicalInterface("lo0")
                && !SystemStatsNetworkMath.isPhysicalInterface("awdl0"))
        check(
            "network 32-bit delta handles wraparound across UInt32.max",
            SystemStatsNetworkMath.delta32(previous: UInt32.max - 99, current: 500) == 600)

        let prevNet: [String: SystemStatsInterfaceCounters] = [
            "en0": SystemStatsInterfaceCounters(
                name: "en0", bytesIn: UInt32.max - 1023, bytesOut: 1000,
                isUp: true, isRunning: true, isLoopback: false, ipv4: "192.168.1.42", ipv6: "fe80::1"),
            "utun0": SystemStatsInterfaceCounters(
                name: "utun0", bytesIn: 0, bytesOut: 0,
                isUp: true, isRunning: true, isLoopback: false, ipv4: "10.0.0.2", ipv6: nil)
        ]
        let currNet = [
            SystemStatsInterfaceCounters(
                name: "en0", bytesIn: 1024, bytesOut: 2024,
                isUp: true, isRunning: true, isLoopback: false, ipv4: "192.168.1.42", ipv6: "fe80::1"),
            SystemStatsInterfaceCounters(
                name: "utun0", bytesIn: 999_999, bytesOut: 999_999,
                isUp: true, isRunning: true, isLoopback: false, ipv4: "10.0.0.2", ipv6: nil)
        ]
        let wifi = SystemStatsWiFiInfo(
            interfaceName: "en0", rssi: -54, noise: -92, transmitRateMbps: 1200, channel: 149)
        let netResult = SystemStatsNetworkMath.compute(
            previous: prevNet, current: currNet, elapsedSeconds: 2.0,
            sessionDownloaded: 500, sessionUploaded: 100, wifi: wifi)
        check(
            "network computes rate without VPN double-counting",
            approx(netResult.snapshot.downloadBytesPerSec, 1024.0)
                && approx(netResult.snapshot.uploadBytesPerSec, 512.0))
        check(
            "network accumulates session totals",
            netResult.sessionDownloaded == 2548 && netResult.sessionUploaded == 1124)
        check(
            "network picks primary interface and matching Wi-Fi metadata",
            netResult.snapshot.activeInterfaceName == "en0"
                && netResult.snapshot.ipv4 == "192.168.1.42"
                && netResult.snapshot.wifi?.rssi == -54)

        // MARK: - Disk Throughput & Volume Filtering

        let prevDisk = SystemStatsDiskCounters(
            bytesRead: 1_000_000, bytesWritten: 500_000, operationsRead: 10, operationsWritten: 5)
        let currDisk = SystemStatsDiskCounters(
            bytesRead: 3_000_000, bytesWritten: 1_500_000, operationsRead: 20, operationsWritten: 15)
        let volumes = SystemStatsDiskMath.filterVolumes([
            SystemStatsVolume(
                id: "/System/Volumes/VM", name: "VM", totalBytes: 500 * gib, availableBytes: 200 * gib,
                isInternal: true, isReadOnly: false),
            SystemStatsVolume(
                id: "/Volumes/External", name: "External", totalBytes: 1000 * gib, availableBytes: 250 * gib,
                isInternal: false, isReadOnly: false),
            SystemStatsVolume(
                id: "/", name: "Macintosh HD", totalBytes: 500 * gib, availableBytes: 100 * gib,
                isInternal: true, isReadOnly: false)
        ])
        let diskSnap = SystemStatsDiskMath.compute(
            previous: prevDisk, current: currDisk, elapsedSeconds: 2.0, volumes: volumes)
        check(
            "disk throughput calculates read/write bytes per second",
            approx(diskSnap.readBytesPerSec, 1_000_000) && approx(diskSnap.writeBytesPerSec, 500_000))
        check(
            "disk volume filter removes /System/Volumes and sorts root first",
            diskSnap.volumes.count == 2
                && diskSnap.volumes[0].id == "/"
                && approx(diskSnap.volumes[0].usedPercent, 80.0)
                && diskSnap.volumes[1].name == "External")

        // MARK: - Battery & Power

        let chargingBattery = SystemStatsBatteryMath.compute(
            SystemStatsRawBattery(
                hasBattery: true,
                currentCapacityPercent: 74,
                isCharging: true,
                isFullyCharged: false,
                externalConnected: true,
                voltageMillivolts: 12_654,
                amperageMilliamps: 5_863,
                cycleCount: 140,
                nominalMaxCapacity: 8_445,
                designCapacity: 8_579,
                timeRemainingMinutes: 51,
                temperatureRaw: 30_415,
                adapterWatts: 140,
                adapterName: "140W USB-C Power Adapter",
                thermalState: .nominal))
        check("battery state is charging", chargingBattery.powerState == .charging)
        check(
            "battery wattage computes V * A correctly",
            chargingBattery.watts.map { approx($0, 74.19, tolerance: 0.05) } ?? false)
        check(
            "battery health percentage computes nominal/design",
            chargingBattery.healthPercent.map { approx($0, 98.44, tolerance: 0.05) } ?? false)
        check(
            "battery centi-Kelvin temperature converts to Celsius",
            chargingBattery.temperatureCelsius.map { approx($0, 31.0, tolerance: 0.05) } ?? false)
        check(
            "battery centi-Celsius temperature converts cleanly",
            SystemStatsBatteryMath.convertTemperature(3125).map { approx($0, 31.25) } ?? false)

        let dischargingBattery = SystemStatsBatteryMath.compute(
            SystemStatsRawBattery(
                hasBattery: true,
                currentCapacityPercent: 60,
                isCharging: false,
                isFullyCharged: false,
                externalConnected: false,
                voltageMillivolts: 11_500,
                amperageMilliamps: -1_200,
                cycleCount: 140,
                nominalMaxCapacity: 8_445,
                designCapacity: 8_579,
                timeRemainingMinutes: 65_535,
                temperatureRaw: nil,
                adapterWatts: nil,
                adapterName: nil,
                thermalState: .fair))
        check(
            "discharging battery yields negative wattage and drops 65535 sentinel",
            dischargingBattery.powerState == .discharging
                && (dischargingBattery.watts.map { approx($0, -13.8, tolerance: 0.05) } ?? false)
                && dischargingBattery.timeRemainingMinutes == nil)

        let desktop = SystemStatsBatteryMath.compute(
            SystemStatsRawBattery(
                hasBattery: false, currentCapacityPercent: 0, isCharging: false, isFullyCharged: false,
                externalConnected: true, voltageMillivolts: nil, amperageMilliamps: nil,
                cycleCount: nil, nominalMaxCapacity: nil, designCapacity: nil,
                timeRemainingMinutes: nil, temperatureRaw: nil, adapterWatts: nil, adapterName: nil,
                thermalState: .nominal))
        check("desktop Mac without battery reports desktopAC cleanly", !desktop.hasBattery && desktop.powerState == .desktopAC)

        // MARK: - Formatting

        let enUS = Locale(identifier: "en_US")
        check("formats whole percent", SystemStatsFormatting.wholePercent(42.6) == "43%")
        check("formats bytes/sec rate", SystemStatsFormatting.rate(512, locale: enUS) == "512 B/s")
        check("formats KB/sec rate", SystemStatsFormatting.rate(2048, locale: enUS) == "2.0 KB/s")
        check("formats MB/sec rate", SystemStatsFormatting.rate(12.5 * 1024 * 1024, locale: enUS) == "12.5 MB/s")
        check("formats menu bar compact rate", SystemStatsFormatting.menuBarRate(12.4 * 1024 * 1024) == "12.4M")
        check("formats uptime with days", SystemStatsFormatting.uptime(90_060) == "1d 1h 1m")
        check("formats time remaining", SystemStatsFormatting.timeRemaining(135) == "2h 15m")
        check(
            "formats positive and negative watts",
            SystemStatsFormatting.watts(74.2) == "+74.2 W"
                && SystemStatsFormatting.watts(-13.8) == "−13.8 W")

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
