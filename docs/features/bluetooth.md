# Bluetooth

One-click Bluetooth device connection management, AirPods/Beats and peripheral battery monitoring,
ToothFairy-style pinned menu bar icons, an AirBuddy-style unified Battery Overview menu bar panel,
connection HUDs, low-battery alerts, per-favorite global hotkeys, and a searchable palette screen.

## Invariants

- **Zero-cost opt-in.** `AppSettings.bluetoothEnabled` defaults to `false`. While disabled,
  `BluetoothCoordinator` registers no `IOBluetooth` connect/disconnect notifications, creates no
  `NSStatusItem`s, runs no battery polling tasks, keeps its five launcher commands hidden from
  `AppIndex`, and skips teardown allocation at app quit. Toggling off immediately unregisters all
  listeners, removes every status item, closes the overview panel, cancels in-flight tasks, and
  clears cached device state.
- **Public APIs only.** Paired device enumeration, connection control (`openConnection()` /
  `closeConnection()`), RSSI reads, and connect/disconnect notifications use Apple's public
  `IOBluetooth` framework. Battery levels are read from public IORegistry properties
  (`AppleDeviceManagementHIDEventService`, `IOBluetoothDevice`, `AppleHSBluetoothDevice`,
  `IOBluetoothHIDDriver`, and `IOKit.ps` for Mac battery). Bluetooth power toggling delegates to the
  existing `SystemActionCoordinator` `.toggleBluetooth` action; `Features/Bluetooth/` never calls
  `dlopen` or private SPI.
- **Pure Foundation `Model/`.** No file under `Tinycast/Features/Bluetooth/Model/` imports AppKit,
  SwiftUI, IOBluetooth, or IOKit. `Tests/BluetoothTests.swift` compiles the shipped `Model/` sources
  verbatim to enforce the boundary.
- **Event-driven and non-blocking.** `openConnection()` and `closeConnection()` always run off-main
  so baseband paging never stalls `@MainActor`. Connection changes come from
  `IOBluetoothDevice.register(forConnectNotifications:selector:)`, per-device disconnect
  notifications, and `NSWorkspace.didWakeNotification`. A low-frequency 60-second battery poll runs
  only while at least one device is connected and a menu bar surface or low-battery alert is active;
  it stops immediately when no devices are connected.
- **Low-battery hysteresis.** `BluetoothBatteryAlertPolicy` fires at most once per discharge cycle
  per device and requires a +5% charge rebound above the configured threshold before re-arming.
- **Capability grants and hardware addresses stay local.** `bluetoothEnabled` has no `settings.json`
  key and is excluded from backups. Pinned and favorite device MAC addresses stay local to the Mac
  they are paired with; only portable preferences and `bluetooth.commands` participate in
  `settings.json` and iCloud Sync.

## Capabilities

- **Battery Overview Menu Bar Panel (AirBuddy-style):** Optional unified menu bar status item
  (`bluetoothShowsMenuBarOverview`) with configurable display (`Icon Only`, `Icon & Lowest Battery`,
  `Icon & Connected Count`). Clicking opens a borderless Liquid Glass `BluetoothOverviewPanel`
  showing the Mac's battery (on laptops), connected Bluetooth devices with split Left/Right/Case or
  single battery gauges and signal quality, one-click Connect/Disconnect for all paired devices,
  quick Pin toggles, and a Bluetooth power switch.
- **Pinned Quick-Connect Menu Bar Icons (ToothFairy-style):** Any paired device can be pinned to
  create its own dedicated `NSStatusItem` displaying a solid (connected) vs. hollow/dimmed
  (disconnected) device category icon plus an optional monospaced battery percentage badge. Left-click
  toggles connection (with optional per-device `Prevent Accidental Disconnect`, requiring Option-click
  or right-click to disconnect); right-click exposes full battery details and quick toggles.
- **Connection HUD & Low-Battery Alerts:** Optional Liquid Glass `BluetoothHUDView` via
  `HUDPresenter` on connect/disconnect (with device icon and battery readout) and on low battery;
  the battery ring sweeps to its level as the HUD lands and a connect bounces its glyph once
  (neither under Reduce Motion),
  paired with optional subtle macOS system sounds (`Tink`, `Pop`, `Basso`).
- **Palette Screen & Favorite Hotkeys:** `Bluetooth Devices` opens `PaletteMode.bluetooth` to
  fuzzy-search paired devices by name, category, status, or address, toggle connections on Return,
  and access `⌘K` actions (`Connect`/`Disconnect`, `Pin`/`Unpin`, `Copy Address`, `Refresh`,
  `Turn Bluetooth On/Off`, `Open macOS Bluetooth Settings`). Three assignable Favorite slots
  (`Connect Favorite Bluetooth 1`–`3`) plus `Disconnect All Bluetooth Devices` support global hotkeys
  through Settings › Bluetooth › Commands.

## Files

| File                                            | Responsibility                                                                |
| ----------------------------------------------- | ----------------------------------------------------------------------------- |
| `Model/BluetoothDeviceCategory.swift`           | Device category classification (Apple product IDs, name rules, Bluetooth CoD) |
| `Model/BluetoothBattery.swift`                  | Split/single battery parsing, formatting, color tiers and address normalizing |
| `Model/MacBatteryStatus.swift`                  | Mac laptop battery formatting and symbol selection                            |
| `Model/BluetoothDevice.swift`                   | `Sendable` device model and RSSI signal quality classification                |
| `Model/BluetoothPinnedDevice.swift`             | Pinned menu bar device config and JSON serialization                          |
| `Model/BluetoothDeviceQuery.swift`              | Deterministic device sorting and `FuzzyMatch` search                          |
| `Model/BluetoothBatteryAlertPolicy.swift`       | Per-discharge-cycle low-battery alert hysteresis state machine                |
| `Model/BluetoothSoundMode.swift`                | Connection/alert sound mode enum                                              |
| `Model/BluetoothOverviewStyle.swift`            | Unified menu bar overview badge style enum                                    |
| `Service/BluetoothBatteryReader.swift`          | Public IOKit HID/Bluetooth registry and `IOKit.ps` battery reader             |
| `Service/BluetoothDeviceScanner.swift`          | Off-main `IOBluetooth` snapshot, RSSI, connect and disconnect operations      |
| `Service/BluetoothMonitor.swift`                | Event-driven `IOBluetooth` connect/disconnect, wake and power observer        |
| `Service/BluetoothSoundPlayer.swift`            | Subtle native `NSSound` cue playback                                          |
| `UI/BluetoothCoordinator.swift`                 | Feature lifecycle, event handling, smart polling, HUDs and action surface     |
| `UI/BluetoothHUDView.swift`                     | Liquid Glass connection and low-battery HUD capsule                           |
| `UI/BluetoothOverviewPanel.swift`               | Borderless floating panel anchored below the overview status item             |
| `UI/BluetoothOverviewPopoverView.swift`         | AirBuddy-style Mac + Bluetooth battery dashboard and quick connect list       |
| `UI/BluetoothMenuBarController.swift`           | Unified overview status item and ToothFairy-style pinned device status items  |
| `UI/BluetoothDevicesScreen.swift`               | `.bluetooth` palette screen with fuzzy search and `⌘K` action menu            |
| `Settings/BluetoothSettingsView.swift`          | Settings › Bluetooth pane (enable, overview, pins, favorites, alerts, hotkeys)|
