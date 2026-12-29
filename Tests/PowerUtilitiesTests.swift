import Foundation

@main
@MainActor
struct PowerUtilitiesTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        testLocalServers()
        testDevCacheCatalog()
        testShortcutCheatSheet()
        testBatteryHealthAndGuard()
        testMediaOptimization()
        testSelectionBarPolicy()
        testWindowDimmerPolicy()
        testVolumesFilter()
        testDisplayModeCatalog()
        print("PowerUtilitiesTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testLocalServers() {
        let s1 = ListeningPortSample(
            port: 5173,
            sample: ProcessSample(pid: 100, name: "vite", path: "/usr/bin/vite", cpuTime: nil, memory: 100))
        let s2 = ListeningPortSample(
            port: 3000,
            sample: ProcessSample(pid: 200, name: "node", path: "/usr/bin/node", cpuTime: nil, memory: 200))
        let dup = ListeningPortSample(
            port: 3000,
            sample: ProcessSample(pid: 200, name: "node", path: "/usr/bin/node", cpuTime: nil, memory: 200))

        let entries = LocalServerRanking.entries(samples: [s1, s2, dup], appNames: [:], ownPID: 999)
        expect(entries.count == 2, "deduplicates identical pid:port pairs")
        expect(entries.map(\.port) == [3000, 5173], "sorts ascending by port")
        expect(entries[0].urlString == "http://localhost:3000", "builds localhost URL")
        expect(LocalServerRanking.filtered(entries, query: ":3000").count == 1, "filters by :port")
        expect(LocalServerRanking.filtered(entries, query: "vite").count == 1, "filters by name")
    }

    static func testDevCacheCatalog() {
        let targets = DevCacheCatalog.targets()
        expect(targets.count >= 10, "catalog lists standard dev caches")
        let entries = [
            DevCacheEntry(target: targets[0], path: "/a", sizeBytes: 100),
            DevCacheEntry(target: targets[1], path: "/b", sizeBytes: 500)
        ]
        let sorted = DevCacheCatalog.filtered(entries, query: "")
        expect(sorted.map(\.sizeBytes) == [500, 100], "sorts largest caches first")
        expect(DevCacheCatalog.totalBytes(of: entries) == 600, "sums total reclaimable bytes")
    }

    static func testShortcutCheatSheet() {
        let cmdN = MenuSearchShortcut.commandEquivalent(character: "n", modifiers: 0)
        let cmdW = MenuSearchShortcut.commandEquivalent(character: "w", modifiers: 0)
        let tree = [
            MenuTreeNode(title: "Apple", children: [
                MenuTreeNode(title: "Quit", shortcut: cmdW)
            ]),
            MenuTreeNode(title: "File", children: [
                MenuTreeNode(title: "  New Window  ", shortcut: cmdN),
                MenuTreeNode(title: "No Shortcut", shortcut: nil),
                MenuTreeNode(title: "Disabled", isEnabled: false, shortcut: cmdW),
                MenuTreeNode(title: "Close", shortcut: cmdW)
            ])
        ]
        let groups = ShortcutCheatSheet.build(from: tree)
        expect(groups.count == 1 && groups[0].menuTitle == "File", "skips Apple menu and keeps File")
        expect(groups[0].entries.count == 2, "keeps only enabled shortcut items")
        expect(
            groups[0].entries[0].title == "New Window"
                && groups[0].entries[0].rawTitle == "  New Window  ",
            "preserves raw AX title while displaying trimmed title")
        expect(ShortcutCheatSheet.filter(groups, query: "New")[0].entries.count == 1, "filters by title")
    }

    static func testBatteryHealthAndGuard() {
        let raw = SystemStatsRawBattery(
            hasBattery: true, currentCapacityPercent: 80, isCharging: true, isFullyCharged: false,
            externalConnected: true, voltageMillivolts: 12_000, amperageMilliamps: 2_000,
            cycleCount: 140, nominalMaxCapacity: 4_500, designCapacity: 5_000,
            timeRemainingMinutes: 45, temperatureRaw: 3020, adapterWatts: 67, adapterName: "USB-C",
            thermalState: .nominal)
        let snap = SystemStatsBatteryMath.compute(raw)
        let report = BatteryHealthReport(
            snapshot: snap, nominalMaxCapacity: raw.nominalMaxCapacity,
            designCapacity: raw.designCapacity)
        expect(report.condition == .good, "90% health is Good")
        expect(report.formattedCapacityDetail == "4500 / 5000 mAh", "formats mAh detail")

        let first = BatteryChargeGuardPolicy.evaluate(
            snapshot: snap, target: .eighty, alreadyNotified: false)
        expect(first.shouldNotify && first.nextNotified, "notifies once on crossing 80%")
        let repeatCheck = BatteryChargeGuardPolicy.evaluate(
            snapshot: snap, target: .eighty, alreadyNotified: true)
        expect(!repeatCheck.shouldNotify && repeatCheck.nextNotified, "does not spam repeat alerts")

        let pausedRaw = SystemStatsRawBattery(
            hasBattery: true, currentCapacityPercent: 80, isCharging: false, isFullyCharged: false,
            externalConnected: true, voltageMillivolts: 12_000, amperageMilliamps: 0,
            cycleCount: 140, nominalMaxCapacity: 4_500, designCapacity: 5_000,
            timeRemainingMinutes: nil, temperatureRaw: 3000, adapterWatts: 67, adapterName: "USB-C",
            thermalState: .nominal)
        let pausedSnap = SystemStatsBatteryMath.compute(pausedRaw)
        let paused = BatteryChargeGuardPolicy.evaluate(
            snapshot: pausedSnap, target: .eighty, alreadyNotified: true)
        expect(!paused.shouldNotify && paused.nextNotified, "does not reset when charging pauses on AC")

        let unpluggedRaw = SystemStatsRawBattery(
            hasBattery: true, currentCapacityPercent: 79, isCharging: false, isFullyCharged: false,
            externalConnected: false, voltageMillivolts: 11_800, amperageMilliamps: -1_000,
            cycleCount: 140, nominalMaxCapacity: 4_500, designCapacity: 5_000,
            timeRemainingMinutes: 240, temperatureRaw: 3000, adapterWatts: nil, adapterName: nil,
            thermalState: .nominal)
        let unplugged = BatteryChargeGuardPolicy.evaluate(
            snapshot: SystemStatsBatteryMath.compute(unpluggedRaw), target: .eighty,
            alreadyNotified: true)
        expect(!unplugged.shouldNotify && !unplugged.nextNotified, "resets once unplugged")
    }

    static func testMediaOptimization() {
        expect(!MediaOptimizationPolicy.shouldAttempt(byteCount: 10_000), "skips tiny images")
        expect(MediaOptimizationPolicy.shouldAttempt(byteCount: 100_000), "attempts large images")

        let good = MediaOptimizationOutcome(
            originalBytes: 1_000_000, optimizedBytes: 200_000, formatName: "JPEG")
        expect(good.savedPercent == 80 && good.isWorthKeeping, "80% savings is kept")

        let marginal = MediaOptimizationOutcome(
            originalBytes: 100_000, optimizedBytes: 96_000, formatName: "PNG")
        expect(!marginal.isWorthKeeping, "4% savings is skipped")
    }

    static func testSelectionBarPolicy() {
        let short = SelectionBarPolicy.evaluate(
            rawText: "serendipity", sourceBundleID: "com.apple.Safari",
            ownBundleID: "com.rovapin.valcast", isSecureField: false, quickActionsEnabled: true)
        expect(short?.actions.contains(.define) == true, "short term offers Define")
        expect(short?.actions.contains(.translate) == true, "offers Translate")

        let url = SelectionBarPolicy.evaluate(
            rawText: "https://valcast.vallepinto.com", sourceBundleID: "com.apple.Safari",
            ownBundleID: "com.rovapin.valcast", isSecureField: false, quickActionsEnabled: true)
        expect(url?.actions.contains(.openURL) == true, "URL offers Open URL")

        let secure = SelectionBarPolicy.evaluate(
            rawText: "secret123", sourceBundleID: "com.apple.Safari",
            ownBundleID: "com.rovapin.valcast", isSecureField: true, quickActionsEnabled: true)
        expect(secure == nil, "never shows on secure password fields")

        let own = SelectionBarPolicy.evaluate(
            rawText: "hello", sourceBundleID: "com.rovapin.valcast",
            ownBundleID: "com.rovapin.valcast", isSecureField: false, quickActionsEnabled: true)
        expect(own == nil, "never shows over Valcast itself")
    }

    static func testWindowDimmerPolicy() {
        expect(WindowDimmerPolicy.clamp(0.01) == WindowDimmerPolicy.minOpacity, "clamps low")
        expect(WindowDimmerPolicy.clamp(0.99) == WindowDimmerPolicy.maxOpacity, "clamps high")
        expect(WindowDimmerPolicy.stepped(from: 0.38, delta: 1) == 0.46, "steps up by 0.08")
        expect(
            !WindowDimmerPolicy.shouldDimBehind(
                bundleID: "com.apple.dock", ownBundleID: "com.rovapin.valcast"),
            "skips Dock")
    }

    static func testVolumesFilter() {
        let internalDisk = MountedVolume(
            id: "/System", name: "Macintosh HD", path: "/System", capacityBytes: 1_000,
            availableBytes: 500, isEjectable: false, isRemovable: false, isInternal: true)
        let usb = MountedVolume(
            id: "/Volumes/Backup", name: "Backup SSD", path: "/Volumes/Backup",
            capacityBytes: 2_000_000_000, availableBytes: 500_000_000, isEjectable: true,
            isRemovable: true, isInternal: false)
        let list = MountedVolumeFilter.ejectable([internalDisk, usb], query: "")
        expect(list.map(\.name) == ["Backup SSD"], "filters to external/ejectable volumes")
    }

    static func testDisplayModeCatalog() {
        let m1 = DisplayModeOption(
            displayID: 1, modeID: 10, displayName: "Built-in", width: 1728, height: 1117,
            pixelWidth: 3456, pixelHeight: 2234, refreshRate: 60, isCurrent: false)
        let m2 = DisplayModeOption(
            displayID: 1, modeID: 11, displayName: "Built-in", width: 1728, height: 1117,
            pixelWidth: 3456, pixelHeight: 2234, refreshRate: 120, isCurrent: true)
        let m3 = DisplayModeOption(
            displayID: 1, modeID: 12, displayName: "Built-in", width: 1496, height: 967,
            pixelWidth: 2992, pixelHeight: 1934, refreshRate: 120, isCurrent: false)
        let deduped = DisplayModeCatalog.deduplicated([m1, m2, m3])
        expect(deduped.count == 2, "deduplicates same resolution keeping current/highest Hz")
        expect(deduped[0].modeID == 11 && deduped[0].isCurrent, "prefers current mode by modeID")
    }
}
