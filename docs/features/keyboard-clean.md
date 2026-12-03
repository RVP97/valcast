# Keyboard Clean

Native macOS keyboard and optional trackpad cleaning lock — replacing KeyboardCleanTool with a
zero-idle-cost `CGEventTap`, multi-path unbrickable safety unlocks, live blocked-input feedback,
and a Liquid Glass countdown card using only public Apple APIs.

## Invariants

- **Zero-cost opt-in with zero idle overhead.** `AppSettings.keyboardCleanEnabled` defaults to
  `false`. While off, `KeyboardCleanCoordinator` installs no `CGEventTap`, shows no menu bar item,
  creates no panels or timers, holds no power assertion, and hides its launcher commands. Even while
  enabled, the `CGEventTap` and display-sleep assertion are created **only while cleaning lock is
  actively engaged** and torn down immediately on unlock, expiry, disable, or termination.
- **Unbrickable multi-path unlock.** An active session always provides independent escape paths:
  1. The floating **Unlock** button (even when trackpad/mouse lock is engaged, `KeyboardCleanPointerFilter`
     always passes left-click presses aimed at the overlay's control strip in Quartz display coordinates).
  2. An emergency keyboard unlock gesture (`⌃⌥⌘Esc`, `⌃⌥⌘U`, or pressing `Esc` 5 times within 2.0 s)
     evaluated inside the event tap **before** swallowing the event, ignoring key auto-repeat and
     resetting rapid-Escape progress if any non-Escape key is pressed.
  3. A configurable auto-unlock countdown timer (`30 s`, `1 m`, `2 m`, `5 m`), with a mandatory
     finite timeout (`KeyboardCleanSafetyPolicy.effectiveDuration`) whenever trackpad/mouse lock is
     engaged and a hard session cap of 10 minutes even after `+30s` extensions.
  4. Automatic tap re-enable on `.tapDisabledByTimeout` / `.tapDisabledByUserInput` while locked,
     and guaranteed `CGEvent.tapEnable(..., enable: false)` + `CFMachPortInvalidate` on unlock,
     expiry, feature disable, or app termination (and kernel port cleanup on process exit).
- **Complete key and media-key swallowing.** `KeyboardCleanTap` intercepts `keyDown`, `keyUp`,
  `flagsChanged`, and `NX_SYSDEFINED` (raw type `14`, covering brightness, volume, media playback,
  Mission Control, and Fn/Globe system keys) on a dedicated `userInteractive` `CFRunLoop` thread.
- **Pure `Model/` layer.** No file under `Tinycast/Features/KeyboardClean/Model/` imports AppKit,
  SwiftUI, or CoreGraphics. `KeyboardCleanTests` compiles the shipped `Model/` sources verbatim.
- **Capability grant stays local.** `keyboardCleanEnabled` has no `settings.json` key and is
  excluded from settings backups so an import cannot arm global input interception.

## Architecture

| Layer       | Files                                                                                                                                                     |
| ----------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Model/`    | `KeyboardCleanPreferences`, `KeyboardCleanSafetyPolicy`, `KeyboardCleanUnlockDetector`, `KeyboardCleanPointerHitPolicy`, `KeyboardCleanSessionState`, `KeyboardCleanFormatting` |
| `Service/`  | `KeyboardCleanTap`, `KeyboardCleanSleepAssertion`, `KeyboardCleanSoundPlayer`                                                                             |
| `UI/`       | `KeyboardCleanOverlayView`, `KeyboardCleanOverlayController`, `KeyboardCleanMenuBarController`, `KeyboardCleanCoordinator`                                |
| `Settings/` | `KeyboardCleanSettingsView`                                                                                                                               |

## Commands and surfaces

- **Launcher commands** (visible only when enabled; deep links require consent):
  - `Clean Keyboard` (`command:clean-keyboard`) — engages lock using the configured trackpad-lock default.
  - `Clean Keyboard & Trackpad` (`command:clean-keyboard-and-trackpad`) — engages lock with trackpad and mouse blocking on and a mandatory safety countdown.
- **Floating HUD (`KeyboardCleanOverlayController`)**: centered Liquid Glass card on the primary
  display or all displays, showing a live lock badge that pulses softly on each swallowed input, a
  countdown ring, a blocked-input counter, **Unlock** and **+30s** buttons, and the configured
  emergency unlock shortcut hint (with live progress dots for rapid-Escape).
- **Display sleep prevention**: holds an `IOPMAssertion` (`kIOPMAssertionTypePreventUserIdleDisplaySleep`)
  strictly while locked so the screen stays lit and the Unlock button remains visible while wiping.
- **Optional menu bar item**: `KeyboardCleanMenuBarController` adds an `NSStatusItem` only when
  `keyboardCleanEnabled && keyboardCleanShowInMenuBar` is on, displaying the live countdown while
  locked and removing the status item completely when turned off.
