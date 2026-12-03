# Idle Apps

Automatically hides or gracefully quits background applications after a per-app inactivity timeout
— a native replacement for Marco Arment's Quitter with sleep-aware timing, active audio/fullscreen
guards, one-click reopen undo, and zero-polling deadline scheduling.

## Invariants

- **Off by default with zero idle overhead.** `AppSettings.idleAppsEnabled` defaults to `false`.
  While off, `IdleAppsCoordinator` installs no `NSWorkspace` observers, creates no scheduled tasks,
  holds no runtime snapshots, and hides its launcher commands. Toggling off or quitting performs
  complete teardown immediately.
- **Zero observers and zero timers when idle.** Even while enabled, if no rule is enabled no
  `NSWorkspace` observer or timer runs. When rules are active, `IdleAppScheduler.nextDeadline`
  computes the single earliest deadline across running, non-frontmost ruled apps and sleeps one
  `Task` until that exact date — zero periodic polling.
- **Never acts on the frontmost app or Tinycast itself.** Both `IdleAppScheduler` and
  `IdleAppRunner` verify live frontmost state and exclude `Bundle.main.bundleIdentifier`.
- **Sleep-aware and pause-aware.** On `NSWorkspace.willSleepNotification` or pause, active timers
  stop immediately; on `NSWorkspace.didWakeNotification` or resume, every tracked `idleSince` and
  deferral timestamp shifts forward by the elapsed sleep/pause gap so waking the Mac or unpausing
  never triggers a burst of quits.
- **Never force-kills.** Quit rules call `NSRunningApplication.terminate()` (graceful ⌘Q) so apps
  with unsaved documents can prompt or refuse cleanly. When termination is refused or deferred, the
  idle window resets rather than tight-looping.
- **On-demand safety checks with public APIs only.** Active audio (`CoreAudio` process object list)
  and fullscreen windows (`AXUIElement` `AXFullScreen`) are checked lazily only when a rule is due
  or triggered manually — zero background CoreAudio listeners or AX polling.
- **`Model/` is pure Foundation.** No file under `Tinycast/Features/IdleApps/Model/` imports
  AppKit or SwiftUI. `IdleAppsTests` compiles the shipped `Model/` files verbatim.
- **Capability grant stays local.** `idleAppsEnabled` and `idleAppsPaused` have no `settings.json`
  keys and are excluded from settings backups so an import cannot arm background app quitting.

## Architecture

| Layer       | Files                                                                                               |
| ----------- | --------------------------------------------------------------------------------------------------- |
| `Model/`    | `IdleAppRule`, `IdleAppTracker`, `IdleAppScheduler`, `IdleAppPresetCatalog`                         |
| `Service/`  | `IdleAppWorkspaceMonitor`, `IdleAppSafetyInspector`, `IdleAppRunner`                                |
| `UI/`       | `IdleAppsCoordinator`, `IdleAppsScreen`                                                             |
| `Settings/` | `IdleAppsSettingsView`                                                                              |

## Scheduling & cross-process status

- **Workspace tracking.** `IdleAppWorkspaceMonitor` subscribes via RAII `NotificationToken`s to
  `didActivateApplication`, `didDeactivateApplication`, `didLaunchApplication`,
  `didTerminateApplication`, `didHideApplication`, `didUnhideApplication`, `willSleep`, and
  `didWake`. Unhiding an app resets its idle window so it never vanishes immediately upon return.
- **Settings mirroring.** `IdleAppsCoordinator` runs exclusively in the main app and exposes
  `MainAppStatus.IdleApps` (per-app `IdleAppRuntimeSnapshot`s, `pausedAt`, `lastAutoQuitApp`) to
  the Settings process. Because snapshots store fixed `idleSince` dates rather than ticking counters,
  IPC stays silent while idle; `IdleAppsSettingsView` and `IdleAppsScreen` render live countdowns
  from those timestamps only while visible.
- **Commands.** `Idle App Rules` opens `PaletteMode.idleApps` with live countdowns and quick
  controls; `Toggle Idle App Manager Pause`, `Hide Idle Apps Now`, and `Reopen Last Auto-Quit App`
  run directly from the launcher or a hotkey.
