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
  Automation consent (`AEDeterminePermissionToAutomateTarget`), never launching a stopped player and
  never loading MediaRemote. Spotify artwork fetches on a private `.ephemeral`, `urlCache = nil`
  `URLSession`. Volume monitoring uses CoreAudio `AudioObjectAddPropertyListenerBlock`; battery
  monitoring uses `IOKit.ps`.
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
  `Foundation` (and `CoreGraphics` for geometry) and is verified by `Tests/NotchTests.swift`,
  `Tests/NotchMediaTests.swift` and `Tests/NotchSystemTests.swift`.
- **An app at 100% and unmuted has no tap.** The volume mixer (`notchVolumeMixerEnabled`, off by
  default) builds a Core Audio process tap only for an app with a saved override, and only while that
  app is running output. With no overrides and the Sound page closed it registers zero listeners.
  A gain change moves an atomic; only a change of processes, mute or output device rebuilds a tap.
- **The render block is real-time safe.** `NotchAudioProcessTap`'s IOProc runs on the IO thread with
  no queue: it reads atomics, calls `NotchAudioGainKernel`, and never allocates, locks, logs or
  touches an actor. It is built in a `nonisolated` static so it never inherits `@MainActor`.
- **Taps tear down in reverse order, off main.** Stop the device, destroy the IOProc, destroy the
  aggregate, then destroy the tap. One serial engine pass at a time applies plans, and the mixer
  turning off, the notch stopping, or the output device changing tears every tap down.
- **No public preflight for System Audio Recording.** A gain tap that hears only silence for three
  seconds is torn down, its app is suspended until it stops playing, and the Sound page asks for the
  permission. Muting needs no grant check: a `.muted` tap silences the app without a reader.
- **Lyrics send only the track.** `notchLyricsEnabled` (off by default) fetches from LRCLIB's
  `/api/get` with only title, artist, album and duration, on a private `.ephemeral`,
  `urlCache = nil` session, and only once the lyrics panel is on screen. `NotchLyricsCache` keeps at
  most 200 tracks in `Caches/notch-lyrics.json`; a miss expires after three days, and a failure is
  never cached. The synced view wakes once per line start through `TimelineView(.explicit(_:))`.
- **DDC is the Notch's one SPI, and it never guesses.** `notchDisplayControlEnabled` (off by
  default) adds the Displays page; nothing touches the IORegistry until that page shows. The three
  IOAVService calls are bound with `dlsym` in `NotchDDCService.swift` only, and a missing symbol or
  service means "no controllable displays", never a crash. Each `DCPAVServiceProxy` whose
  `Location` is `External` pairs with the framebuffer before it in the registry walk, and
  `NotchDisplayMatcher` pairs that framebuffer with an `NSScreen` by vendor, product, serial, name
  and EDID size; two displays it cannot tell apart are left uncontrolled rather than matched by order.
  Every transfer runs on the display's own serial queue with backoff, and writes coalesce to the
  newest value per feature, at most one per 50 ms. A display change drops every channel.
- **Brightness keys stay macOS's.** Driving an external display from them would need an event tap
  that swallows system keys, which the Notch never installs, so the page's sliders are the only way
  in.
- **The microphone indicator only listens.** `notchShowsMicrophone` (off by default) registers Core
  Audio listeners for the process list, the default input, each process's
  `kAudioProcessPropertyIsRunningInput` and the input's `kAudioDevicePropertyDeviceIsRunningSomewhere`;
  off, it registers none. Valcast's own process and helpers and the always-on "Hey Siri" listener
  never count. A gap under three seconds keeps the call's start, and the closed notch shows the
  longest-recording app's icon and elapsed time, at a priority above timers and media.
- **Arrivals watch, never poll.** `notchShowsDownloadsHUD` and `notchShowsScreenshotsHUD` (both off
  by default) put one FSEvents stream on `~/Downloads` and the `com.apple.screencapture location`
  folder (else the Desktop). A name counts once it is final (no `.crdownload`, `.download`, `.part`
  or hidden name, and no in-progress sibling) and its size and date hold for a second; files there
  at start never flash. A screenshot is a file `screencapture` tagged `kMDItemIsScreenCapture`, or
  one Screen Capture reports saving. Each arrival flashes once and joins the Drop Tray through
  `dropTarget` (persisted in `Application Support/<bundleID>/notch-drop-tray.json` and lazy-loaded
  when the Notch starts), never opening a Shelf window; a click opens it, ⌘-click reveals it, and a
  drag carries it out.
- **Glass never shows the cutout.** `notchIslandMaterial` (default `.solid`) chooses the open
  island's fill. `.glass` mounts one `glassEffect(.regular)` in a `GlassEffectContainer` only while
  the open content is mounted, under a fixed black scrim for white type, and draws the closed notch's
  own silhouette in black over the camera housing. The closed notch is always solid black, and
  Reduce Transparency falls back to solid.
