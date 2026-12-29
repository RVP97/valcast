# Processes & Ports

Search Processes lists what is running, with CPU and memory; Free Port finds what listens on a port
and quits it. Both commands live in Settings › Utilities.

## Invariants

- **libproc only, never `ps` or `lsof`.** `ProcessScanner` reads `proc_listallpids`,
  `proc_pid_rusage` and `proc_pidfdinfo` directly. Without root, other users' processes report a name
  but no CPU, memory or sockets; neither `ps` nor `lsof` would see more, so there is no fallback.
- **Nothing is quit without a confirmation**, through `DialogController`, and never PID 0 or 1,
  `kernel_task`, `launchd`, `WindowServer`, `loginwindow` or Valcast itself: `ProcessProtection`
  marks them, the screens offer no quit action on them, and `ProcessRunner` refuses them regardless
  of what a caller confirmed.
- **Sampling runs only while the screen is up.** The two-second loop is the screen's `.task`, so
  hiding the palette or leaving the screen cancels it and drops the list.
- **Quit is graceful first.** An app gets `NSRunningApplication.terminate()`, anything else SIGTERM;
  Force Quit is SIGKILL. Free Port waits two seconds after the graceful quit, then sends SIGKILL if the
  process is still there.
- **`Model/` stays Foundation-only**; `ProcessTests` compiles it.

## Behaviour

CPU is the share of one core over the last interval (so it can pass 100%), memory the physical
footprint Activity Monitor shows. ⌘K sorts by CPU or memory and lists Quit (⌃⇧Q), Force Quit (⌃⌥⇧Q),
Show in Finder (⌘↵) and Copy PID (⌃⌘C); ↵ opens that menu, so quitting is never one keystroke.

Free Port's search field is the port. It lists every process with a TCP socket listening, or a UDP
socket bound, on it; ↵ quits the selected one after asking. Typing a leading colon and port number
(such as `:3000`) directly in the root launcher also shows an inline Port lead card backed by the
same `libproc` lookup, with ↵ freeing the first unprotected listener (after confirmation) and ⌘↵
opening the full Free Port screen. **Active Local Servers** (`localServers`) lists every listening
TCP port across local processes, letting ↵ open `http://localhost:<port>`, ⌘↵ copy its URL, and
⌃⇧Q free the port.

## Layout

| Path                            | Role                                                  |
| ------------------------------- | ----------------------------------------------------- |
| `Model/RunningProcess.swift`    | Samples, rows, ranking, protection, formatting, ports |
| `Service/ProcessScanner.swift`  | libproc reads, off the main actor                     |
| `Service/ProcessSession.swift`  | The refreshing list for Search Processes              |
| `Service/PortSession.swift`     | The lookup for Free Port                              |
| `Service/ProcessRunner.swift`   | Quit and Force Quit                                   |
| `UI/ProcessesCoordinator.swift` | Confirmations, Finder, clipboard, HUDs                |
| `UI/ProcessesScreen.swift`      | Search Processes                                      |
| `UI/FreePortScreen.swift`       | Free Port                                             |
