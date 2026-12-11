# Audio

Native audio device switcher, input/output volume control, global microphone mute (with
Push-to-Talk and Push-to-Mute), priority auto-switching with Bluetooth SCO mic-hijack protection,
system-alert pinning, menu bar controls, and a floating Mic Muted corner badge — built on 100%
public CoreAudio and AudioToolbox APIs.

## Invariants

- **Off by default with zero idle overhead.** `AppSettings.audioEnabled` defaults to `false`. While
  disabled, `AudioCoordinator` registers zero CoreAudio property listeners, creates zero
  `NSStatusItem`s, creates no floating badge panel, starts no timers, and hides all six Audio
  launcher commands. Toggling off tears down every listener, status item, panel, and cache
  immediately.
- **Event-driven CoreAudio, zero polling.** `AudioHardwareMonitor` listens directly to
  `kAudioHardwarePropertyDevices`, default output, default system-alert output, default input, and
  the active default devices' volume/mute properties via `AudioObjectAddPropertyListenerBlock` on
  the main queue. `isolated deinit` guarantees every listener block is removed.
- **Hardware mute with gain-zero fallback.** `AudioMuteStateMachine` uses `kAudioDevicePropertyMute`
  on input scope whenever the device exposes a settable mute control. For USB and Bluetooth
  microphones without software mute, it saves the current input gain, sets input volume scalar to
  `0`, and restores the saved gain on unmute.
- **Quit safety only touches app-initiated mutes.** If `audioUnmuteMicOnQuit` is enabled,
  `AudioCoordinator.prepareForTermination(isRelaunch:)` restores the microphone on a normal quit only
  when Valcast itself muted it, leaving externally muted microphones untouched. During an in-app
  update/relaunch (`isRelaunch == true`), toggled mutes remain active and mute ownership plus saved
  fallback gains persist across the restart (`audio.muteState`).
- **Manual overrides are never fought.** `AudioPriorityPolicy` evaluates preferred output/input
  rankings and Bluetooth SCO mic-hijack prevention only when the hardware device list changes (or
  macOS hijacks input on Bluetooth connect). Choosing another device manually while the device list
  is unchanged is respected.
- **`Model/` is pure Foundation.** No file under `Valcast/Features/Audio/Model/` imports AppKit,
  SwiftUI, or CoreAudio. `AudioTests` compiles the shipped `Model/` files verbatim to enforce the
  boundary.
- **Opt-in and machine-local device IDs stay local.** `audioEnabled` has no `settings.json` key and
  is excluded from settings backups. Device-UID arrays (`audioOutputPriorityUIDs`,
  `audioInputPriorityUIDs`, `audioFavoriteOutputUIDs`, `audioHiddenDeviceUIDs`,
  `audioPinnedSystemAlertUID`) stay local to this Mac.

## Architecture

| Layer       | Files                                                                                                              |
| ----------- | ------------------------------------------------------------------------------------------------------------------ |
| `Model/`    | `AudioDevice`, `AudioPreferences`, `AudioMuteStateMachine`, `AudioPriorityPolicy`, `AudioFavoriteCycler`, `AudioDeviceSearch` |
| `Service/`  | `AudioHardwareService`, `AudioHardwareMonitor`                                                                     |
| `UI/`       | `AudioCoordinator`, `AudioMenuBarController`, `MicMutedBadgeController`, `AudioDevicesScreen`                      |
| `Settings/` | `AudioSettingsView`                                                                                                |

## Surfaces & Commands

- **Palette (`PaletteMode.audioDevices`):** `Audio Devices`, `Switch Audio Output`, `Switch Audio
  Input` with fuzzy search, live volume/mute/active/alert/favorite badges, instant Return to switch,
  and `⌘K` actions (Set Default Output/Input/System Alert Output, Toggle Mute, Favorite Output,
  Hide/Unhide Device, Filter switches).
- **Direct commands & hotkeys:** `Toggle Microphone Mute` (supports Toggle, Push to Talk, and Push
  to Mute via `HotKeyCenter` key-down/key-up callbacks), `Toggle Output Mute`, and `Cycle Audio
  Output` (cycles connected favorite outputs, falling back to visible outputs).
- **Menu bar:** Optional unified `Audio Controls` status item (output/input sliders, one-click mic
  mute pill, output/input/alert pickers, quick toggles) and/or dedicated `Mic Status` indicator (red
  muted mic / live mic, left-click instant toggle, right-click input picker).
- **Floating Mic Muted badge:** Optional non-activating Liquid Glass corner pill shown while muted;
  click to unmute. Hover widens it at once and narrows the panel only after the pill has animated
  back, so the shrinking capsule is never clipped.
