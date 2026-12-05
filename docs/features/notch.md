# Notch

A native macOS Dynamic Island anchored to the display notch (or a floating pill / faux notch on
non-notch displays), bringing Now Playing controls, Calendar, Timers, Keep Awake, Battery status,
live activities, transient system HUDs, and a file Drop Tray to the top centre of the screen.

## Invariants

- **Off by default, zero idle overhead when disabled.** `AppSettings.notchEnabled` defaults to
  `false`. While disabled, `NotchCoordinator` creates zero panels, zero timers, zero CoreAudio
  listeners, zero IOKit run-loop sources, zero distributed-notification observers, and zero global
  event monitors. Toggling it off tears down every resource and releases all artwork memory.
- **Zero idle wakeups when closed and idle.** Every monitor (`NotchBatteryMonitor`,
  `NotchVolumeMonitor`, `NotchScreenMonitor`, `NotchNowPlayingService` distributed notifications) is
  event-driven. `NotchNowPlayingService` runs its 2-second progress resync loop only while a track is
  actively playing or the island is expanded; transient HUD expiration sleeps until a single exact
  deadline and stops once drained.
- **Never steals focus or blocks menu-bar clicks.** Every `NotchPanel` is borderless and
  `.nonactivatingPanel` with `canBecomeKey == false` and `canBecomeMain == false`. While closed, the
  panel's frame is tightened to the exact notch plus active live-activity wings, and
  `NotchHostingView.hitTest(_:)` rejects points outside the active silhouette.
- **Public APIs only.** Media playback reads and controls Music and Spotify via AppleScript with
  Automation consent (`AEDeterminePermissionToAutomateTarget`), and detects browsers (Chrome,
  Safari, Arc, Brave, Edge, Vivaldi, Orion) and other audio-outputting apps via CoreAudio
  (`kAudioHardwarePropertyProcessObjectList` / `kAudioProcessPropertyIsRunningOutput`), combining
  browser tab/JS inspection, YouTube oEmbed metadata, and standard HID media keys — never launching
  a stopped player and never loading MediaRemote. Artwork and YouTube oEmbed fetch on a private
  `.ephemeral`, `urlCache = nil` `URLSession`. Volume monitoring uses CoreAudio
  `AudioObjectAddPropertyListenerBlock`; battery monitoring uses `IOKit.ps`.
- **Mount, then morph.** Opening commits the host-frame resize and the expanded pages in one frame
  while the island still draws closed; `NotchIslandView.presented` flips a frame later to start the
  spring, so the costly mount never swallows its first frames. Pages lay out once at their final
  size and the morphing silhouette clips them. Main-thread loads (`CalendarStore`, battery) run
  early in the hover delay, after the swell starts. The closed island swells under the pointer
  (`NotchHoverLift`); the panel gains that room only while hovered, and the hit rect never grows
  with it.
- **Full-screen isolation by default.** When `notchShowInFullScreen` is `false`, panels omit
  `.fullScreenAuxiliary` and hide on displays occupied by a full-screen window.
- **Pure `Model/` layer.** Everything under `Valcast/Features/Notch/Model/` imports only
  `Foundation` (and `CoreGraphics` for geometry) and is verified by `Tests/NotchTests.swift`.

## Architecture

- **`Model/`**: `NotchDisplayMode` (screen, non-notch style, hover delay settings), `NotchGeometry`
  (physical notch measurement from `NSScreen.safeAreaInsets` and auxiliary menu-bar widths, closed,
  wing, expanded, host, drag-activation, and hover-keep-open rects), `NotchActivity` (live activity
  priority and transient HUD coalescing queue), `NotchNowPlaying` (Music and Spotify AppleScript
  builders, browser/YouTube media parser and tab ranker, locale-safe parser, progress interpolation),
  `NotchBattery` (IOKit snapshot parsing and AC plug/unplug transition detection), and
  `NotchModuleID` / `NotchDropItem`.
- **`Service/`**: `NotchNowPlayingService`, `NotchAudioProcessMonitor`, `NotchBatteryMonitor`,
  `NotchVolumeMonitor`, `NotchScreenMonitor`, and `NotchDragMonitor`. Optional monitors start only
  when enabled by the user's live-activity/notification switches or when the expanded island needs
  them.
- **`UI/`**: `NotchModule` and `NotchDropTarget` protocols so other features can contribute pages,
  live activities, or replace the built-in `NotchDropTrayStore` (e.g. with `ShelfCoordinator`).
  `NotchWindowController` manages one `NotchPanel` per selected display; `NotchShape` draws the
  concave-ear black bezel silhouette or floating pill; `NotchIslandView` and `NotchClosedWingsView`
  render the expanded pages and closed-state wings.
- **`Settings/`**: `NotchSettingsView` under Settings › Notch, with master enable switch, display
  targeting, non-notch style, full-screen behavior, hover delay, haptics, per-activity toggles,
  per-notification toggles, and the `Toggle Notch` command shortcut.
