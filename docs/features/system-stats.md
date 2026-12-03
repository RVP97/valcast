# System Stats

Native macOS menu-bar system monitors and a floating Liquid Glass dashboard for CPU, memory,
network, disk, and battery/power telemetry. Code lives in `Tinycast/Features/SystemStats/`.

## Invariants

- **Off by default, zero overhead when disabled.** `systemStatsEnabled` defaults to `false` and is
  excluded from `settings.json` and backups as a local opt-in switch. While off, Tinycast runs zero
  timers, creates zero `NSStatusItem`s, performs zero Mach/IOKit/sysctl/network/libproc reads, and
  hides its launcher commands (`Show System Stats`, `Toggle System Stats Menu Bar`). Disabling the
  feature or quitting performs complete teardown: cancels the sampling task, removes all status
  items, closes the panel, and clears every ring buffer and cached counter.
- **Sample only what is visible and needed.** Background sampling polls only the sensors the user
  enabled. Expensive detail reads — per-core CPU allocation, load averages, uptime, Wi-Fi link
  metadata, mounted disk volume scans, and libproc top CPU/memory process lists — run only while the
  floating stats panel is open and are dropped immediately on close. When menu bar monitors are
  hidden and the panel is closed, zero sampling loop runs.
- **Bounded O(1) history.** Every graph series lives in a fixed-capacity 60-sample
  `SystemStatsRingBuffer`; memory use stays constant over any uptime.
- **Public macOS APIs only.** CPU uses `host_processor_info` (`PROCESSOR_CPU_LOAD_INFO`, with
  `vm_deallocate`), `sysctlbyname` perf-level topology, `getloadavg`, and `kern.boottime`; memory
  uses `host_statistics64` (`HOST_VM_INFO64`), `vm.swapusage`, and
  `kern.memorystatus_vm_pressure_level`; network uses `getifaddrs` (`AF_LINK` + `AF_INET`/`AF_INET6`)
  and `CoreWLAN` radio metrics (RSSI/noise/rate/channel only, never SSID or Location); disk uses
  IOKit `IOBlockStorageDriver` statistics and `FileManager.mountedVolumeURLs`; battery uses IOKit
  `AppleSmartBattery` registry properties and `ProcessInfo.processInfo.thermalState`; top processes
  reuse `ProcessScanner` (libproc). No private SMC/AppleSMC SPI is used.
- **Pure `Model/` layer.** `SystemStatsModule`, `SystemStatsRingBuffer`, `SystemStatsCPUMath`,
  `SystemStatsMemoryMath`, `SystemStatsNetworkMath`, `SystemStatsDiskMath`,
  `SystemStatsBatteryMath`, and `SystemStatsFormatting` import only `Foundation`;
  `Tests/SystemStatsTests.swift` compiles them verbatim.

## Menu bar monitors

`SystemStatsMenuBarController` renders crisp Retina widgets via `SystemStatsMenuBarGlyph` in four
configurable styles: **Graph** (sparkline), **Bar**, **Text** (tabular-digit stacked readouts), and
**Combined** (graph/bar + readout). Sensors can be individually enabled, reordered, given per-sensor
style overrides, or merged into a single compact menu bar item (**Combine into one item**).
Right-clicking any status item opens a quick context menu for update interval (`1s / 2s / 3s / 5s`),
combined mode, Processes, hiding the menu bar monitors, and Settings.

## Floating Stats Panel

Clicking any menu bar stat item or running **Show System Stats** opens `SystemStatsPanelController`,
a borderless non-activating Liquid Glass `NSPanel` displaying live 60-sample SwiftUI `Canvas` graphs
and detailed breakdowns for every enabled sensor, quick module filter pills, one-click IP copy,
session traffic reset, and a direct jump to Tinycast's **Search Processes** screen. Dismissing the
panel clears detail-only caches immediately and releases its hosting view once the fade-out ends.

Motion: the panel fades in (`Theme.Duration.enter`) and out (`exit`) like a menu, never moving its
frame; `isVisible` turns false the moment a hide starts, so a click during the fade reopens it. Live
readings ease toward each new sample through `systemStatsTween` (0.35 s, inside the shortest 1 s
interval, off under Reduce Motion) on the summary rings, core bars, memory bar and volume bars only;
the graphs and text redraw without animation, so a tick never restarts a spring or re-lays out a
list. Changing numbers use `monospacedDigit()`. Plain buttons use the shared `PressableButtonStyle`.
`SystemStatsMenuBarController` only reassigns a status item's `length` when the width changes.

## Settings & persistence

The **System Stats** tab (`SettingsTab.systemStats`) owns the master switch, menu bar visibility,
combined mode, global menu bar style, update interval, sensor toggles/order/per-sensor style
overrides, and its two commands (`Show System Stats`, `Toggle System Stats Menu Bar`). All
preferences except `systemStatsEnabled` travel in `settings.json` (`systemStats.*`) and iCloud Sync;
`systemStatsEnabled` stays local to this Mac.