- **Home says only what is true.** With `notchHomeLayout` at `.summary` (the default), Home shows at
  most `NotchHomeTiles.limit` tiles, one per page that is present in `modules` and has news (agents
  working or needing you, a call, media, a running timer, an event within the hour, a file from the
  last ten minutes, Keep Awake, charging). Urgency picks which tiles fit; page order lays them out.
  With none, it says so. A drop on Summary goes to the Tray; `.dashboard` keeps the old cards and
  their tray card.
- **The agent face rests for free.** `notchShowsAgentFace` (off by default, inert while AI Agents is
  off) gives the `.agents` live activity a `NotchAgentMood` and keeps it up while any session exists,
  at a priority below every other activity unless an agent needs you or failed. Only `working` and
  `needsYou` loop, through a `TimelineView(.animation)` paused otherwise, and Reduce Motion, Show
  animations and Low Power Mode stop the loop; a finished or failed turn stops counting as news after
  `AgentSessionBoard.recentDoneWindow` or `recentFailureWindow`, through one sleep to that deadline.
- **The scrubber follows the pointer, not the playhead.** Hovering thickens the bar and puts the knob
  under the pointer with a spring (none under Reduce Motion); dragging pins it to the playhead it
  moves, and seeking still happens only on release.

## Architecture

- **`Model/`**: `NotchDisplayMode` (screen, non-notch style, hover delay settings), `NotchGeometry`
  (physical notch measurement from `NSScreen.safeAreaInsets` and auxiliary menu-bar widths, closed,
  wing, expanded, host, drag-activation, and hover-keep-open rects), `NotchActivity` (live activity
  priority and transient HUD coalescing queue), `NotchNowPlaying` (Music and Spotify AppleScript
  builders, locale-safe parser, progress interpolation), `NotchBattery` (IOKit snapshot parsing and
  AC plug/unplug transition detection), `NotchModuleID` / `NotchDropItem`, the mixer's
  `NotchAppVolume` (levels and the `notch-app-volumes.json` file), `NotchAppVolumePolicy` (process
  to app ownership, tap plans) and `NotchAudioGainKernel`, and the lyrics' `NotchLRCParser`,
  `NotchLRCLIB` (request and response mapping), `NotchLyrics` and `NotchLyricsCache`; `NotchDDC`
  (VCP framing, checksums, write coalescing), `NotchDisplayMatch`, `NotchFileArrival` (name policy,
  settling, screenshot location), `NotchMicrophone` (attribution and call tracking), `NotchHome`
  (`NotchHomeTile` and `NotchHomeTiles` selection) and `NotchAgentFace` (`NotchAgentMood`,
  `NotchAgentExpression`).
- **`Service/`**: `NotchNowPlayingService`, `NotchBatteryMonitor`, `NotchVolumeMonitor`,
  `NotchScreenMonitor`, and `NotchDragMonitor`. Optional monitors start only when enabled by the
  user's live-activity/notification switches or when the expanded island needs them. The mixer adds
  `NotchAudioProcessMonitor` (process list, running-output and default-output listeners),
  `NotchAudioProcessTap` (one tap plus private aggregate device per adjusted app) and
  `NotchAppVolumeStore`; lyrics add `NotchLyricsStore`. `NotchDDCService` (IOAVService discovery and
  per-display channels), `NotchMicrophoneMonitor` and `NotchFileArrivalWatcher` serve the additions
  above.
- **`UI/`**: `NotchModule` and `NotchDropTarget` protocols so other features can contribute pages,
  live activities, or replace the built-in `NotchDropTrayStore` (e.g. with `ShelfCoordinator`).
  `NotchWindowController` manages one `NotchPanel` per selected display; `NotchShape` draws the
  concave-ear black bezel silhouette or floating pill; `NotchIslandView` and `NotchClosedWingsView`
  render the expanded pages and closed-state wings. `NotchAppVolumeCoordinator` and
  `NotchVolumeMixerView` own the Sound page; `NotchLyricsView` replaces the Media page's transport
  while `NotchState.showsLyrics` is on. `NotchDisplayControlCoordinator` and `NotchDisplaysView`
  own the Displays page; `NotchMicrophoneView` is the Microphone page, present only during a call.
  `NotchIslandSurface` draws the island's solid or glass fill, `NotchHomeSummaryView` is the Summary
  home page (`NotchHomeDashboardView` in `NotchIslandView` the Dashboard one), and
  `NotchAgentFaceView` the closed wing's face.
  The Agents page and its wings belong to AI Agents; see [ai-agents.md](ai-agents.md).
- **`Settings/`**: `NotchSettingsView` under Settings › Notch, with master enable switch, display
  targeting, non-notch style, full-screen behavior, the Appearance section (Island Material, Home
  Page, Agent Face), hover delay, haptics, per-activity toggles,
  per-notification toggles (Finished Downloads, New Screenshots), the External Displays section,
  the AI Agents section, the Audio section (Volume Mixer, Synced
  Lyrics), and the `Toggle Notch` command shortcut. Settings › Permissions has the System Audio
  Recording row, which explains rather than reports, since no public API reads that grant.
