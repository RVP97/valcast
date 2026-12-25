# RFC: Native Valcast Extensions (`apiVersion: 1`)

- **Status:** Draft Architectural Specification
- **Target:** Valcast (macOS 26+, Swift 6 strict concurrency)
- **Owner Surface:** `Valcast/Features/Extensions/`
- **Related Docs:** [AGENTS.md](../AGENTS.md) · [architecture.md](architecture.md) · [not-planned.md](not-planned.md) · [features/extensions.md](features/extensions.md) · [features/agent-mcp.md](features/agent-mcp.md)

---

## 1. Motivation & Context

Valcast currently runs legacy Raycast extensions inside an embedded JavaScriptCore runtime (`Valcast/Features/Extensions/Service/ExtensionRuntime.swift` + `Valcast/Resources/RaycastRuntime.generated.js`). As recorded in [docs/not-planned.md](not-planned.md#raycast-extensions):

> *"The top 200 Store extensions mostly run, but **that work has stopped.** Some extensions won't work, or will look a bit different. Valcast's own shortcuts (like Tab) win over an extension's. Our future is native Valcast extensions."*

Continuing to chase `@raycast/api` parity has diminishing returns and structural flaws:

1. **No privilege or process boundary:** Legacy Raycast extensions execute JavaScript inside Valcast's main process (`ExtensionRuntime`) and invoke `ExtensionNodeShims` (`fs`, `child_process`) directly. As `not-planned.md` warns, a Raycast extension *"can do anything you can do on your Mac."*
2. **Incompatible runtime identity:** Running third-party code in-process inherits Valcast's TCC privacy grants (Accessibility, Screen Recording, Calendar, Contacts, Full Disk Access) and memory space.
3. **macOS 27 dirty-page retention:** As documented in [architecture.md](architecture.md#processes), long-lived processes retain freed malloc pages on macOS 27. Every extension session inside the main process permanently raises Valcast's baseline `phys_footprint`.
4. **No first-class Valcast surfaces:** Raycast's React-only API cannot cleanly target Valcast-native capabilities such as scoped Keychain secrets, out-of-process Swift helpers, Notch live-activity snapshots, or Shelf Instant Action descriptors.

### Goals

- Define a **versioned, native Valcast extension platform (`apiVersion: 1`)** that coexists with legacy Raycast compatibility without breaking existing installs.
- Enforce **hard process and identity isolation** aligned with Valcast's `ProcessRole` rule (`Valcast/App/ProcessRole.swift`).
- Support **native Swift executables** as the first-class runtime (and an optional **out-of-process sandboxed JS worker** for lightweight scripts), communicating over Valcast's existing framed stdio pipe pattern (`Platform/PipeFraming.swift` + `Platform/ProcessLink.swift`).
- Introduce an **explicit least-privilege capability & consent model** (host-enforced network allowlists, extension-scoped Keychain, user-picked file bookmarks, zero silent grants via backups or `settings.json`).
- Keep 100% of extension UI, geometry, and runtime code strictly quarantined inside `Valcast/Features/Extensions/`.
- Validate the design against three concrete first-party reference extensions: **Fiscalisto**, **Mailroom**, and **Banxico**.

### Non-Goals

- Loading arbitrary third-party Swift dynamic libraries (`.dylib` / `.framework`) via `dlopen` into Valcast's main process (rejected: ABI fragility, crashes take down the launcher, inherits TCC/Keychain identity, leaks heap on macOS 27).
- Exposing arbitrary SwiftUI view injection or letting extensions mutate `DesignSystem/`, `Theme`, or `AppCore`.
- Granting extensions implicit access to Valcast's built-in AI credits/providers ([not-planned.md](not-planned.md#raycast-extensions)).
- Changing how `SettingsProcessController` talks to the main app (`ExtensionLibrary` + `ExtensionCall` + `SettingsAction` remain unchanged).

---

## 2. Alignment with Valcast Non-Negotiable Invariants

Every decision in this RFC preserves the invariants in [AGENTS.md](../AGENTS.md) and [architecture.md](architecture.md):

| Valcast Invariant | How Native Extensions Preserve It |
| --- | --- |
| **`Features/Extensions/` quarantine** | All native extension models, host runners, capability prompts, and renderers live exclusively under `Valcast/Features/Extensions/`. `DesignSystem/` and `Theme` never gain extension-specific tokens or views. |
| **A `ProcessRole` is Valcast** | Native extensions **never** launch as `Valcast --role=...`. Each extension runs as its own binary (or a distinct, unprivileged `ValcastExtensionHost` worker bundle with its own bundle identifier and zero TCC grants). |
| **The main app is the hub** | Only `ExtensionManager` (owned by `AppCore`) spawns, schedules, and mediates host API calls. The Settings process (`--role=settings`) continues reading `ExtensionLibrary` and issuing `ExtensionCall` / `SettingsAction` RPCs. |
| **A process lives as long as its work** | Extension processes spawn on demand and exit after an idle grace period (or immediately after `no-view` / `menu-bar` snapshots settle), returning 100% of heap pages to macOS 27. |
| **Pure `Model/` layer** | Manifest parsing, capability policy, wire frame codecs, and `RenderNode` / `RenderTree` diffing stay Foundation-only under `Features/Extensions/Model/` and compile directly into standalone `Tests/` harnesses. |
| **Swift 6 strict concurrency** | Only `Sendable` wire envelopes (`ValcastExtensionEnvelope`) cross isolation boundaries. Pipe I/O stays off `@MainActor`; `ExtensionManager` applies decoded snapshots on `@MainActor` with generation checks. |
| **Off until enabled & no silent capability grants** | `extensionsEnabled` stays opt-in. Per-extension capability grants live in channel-local Application Support (`extension-grants.json`), excluded from `settings.json`, backups (`SettingsBackupCoverage`), and iCloud Sync. |
| **Private `.ephemeral` networking** | Host-proxied HTTP requests reuse `ExtensionFetcher`'s private `.ephemeral`, `urlCache = nil`, cookie-free `URLSession` (or equivalent scoped session per host allowlist). |
| **Valcast owns dialogs and HUDs** | Capability consent, OAuth prompts, and confirmations route exclusively through `DialogController` (`core.confirm`) and `HUDPresenter`, never `NSAlert`. |

---

## 3. Extension Package Layout & Manifest Schema (`valcast-extension.json`)

Native extensions install under the channel-keyed Application Support tree alongside legacy Raycast bundles:

```text
~/Library/Application Support/<bundle-id>/extensions/
  native/
    com.vallepinto.banxico/
      valcast-extension.json      # Authoritative manifest (apiVersion: 1)
      bin/
        banxico-ext               # Universal (arm64 + x86_64) Mach-O executable
      assets/
        icon.svg                  # Optional asset icons (light/dark)
      SIGNATURE                   # Optional Ed25519 + ML-DSA-65 detached manifest signature
  <legacy-raycast-name>/          # Unchanged legacy Raycast layout (package.json + <cmd>.js)
```

Separating `extensions/native/<reverse-dns-id>/` from legacy `<name>/` guarantees zero collision with Raycast Store slugs and lets `ExtensionCatalog` distinguish native manifests deterministically without sniffing `package.json`.

### 3.1 `valcast-extension.json` Schema (`apiVersion: 1`)

```json
{
  "$schema": "https://valcast.vallepinto.com/schemas/extension-v1.json",
  "apiVersion": 1,
  "id": "com.vallepinto.banxico",
  "name": "Banxico Rates",
  "version": "1.0.0",
  "minValcastVersion": "0.19.0",
  "author": {
    "name": "Rodrigo Valle",
    "url": "https://vallepinto.com"
  },
  "license": "MIT",
  "icon": {
    "symbol": "banknote",
    "tint": "emerald",
    "asset": "assets/icon.svg"
  },
  "runtime": {
    "kind": "swift-process",
    "entrypoint": "bin/banxico-ext",
    "architectures": ["arm64", "x86_64"],
    "idleTimeoutSeconds": 15
  },
  "capabilities": {
    "network": {
      "hosts": ["www.banxico.org.mx"],
      "methods": ["GET"],
      "allowLocalNetwork": false
    },
    "keychain": {
      "keys": ["sie_api_token"]
    },
    "clipboard": "write-only",
    "filesystem": "none",
    "shell": "none",
    "notifications": false,
    "valcast": {
      "readCurrencyRates": false
    }
  },
  "preferences": [
    {
      "name": "sie_api_token",
      "title": "Banxico SIE Token",
      "description": "Free API token from www.banxico.org.mx/SieAPIRest",
      "type": "secret",
      "required": true
    },
    {
      "name": "series",
      "title": "Tracked Series",
      "type": "dropdown",
      "default": "SF43718",
      "options": [
        { "title": "USD / MXN FIX (SF43718)", "value": "SF43718" },
        { "title": "UDI Value (SP68257)", "value": "SP68257" },
        { "title": "TIIE 28 Days (SF43783)", "value": "SF43783" }
      ]
    }
  ],
  "commands": [
    {
      "name": "rates",
      "title": "Banxico Exchange Rates",
      "subtitle": "FIX · UDI · TIIE · CETES",
      "mode": "view",
      "keywords": ["mxn", "usd", "fix", "udi", "tiie", "cetes", "sat"],
      "arguments": [
        { "name": "amount", "type": "text", "placeholder": "Amount (optional)", "required": false }
      ]
    },
    {
      "name": "menu-ticker",
      "title": "USD/MXN FIX Ticker",
      "mode": "menu-bar",
      "interval": "30m",
      "disabledByDefault": true
    }
  ]
}
```

### 3.2 Key Schema Improvements over Legacy `package.json`

1. **Reverse-DNS `id` + Semver `apiVersion`:** Stable identifier for storage, Keychain service scoping, deeplinks (`valcast://extensions/com.vallepinto.banxico/rates`), and capability grants — independent of display title.
2. **First-class `type: "secret"` preference:** Stored exclusively in macOS Keychain via `KeychainSecretStore` (never written into plaintext `ExtensionStorage` JSON files on disk, unlike legacy Raycast `password` preferences!).
3. **Explicit `capabilities` object:** Required for every native extension. Omitting a capability denies it by default. Any capability expansion across an extension update invalidates prior approval and triggers explicit user re-consent before the new version can run.
4. **Command modes (`ExtensionCommandMode`):**
   - `view`: Renders a declarative `RenderTree` inside `ExtensionScreen` (List, Grid, Detail, Form).
   - `no-view`: Headless action with optional HUD / toast / clipboard output; exits immediately on completion.
   - `menu-bar`: Drives `ExtensionMenuBarController`'s native `NSStatusItem` & `NSMenu` with `ExtensionRefreshPolicy` scheduling; holds zero running process while idle.
   - `shelf-action` *(Phase 2)*: Registers an optional drop action target descriptor consumed by `ShelfCoordinator` (receives user-dropped file bookmarks explicitly granted by the drop gesture).
   - `notch-status` *(Phase 2)*: Publishes a bounded, text/symbol-only live status snapshot (no custom views) that `NotchCoordinator` can display as a low-priority tile when opted in.

---

## 4. Runtime & Process Architecture

### 4.1 Evaluating Execution Models

| Criterion | A. In-Process Swift `.dylib` (`dlopen`) | B. Out-of-Process Native Executable (`swift-process`) — **Recommended Primary** | C. Out-of-Process Sandboxed JSC Worker (`js-worker`) — **Recommended Secondary** |
| --- | --- | --- | --- |
| **Crash Isolation** | Crash kills Valcast | Crash only kills child; `ExtensionScreen` renders error + Retry | Crash only kills worker |
| **TCC / Keychain Isolation** | Inherits Valcast's TCC & Keychain | Separate PID & code-signing identity; cannot read Valcast Keychain or TCC | Separate worker bundle ID (`<bundle>.ext-worker`); zero TCC grants |
| **macOS 27 Memory Reclamation** | Freed pages stay dirty in main app | OS reclaims 100% of pages on process exit | OS reclaims 100% of JSC heap on worker exit |
| **Cold Start Latency** | < 1 ms | ~15–30 ms warm (`posix_spawn` + pipe handshake) | ~20–40 ms (`JSContext` boot in worker) |
| **Native Apple Frameworks** | Direct | Direct (`Foundation`, `PDFKit`, `Vision`, `CryptoKit`, `SQLite3`, etc.) | Host-proxied JSON RPC only |
| **Language Ecosystem** | Swift exact-compiler-version only (fragile ABI) | Swift (primary), Rust, Go, Zig — anything speaking `ValcastExtensionWire` v1 | TypeScript / JS bundled to single ESM/CJS file |
| **Zero-Dep Valcast Core** | Violated (requires plugin ABI contract) | Preserved (only `PipeFraming` + `ProcessLink` in Valcast) | Preserved (reuses macOS system `JavaScriptCore.framework`) |

### 4.2 Recommended Two-Tier Architecture

Valcast adopts **Option B (`swift-process`)** as the primary runtime for native extensions and **Option C (`js-worker`)** as an optional lightweight script tier — both speaking the **exact same `ValcastExtensionWire` v1 protocol** over length-prefixed stdio pipes.

```text
┌─────────────────────────────────────────────────────────────────────────┐
│ Valcast Main App (@MainActor AppCore)                                   │
│                                                                         │
│   ExtensionManager                                                      │
│     ├── Legacy Lane: ExtensionRuntime (in-process JSC, frozen compat)   │
│     └── Native Lane: NativeExtensionHost                                │
│           ├── CapabilityEnforcer (per-extension policy + Dialog consent)│
│           ├── ExtensionHostBridge (clipboard, HUD, toast, Keychain,     │
│           │                        private .ephemeral URLSession)       │
│           └── ProcessLink<HostToExt, ExtToHost> (PipeFraming stdio)     │
│                     ▲                               │                   │
└─────────────────────┼───────────────────────────────┼───────────────────┘
                      │ 4-byte len + UTF-8 JSON frame │
┌─────────────────────┴───────────────────────────────▼───────────────────┐
│ Isolated Child Process (NEVER `--role=...`, stripped env)               │
│                                                                         │
│   Tier 1 (`swift-process`):  extensions/native/<id>/bin/<exe>           │
│     └── Uses lightweight `ValcastExtensionKit` Swift package (external) │
│                                                                         │
│   Tier 2 (`js-worker`):      Contents/Helpers/ValcastExtWorker          │
│     └── Separate bundle ID, Seatbelt sandbox profile, system JSC        │
└─────────────────────────────────────────────────────────────────────────┘
```

### 4.3 Why Reusing `PipeFraming` + `ProcessLink` Works Seamlessly

`Valcast/Platform/PipeFraming.swift` and `Valcast/Platform/ProcessLink.swift` already implement:
- Length-prefixed binary framing over dedicated `stdin`/`stdout` pipes (`F_SETNOSIGPIPE`, `O_CLOEXEC`, `dup2(/dev/null)` on child stdio so stray `print()` calls can never corrupt a protocol frame).
- Bounded frame size enforcement (`maximumFrameBytes` — tightened to **4 MiB** for extensions vs 32 MiB for Settings state deltas).
- Ordered delivery onto `@MainActor` via `AsyncThrowingStream` and clean child termination/reaping via `terminateChild()`.

Unlike `ProcessRole` (which pins `LaunchedExecutable` so both sides are byte-identical builds), native extension processes negotiate `apiVersion: 1` during the `hello` handshake so extensions built independently of Valcast continue working across Valcast updates.

### 4.4 Environment Hygiene at Spawn

Before calling `ProcessLink.spawn`, `NativeExtensionHost` constructs a scrubbed environment:
- Strips `DYLD_*`, `LD_*`, `AWS_*`, `OPENAI_*`, `ANTHROPIC_*`, and arbitrary user shell secrets.
- Passes only minimal safe variables (`HOME`, `TMPDIR` pointed at an extension-private scratch dir, `LANG`, `VALCAST_API_VERSION=1`, `VALCAST_EXTENSION_ID=<id>`, `VALCAST_APPEARANCE=dark|light`).
- Applies `sandbox-exec` (or an App Sandbox helper wrapper for `js-worker`) restricting direct filesystem writes to the extension's private cache/temp directory unless explicit file bookmarks are passed per invocation.

---

## 5. Wire Protocol (`ValcastExtensionWire` v1)

Every message is a single JSON object framed with a 4-byte big-endian length header (identical to `PipeFraming`). All types under `Valcast/Features/Extensions/Model/NativeWire.swift` are `Codable & Sendable` and Foundation-only.

### 5.1 Host → Extension Messages (`HostToExtension`)

| Message `type` | Payload | Purpose |
| --- | --- | --- |
| `launch` | `{ sessionId, command, launchType, arguments, preferences, launchContext, appearance, locale }` | Starts a command run. `secret` preferences are **not** sent unless the extension requests a host-proxied credentialed call or holds `keychain` capability. |
| `searchTextChanged` | `{ sessionId, text }` | Live search query when `filtering: false` (debounced at 50 ms on host). |
| `dispatch` | `{ sessionId, handlerId, args }` | Invokes a `{"$fn": "<id>"}` callback (action click, form field change, dropdown pick, selection change). |
| `popNavigation` | `{ sessionId }` | User pressed Escape / Backspace on empty search to pop pushed view. |
| `hostReply` | `{ requestId, ok, result, error }` | Resolves an async `hostRequest` made by the extension. |
| `shutdown` | `{ reason }` | Requests graceful teardown; host waits 500 ms before `SIGTERM` → `SIGKILL`. |

### 5.2 Extension → Host Messages (`ExtensionToHost`)

| Message `type` | Payload | Purpose |
| --- | --- | --- |
| `ready` | `{ apiVersion: 1, extensionVersion }` | First frame sent immediately after spawn; must arrive within 2 s. |
| `render` | `{ sessionId, revision, root: RenderNode }` | Full declarative tree decoded straight into Valcast's existing `RenderTree` / `RenderNode` model! |
| `hostRequest` | `{ requestId, sessionId, method, params }` | Capability-checked RPC to `ExtensionHostBridge` (see §6). |
| `complete` | `{ sessionId, hud?, closePalette? }` | Signals clean exit of a `no-view` command or settled `menu-bar` snapshot. |
| `error` | `{ sessionId, message, recoverable }` | Structured failure rendered cleanly inside `ExtensionScreen` or HUD. |

### 5.3 Declarative UI Reuse (`RenderNode`)

Native extensions emit the **exact same `RenderNode` / `RenderValue` vocabulary** already parsed and rendered by `Features/Extensions/UI/`:
- `List` (+ `List.Section`, `List.Item`, `List.Item.Detail`, `List.Dropdown`)
- `Grid` (+ `Grid.Section`, `Grid.Item`, `Grid.Dropdown`)
- `Detail` (+ Markdown body, `Detail.Metadata` sidebar with tags, links, separators, inline SVG/chart images)
- `Form` (+ `TextField`, `PasswordField`, `TextArea`, `Checkbox`, `Dropdown`, `TagPicker`, `DatePicker`, `FilePicker`)
- `ActionPanel` (+ `Action`, `Action.CopyToClipboard`, `Action.OpenInBrowser`, `Action.Paste`, `Action.Push`, `Action.SubmitForm`, `Action.QuickLook` *(new native primitive!)*, `Action.SendToShelf` *(new native primitive!)*)
- `MenuBarExtra` (+ sections, submenus, shortcuts, icons)

Adding `Action.QuickLook` (passing a user-approved file URL to `QLPreviewPanel.shared()`) and `Action.SendToShelf` (handing files to `ShelfCoordinator.addToFrontmostShelf(urls:)`) gives native extensions first-class integration with Valcast's flagship surfaces while keeping `ExtensionScreen` strictly quarantined inside `Features/Extensions/`.

---

## 6. Capability, Security & Trust Model

Unlike legacy Raycast extensions (all-or-nothing trust), native Valcast extensions operate under **default-deny capabilities** enforced by `CapabilityEnforcer` in the main app.

### 6.1 Capability Catalog

| Capability | Manifest Declaration | Runtime Enforcement |
| --- | --- | --- |
| **Network** | `network: { hosts: ["api.example.com"], methods: ["GET", "POST"] }` | Requests go through `hostRequest("http.fetch")` backed by Valcast's private `.ephemeral` `URLSession`. Host validates exact hostname match (or explicit subdomain), blocks RFC1918 / loopback / link-local / `.local` unless `allowLocalNetwork: true` was explicitly consented, and re-checks every HTTP redirect hop (same policy as `LinkPreviewTarget`). |
| **Extension Keychain** | `keychain: { keys: ["api_token"] }` | Scoped strictly to Keychain service `com.rovapin.valcast.ext.<extensionId>` via `KeychainSecretStore`. An extension can never read Valcast's AI keys, MCP bearer token, or another extension's secrets. |
| **Clipboard** | `clipboard: "none" \| "write-only" \| "read-write"` | `write-only` permits `clipboard.copy` / `clipboard.paste`; `read-write` is explicitly highlighted during consent because it can observe user clipboard contents. |
| **Filesystem** | `filesystem: "none" \| "picker" \| "scoped-read"` | `"picker"` grants access **only** to URLs explicitly picked by the user via `NSOpenPanel` / `NSSavePanel` or dropped onto a Shelf Instant Action (passed as security-scoped bookmarks). `"scoped-read"` restricts reads to user-approved folder bookmarks stored in `extension-grants.json`. Never grants unrestricted `/` or `~` traversal. |
| **Shell / Subprocess** | `shell: "none" \| { binaries: ["/usr/bin/env"] }` | Disabled by default. Only explicit binary paths approved at consent time may execute; arbitrary shell interpolation (`/bin/sh -c`) is disallowed for non-local-dev extensions unless the user confirms an elevated warning dialog. |
| **Storage & Cache** | Implicit (always allowed, private) | Isolated to `Application Support/<bundle-id>/extension-storage/native/<id>.json` and `Caches/<bundle-id>/extensions/<id>/` with a 32 MiB quota per extension. |
| **Valcast Bridge** | `valcast: { sendToShelf?: Bool, quickLook?: Bool }` | Strictly enumerated read/handoff actions mediated by `ExtensionCoordinator`. Never grants access to `AppCore`, `AppSettings`, or `AgentMCP` mutation tools. |

### 6.2 Trust Tiers & Consent Flow

1. **First-Party Signed (`verified-valcast`):** Signed with Valcast's release Ed25519 + ML-DSA-65 key (same trust root as `Scripts/sign-update.swift`). Displays a verified badge in Settings → Extensions; still displays its capability summary on first enable.
2. **Developer ID Signed (`signed-third-party`):** Valid Apple Developer ID signature (`SecStaticCodeCheckValidity`) + notarization ticket on `swift-process` binaries. Displays developer team name and requires explicit capability consent via `DialogController`.
3. **Local / Unsigned Dev (`local-dev`):** Added via **Add from folder** for local development. Clearly labeled "Unverified Local Extension" with an explicit confirmation prompt before first execution.

**Critical Security Invariant:** Capability approvals live in channel-local `extension-grants.json`, which is listed in `SettingsBackupCoverage.deliberatelyExcluded` and has no `SettingsFileKey` and no CloudKit record type. Importing a backup or syncing `settings.json` can **never** silently approve an extension or escalate its capabilities.

---

## 7. Lifecycle, Concurrency & Resource Budgets

Native extensions follow the exact same concurrency and memory discipline documented in [features/extensions.md](features/extensions.md#invariants):

1. **Bounded concurrency:**
   - **Foreground lane:** At most **1** active foreground extension session in the palette. Launching a new command cancels the previous session (`shutdown` + generation increment).
   - **Transient lane:** At most **1** background refresh or `menu-bar` session at `.utility` QoS, serialized through `ExtensionMenuBarManager` / `ExtensionManager`.
2. **Idle process reaping:**
   - `view` commands stay warm for `min(manifest.idleTimeoutSeconds, 30)` seconds after palette dismissal so rapid reopen feels instant, then receive `shutdown` and exit — returning 100% of pages on macOS 27.
   - `no-view` commands and `menu-bar` refreshes terminate immediately once `complete` arrives (with a 60 s hard deadline, matching current `ExtensionMenuBarManager` rules).
3. **Stale reply rejection:** Every session carries a monotonically increasing `generation: UInt64`. Any `render` or `hostRequest` arriving after teardown or generation advance is dropped cleanly without touching UI state.
4. **Settings process compatibility:** `Settings/ExtensionLibrary.swift` scans `extensions/native/*/valcast-extension.json` alongside legacy `package.json` manifests (read-only). Install, update, capability reset, and uninstall continue to flow through `ExtensionCall` to the main app — zero changes required in `SettingsProcessController`.

---

## 8. Concrete First-Party Reference Extension Specifications

To prove the schema, capability model, and UI primitives solve real daily workflows without bloating Valcast's core binary, this RFC defines three concrete first-party extensions:

### 8.1 Fiscalisto (`com.vallepinto.fiscalisto`)

**Purpose:** Fast Mexican tax & CFDI 4.0 invoice companion directly from the Valcast palette and Floating File Shelf — lookup SAT invoices, validate RFC / UUID timbrado, inspect tax breakdowns (Subtotal, IVA 16%, ISR/IVA retenciones, Total), and batch-export expense summaries without opening a browser.

- **Runtime:** `swift-process` (uses native `Foundation.XMLParser` for instant local CFDI 4.0 XML parsing + `PDFKit` preview handoff — zero external dependencies).
- **Commands:**
  - `search-cfdi` (`view`, `List` + `List.Item.Detail`): Search locally indexed or Fiscalisto-synced CFDIs by emisor, RFC, concepto, folio fiscal (UUID), or month; `List.Dropdown` filters by `Recibidos` / `Emitidos` / `Sin conciliar`. Primary actions: `Action.CopyToClipboard` (UUID / RFC / Total), `Action.QuickLook` (opens PDF/XML in native `⌘Y` Quick Look), `Action.SendToShelf` (drops PDF + XML pair onto Valcast Shelf for email/accountant handoff).
  - `inspect-xml` (`view` + Phase 2 `shelf-action`): Parse one or more dropped `.xml` CFDI 4.0 files locally, verify structure & totals, and summarize tax withholdings in a `Detail` + `Detail.Metadata` view.
  - `validate-rfc` (`no-view` with argument `rfc`): Offline SAT RFC syntax + homoclave check digit validation with instant HUD pill result (`Valid RFC · Persona Moral`).
- **Preferences:**
  - `api_token` (`type: "secret"` → Keychain)
  - `workspace_rfc` (`type: "textfield"`, optional default RFC filter)
- **Declared Capabilities (Least Privilege):**
  - `network`: `{ hosts: ["api.fiscalisto.mx"], methods: ["GET", "POST"], allowLocalNetwork: false }`
  - `keychain`: `{ keys: ["api_token"] }`
  - `clipboard`: `"write-only"`
  - `filesystem`: `"picker"` (only user-picked or Shelf-dropped `.xml`/`.pdf` files)
  - `shell`: `"none"`
  - `valcast`: `{ quickLook: true, sendToShelf: true }`

### 8.2 Mailroom (`com.vallepinto.mailroom`)

**Purpose:** Keyboard-first email triage, thread search, and attachment dispatch from the palette and menu bar — built for zero-latency inbox clearing without keeping a heavy Electron mail client focused.

- **Runtime:** `swift-process` (native Swift async networking through host-proxied `http.fetch` + local SQLite FTS5 cache inside the extension's private cache directory).
- **Commands:**
  - `inbox` (`view`, `List` + `List.Item.Detail` Markdown preview): Shows unread and starred threads with `List.Dropdown` account/mailbox filter. Shortcuts via `ActionPanel`: Archive (`⌘E`), Mark Read (`⇧⌘U`), Snooze (`⌘S`), Reply (`⌘R` → pushes `Form` view), Copy Thread Link, and **Send Attachments to Shelf** (`Action.SendToShelf`).
  - `compose` (`view`, `Form`): Quick compose / reply form (`To`, `Subject`, `Body` text area, `FilePicker` attachments) with `storeValue` draft preservation.
  - `unread-badge` (`menu-bar`, `interval: "5m"`, `disabledByDefault: true`): Native `NSStatusItem` showing unread count + top 5 recent threads with one-click Mark Read or Open in Mailroom; exits immediately after snapshot settles.
- **Preferences:**
  - `oauth_session` (`type: "secret"` → managed via `ExtensionSignInSession` `ASWebAuthenticationSession` + extension Keychain)
  - `default_account` (`type: "textfield"`)
- **Declared Capabilities (Least Privilege):**
  - `network`: `{ hosts: ["api.mailroom.app"], methods: ["GET", "POST", "PATCH"], allowLocalNetwork: false }`
  - `keychain`: `{ keys: ["oauth_access_token", "oauth_refresh_token"] }`
  - `clipboard`: `"write-only"`
  - `filesystem`: `"picker"` (only attachments explicitly chosen via `Form.FilePicker` or saved via save dialog)
  - `shell`: `"none"`
  - `notifications`: `false` (uses Valcast HUD/toast feedback; no unsolicited system notification spam)
  - `valcast`: `{ quickLook: true, sendToShelf: true }`

### 8.3 Banxico (`com.vallepinto.banxico`)

**Purpose:** Official Banco de México (SIE API) financial reference inside Valcast — authoritative USD/MXN FIX exchange rate, Diario Oficial de la Federación (DOF) payment rate, UDI value, TIIE 28d/91d, and CETES 28d yields, with instant MXN ↔ USD / UDI conversion and a minimal menu-bar ticker.

- **Runtime:** `swift-process` (or `js-worker` — Banxico needs zero filesystem and zero shell, making it an ideal proof-of-concept for both runtime tiers!).
- **Commands:**
  - `rates` (`view`, `List` + `Detail.Metadata` + inline SVG sparkline): Displays today's official Banxico series (`SF43718` FIX, `SF60653` DOF, `SP68257` UDI, `SF43783` TIIE 28d, `SF43936` CETES 28d) with 30-day delta, publication date, and inline amount conversion when the optional `amount` argument is passed (e.g., `banxico 1500` → shows MXN equivalent at official FIX and DOF rates, copyable with `↵`).
  - `menu-ticker` (`menu-bar`, `interval: "30m"`, `disabledByDefault: true`): Compact menu-bar readout (`$17.42 FIX`) with dropdown showing all tracked series and 1-click copy.
  - `copy-fix` (`no-view`): Copies the latest official USD/MXN FIX rate (cached for 1 hour in extension cache to respect Banxico SIE rate limits) and shows a Valcast HUD pill (`Copied FIX: 17.4215 MXN`).
- **Preferences:**
  - `sie_api_token` (`type: "secret"` → Keychain; passed as `Bmx-Token` header by the extension via host-proxied `http.fetch`)
  - `default_series` (`type: "dropdown"`)
- **Declared Capabilities (Least Privilege):**
  - `network`: `{ hosts: ["www.banxico.org.mx"], methods: ["GET"], allowLocalNetwork: false }`
  - `keychain`: `{ keys: ["sie_api_token"] }`
  - `clipboard`: `"write-only"`
  - `filesystem`: `"none"`
  - `shell`: `"none"`
  - `notifications`: `false`

Notice how strict Banxico's capability footprint is: **one read-only HTTPS host (`www.banxico.org.mx`), one Keychain token, write-only clipboard, zero filesystem, zero shell.** Even if compromised, it cannot read files, spawn processes, exfiltrate data to another host, or inspect the clipboard.

---

## 9. Phased Implementation Plan & Verification Strategy

To keep every PR small, reviewable, and verifiable with Valcast's standalone Swift harnesses (`./Scripts/run-tests.sh`), rollout proceeds in four phases:

### Phase 0 — Pure Models & Policy Harnesses (Zero Runtime Risk)
- Add Foundation-only models under `Valcast/Features/Extensions/Model/`:
  - `NativeExtensionManifest.swift` (`valcast-extension.json` parser & validator)
  - `ExtensionCapabilityPolicy.swift` (capability matching, host allowlist & redirect check, consent diffing across version upgrades)
  - `NativeExtensionWire.swift` (`HostToExtension` / `ExtensionToHost` `Codable & Sendable` envelopes wrapping existing `RenderNode`)
- Add standalone harness `Tests/NativeExtensionTests.swift` verifying manifest parsing, capability denial by default, upgrade escalation detection, and wire round-trips — plus confirming zero AppKit/SwiftUI imports under `Model/`.

### Phase 1 — Out-of-Process Host & Capability Enforcement
- Implement `NativeExtensionHost.swift` under `Valcast/Features/Extensions/Service/` using `ProcessLink` + `PipeFraming`, environment scrubbing, idle reaping, and generation checks.
- Wire `ExtensionCapabilityGrantStore.swift` (excluded from `SettingsBackupCoverage` and `SettingsFileSchema`, tested in `SettingsBackupTests` & `SettingsFileTests`).
- Route `Action.QuickLook` and `Action.SendToShelf` through `ExtensionCoordinator` while keeping `ExtensionScreen` quarantined.
- Teach `ExtensionCatalog` and `ExtensionLibrary` to discover `extensions/native/*/valcast-extension.json` alongside legacy Raycast extensions with zero changes to `SettingsProcessController`.

### Phase 2 — External `ValcastExtensionKit` Swift SDK & Reference Extensions
- Publish a lightweight external SwiftPM package (`ValcastExtensionKit`) for extension authors — **never imported by Valcast itself** (preserving Valcast's zero third-party dependency invariant).
- Ship **Banxico** first (smallest capability surface: single read-only host + Keychain token) as the end-to-end reference validation, followed by **Fiscalisto** (`picker` bookmarks + `Action.QuickLook` + `Action.SendToShelf`) and **Mailroom** (`menu-bar` + `Form` + OAuth).

### Phase 3 — Optional `js-worker` & Extended Surfaces
- Move JS script extensions into a dedicated out-of-process `ValcastExtWorker` bundle so third-party JS gains the same crash, TCC, and macOS 27 memory isolation as `swift-process`.
- Evaluate Phase 2 hooks (`shelf-action` drop targets and `notch-status` read-only tiles) once `swift-process` stability and memory budgets are proven in production releases.

---

## 10. Open Questions for Review

1. **Seatbelt vs Helper App Sandbox for `swift-process`:** Should unsigned `local-dev` binaries run without Seatbelt (developer convenience) while downloaded third-party binaries always run under a generated Seatbelt read-only profile unless explicitly granted scoped paths?
2. **Universal Binary Enforcement:** Should `ExtensionCatalog.installNative` reject single-architecture (`arm64`-only) binaries on Intel Macs with an explicit architecture error message before spawn, mirroring `Scripts/check-archs.sh`? (Proposed: **Yes**, inspect Mach-O fat/thin headers purely in Swift before launch.)
3. **Distribution & Updates:** Should first-party native extensions (`Banxico`, `Fiscalisto`, `Mailroom`) be distributed via signed GitHub Release tarballs referenced from a static JSON index on `valcast.vallepinto.com`, avoiding any dynamic backend service? (Proposed: **Yes** — static signed manifest + Ed25519 verification, zero telemetry, zero servers to maintain.)
