export interface ExtensionCommandSpec {
  name: string;
  title: string;
  subtitle: string;
  mode: 'view' | 'no-view' | 'menu-bar';
  trigger: string;
}

export interface ExtensionCapabilityRow {
  label: string;
  value: string;
  policy: 'scoped' | 'denied';
}

export interface ExtensionPreviewRow {
  title: string;
  subtitle: string;
  accessory: string;
  statusTone?: 'ok' | 'warn' | 'neutral';
}

export interface ValcastExtensionShowcaseItem {
  slug: 'fiscalisto-sat' | 'mailroom-pulse' | 'banxico-fx';
  id: string;
  name: string;
  badge: string;
  tagline: string;
  summary: string;
  runtimeLabel: string;
  idleTimeoutSeconds: number;
  repoPath: string;
  commands: ExtensionCommandSpec[];
  capabilities: ExtensionCapabilityRow[];
  previewHeader: string;
  previewPlaceholder: string;
  previewRows: ExtensionPreviewRow[];
  previewFooter: string;
  manifestJson: string;
}

export const NATIVE_EXTENSION_GUARANTEES = [
  {
    code: '01',
    title: 'Process & TCC Isolation',
    body: 'Runs out-of-process over framed stdio pipes—never inside Valcast’s main process and never inheriting Accessibility, Screen Recording, or Full Disk Access grants.',
  },
  {
    code: '02',
    title: 'Default-Deny Capabilities',
    body: 'Every network host, HTTP verb, Keychain key, and file picker scope is declared up front in valcast-extension.json. Omitted capabilities are hard-denied by the host.',
  },
  {
    code: '03',
    title: 'Zero Dirty-Page Drift',
    body: 'View processes reap cleanly after their idle timeout and menu-bar refreshes exit immediately once settled, returning 100% of heap pages to macOS.',
  },
] as const;

export const FIRST_PARTY_EXTENSIONS: ValcastExtensionShowcaseItem[] = [
  {
    slug: 'fiscalisto-sat',
    id: 'com.vallepinto.fiscalisto',
    name: 'Fiscalisto SAT',
    badge: 'SAT · CFDI 4.0',
    tagline: 'Mexican SAT compliance status, offline RFC check-digit validation & CFDI search.',
    summary:
      'Validate Persona Física and Persona Moral RFCs offline using the official SAT Anexo 20 mod-11 check digit, inspect 32-D / 69-B / e.firma status over /v1, and hand PDF + XML invoice pairs straight to Quick Look or Valcast Shelf.',
    runtimeLabel: 'js-worker / swift-process · apiVersion 1',
    idleTimeoutSeconds: 15,
    repoPath: 'examples/extensions/fiscalisto-sat',
    commands: [
      {
        name: 'sat-status',
        title: 'Fiscalisto SAT Quick Status',
        subtitle: '32-D · 69-B · e.firma · Sync Health',
        mode: 'view',
        trigger: '↵ Open',
      },
      {
        name: 'validate-rfc',
        title: 'Validate Mexican RFC',
        subtitle: 'Offline syntax, calendar date & mod-11 check digit',
        mode: 'no-view',
        trigger: 'HUD Pill',
      },
      {
        name: 'search-cfdi',
        title: 'Search SAT CFDIs',
        subtitle: 'Centavo-exact IVA/ISR totals · Quick Look · Shelf',
        mode: 'view',
        trigger: '⌘Y / Shelf',
      },
    ],
    capabilities: [
      { label: 'Network', value: 'https://api.fiscalisto.mx (GET, POST)', policy: 'scoped' },
      { label: 'Keychain', value: 'api_token (extension-scoped only)', policy: 'scoped' },
      { label: 'Clipboard', value: 'write-only (never reads clipboard)', policy: 'scoped' },
      { label: 'Filesystem', value: 'picker (user-picked .xml / .pdf only)', policy: 'scoped' },
      { label: 'Valcast Bridge', value: 'Action.QuickLook + Action.SendToShelf', policy: 'scoped' },
      { label: 'Shell / Local Net', value: 'none · RFC1918 blocked', policy: 'denied' },
    ],
    previewHeader: 'Fiscalisto SAT · SAT970701NN3',
    previewPlaceholder: 'Filter SAT compliance checks or type RFC…',
    previewRows: [
      {
        title: 'Opinión de Cumplimiento (32-D)',
        subtitle: 'Positiva · Verified 2026-12-20',
        accessory: 'Positiva',
        statusTone: 'ok',
      },
      {
        title: 'Lista Negra SAT (69-B / EFOS)',
        subtitle: 'Zero observations across counterparties',
        accessory: 'Clean',
        statusTone: 'ok',
      },
      {
        title: 'Vigencia e.firma (FIEL)',
        subtitle: 'Expires 2027-05-16 · Auto-reminder armed',
        accessory: '142d left',
        statusTone: 'neutral',
      },
      {
        title: 'Bóveda CFDI 4.0',
        subtitle: '5 sin conciliar · $1,160.00 MXN latest CFDI',
        accessory: '⌘Y Preview',
        statusTone: 'warn',
      },
    ],
    previewFooter: '↵ Copy RFC · ⌘Y Quick Look PDF · ⇧⌘S Send PDF + XML to Shelf',
    manifestJson: `{
  "$schema": "https://valcast.vallepinto.com/schemas/extension-v1.json",
  "apiVersion": 1,
  "id": "com.vallepinto.fiscalisto",
  "name": "Fiscalisto SAT",
  "version": "1.0.0",
  "runtime": { "kind": "js-worker", "entrypoint": "src/index.mjs", "idleTimeoutSeconds": 15 },
  "capabilities": {
    "network": { "hosts": ["api.fiscalisto.mx"], "methods": ["GET", "POST"], "allowLocalNetwork": false },
    "keychain": { "keys": ["api_token"] },
    "clipboard": "write-only",
    "filesystem": "picker",
    "shell": "none",
    "notifications": false,
    "valcast": { "quickLook": true, "sendToShelf": true }
  },
  "preferences": [
    { "name": "api_token", "title": "Fiscalisto API Token", "type": "secret", "required": true },
    { "name": "workspace_rfc", "title": "Default Workspace RFC", "type": "textfield", "required": false }
  ],
  "commands": [
    { "name": "sat-status", "title": "Fiscalisto SAT Quick Status", "mode": "view" },
    { "name": "validate-rfc", "title": "Validate Mexican RFC", "mode": "no-view" },
    { "name": "search-cfdi", "title": "Search SAT CFDIs", "mode": "view" }
  ]
}`,
  },
  {
    slug: 'mailroom-pulse',
    id: 'com.vallepinto.mailroom',
    name: 'Mailroom Pulse',
    badge: 'Deliverability · Queues',
    tagline: 'Instant domain SPF/DKIM/DMARC reputation and sending-queue pulse from the palette.',
    summary:
      'Keep transactional and broadcast domains healthy without leaving your keyboard. Surfaces bounce/complaint threshold alerts, auto-paused queues, p95 delivery latency, and an optional 5-minute menu-bar ticker with zero filesystem or shell access.',
    runtimeLabel: 'js-worker / swift-process · apiVersion 1',
    idleTimeoutSeconds: 15,
    repoPath: 'examples/extensions/mailroom-pulse',
    commands: [
      {
        name: 'domain-pulse',
        title: 'Mailroom Domain Health',
        subtitle: 'SPF · DKIM · DMARC · Bounce & Complaint Rates',
        mode: 'view',
        trigger: '↵ Open',
      },
      {
        name: 'queue-pulse',
        title: 'Mailroom Sending Queue Pulse',
        subtitle: 'Queued · Deferred · p95 Latency · Auto-Pause',
        mode: 'view',
        trigger: '↵ Open',
      },
      {
        name: 'health-ticker',
        title: 'Mailroom Deliverability Ticker',
        subtitle: 'Compact NSStatusItem badge (5m interval)',
        mode: 'menu-bar',
        trigger: '5m Refresh',
      },
    ],
    capabilities: [
      { label: 'Network', value: 'https://api.mailroom.app (GET only)', policy: 'scoped' },
      { label: 'Keychain', value: 'api_token (extension-scoped only)', policy: 'scoped' },
      { label: 'Clipboard', value: 'write-only (copy summary)', policy: 'scoped' },
      { label: 'Filesystem', value: 'none (zero disk access)', policy: 'denied' },
      { label: 'Shell / Local Net', value: 'none · RFC1918 blocked', policy: 'denied' },
      { label: 'Notifications', value: 'false (HUD / menu-bar only)', policy: 'denied' },
    ],
    previewHeader: 'Mailroom · Domain & Queue Pulse',
    previewPlaceholder: 'Filter sending domains or queues…',
    previewRows: [
      {
        title: 'mail.fiscalisto.mx',
        subtitle: 'SPF PASS · DKIM PASS · DMARC PASS · 0.35% bounce',
        accessory: 'Healthy',
        statusTone: 'ok',
      },
      {
        title: 'transactional-mx (Queue)',
        subtitle: '12 queued · 0 deferred · 4,810 delivered / 1h',
        accessory: 'p95 380ms',
        statusTone: 'ok',
      },
      {
        title: 'promo.example.com',
        subtitle: 'DMARC missing · 5.40% bounce · Auto-paused',
        accessory: 'Critical',
        statusTone: 'warn',
      },
      {
        title: 'broadcast-promo (Queue)',
        subtitle: '640 queued · 95 deferred · Bounce threshold',
        accessory: 'PAUSED',
        statusTone: 'warn',
      },
    ],
    previewFooter: '↵ Copy Health Summary · ⌘O Open in Mailroom · Menu Bar: Mailroom !2',
    manifestJson: `{
  "$schema": "https://valcast.vallepinto.com/schemas/extension-v1.json",
  "apiVersion": 1,
  "id": "com.vallepinto.mailroom",
  "name": "Mailroom Pulse",
  "version": "1.0.0",
  "runtime": { "kind": "js-worker", "entrypoint": "src/index.mjs", "idleTimeoutSeconds": 15 },
  "capabilities": {
    "network": { "hosts": ["api.mailroom.app"], "methods": ["GET"], "allowLocalNetwork": false },
    "keychain": { "keys": ["api_token"] },
    "clipboard": "write-only",
    "filesystem": "none",
    "shell": "none",
    "notifications": false
  },
  "preferences": [
    { "name": "api_token", "title": "Mailroom API Token", "type": "secret", "required": true },
    { "name": "default_domain", "title": "Primary Sending Domain", "type": "textfield", "required": false }
  ],
  "commands": [
    { "name": "domain-pulse", "title": "Mailroom Domain Health", "mode": "view" },
    { "name": "queue-pulse", "title": "Mailroom Sending Queue Pulse", "mode": "view" },
    { "name": "health-ticker", "title": "Mailroom Deliverability Ticker", "mode": "menu-bar", "interval": "5m" }
  ]
}`,
  },
  {
    slug: 'banxico-fx',
    id: 'com.vallepinto.banxico',
    name: 'Banxico FX & UDI',
    badge: 'FIX · DOF · UDI',
    tagline: 'Official Banco de México SIE rates with exact integer/centavo conversion and offline fallback.',
    summary:
      'Smallest possible capability footprint: one read-only HTTPS host (www.banxico.org.mx), one Keychain token, zero filesystem, zero shell. Converts USD ↔ MXN and UDI ↔ MXN in exact scaled BigInt centavos with graceful holiday N/E and offline cache handling.',
    runtimeLabel: 'js-worker / swift-process · apiVersion 1',
    idleTimeoutSeconds: 15,
    repoPath: 'examples/extensions/banxico-fx',
    commands: [
      {
        name: 'rates',
        title: 'Banxico Exchange Rates & UDI',
        subtitle: 'FIX · DOF · UDI · TIIE 28d · CETES 28d + Converter',
        mode: 'view',
        trigger: 'banxico 1500',
      },
      {
        name: 'copy-fix',
        title: 'Copy Official USD/MXN FIX',
        subtitle: 'Copies latest SF43718 rate + HUD pill',
        mode: 'no-view',
        trigger: 'HUD Pill',
      },
      {
        name: 'menu-ticker',
        title: 'USD/MXN FIX Ticker',
        subtitle: 'Minimal menu-bar readout (30m interval)',
        mode: 'menu-bar',
        trigger: '30m Refresh',
      },
    ],
    capabilities: [
      { label: 'Network', value: 'https://www.banxico.org.mx (GET only)', policy: 'scoped' },
      { label: 'Keychain', value: 'sie_api_token (Bmx-Token header)', policy: 'scoped' },
      { label: 'Clipboard', value: 'write-only (copy rate / result)', policy: 'scoped' },
      { label: 'Filesystem', value: 'none (zero disk access)', policy: 'denied' },
      { label: 'Shell / Local Net', value: 'none · RFC1918 blocked', policy: 'denied' },
      { label: 'Notifications', value: 'false (HUD / menu-bar only)', policy: 'denied' },
    ],
    previewHeader: 'Banxico · FIX & UDI (amount: 1500)',
    previewPlaceholder: 'Filter series or enter amount (e.g. 1500)…',
    previewRows: [
      {
        title: '1500 USD → $26,132.25 MXN',
        subtitle: 'USD / MXN FIX (SF43718 · 17.4215 MXN · exact centavos)',
        accessory: '2026-12-24',
        statusTone: 'ok',
      },
      {
        title: '1500 MXN → US$86.10 USD',
        subtitle: 'Inverse FIX conversion · Half-up BigInt rounding',
        accessory: 'SF43718',
        statusTone: 'neutral',
      },
      {
        title: 'Valor de la UDI (SP68257)',
        subtitle: '500 UDI → $4,157.26 MXN · 6-decimal precision',
        accessory: '8.314521 MXN',
        statusTone: 'ok',
      },
      {
        title: 'TIIE 28d / CETES 28d',
        subtitle: 'SF43783 & SF43936 · Skips holiday N/E sentinels',
        accessory: 'Live SIE',
        statusTone: 'neutral',
      },
    ],
    previewFooter: '↵ Copy MXN Result · Exact BigInt Centavos · Automatic Offline Cache Fallback',
    manifestJson: `{
  "$schema": "https://valcast.vallepinto.com/schemas/extension-v1.json",
  "apiVersion": 1,
  "id": "com.vallepinto.banxico",
  "name": "Banxico FX & UDI",
  "version": "1.0.0",
  "runtime": { "kind": "js-worker", "entrypoint": "src/index.mjs", "idleTimeoutSeconds": 15 },
  "capabilities": {
    "network": { "hosts": ["www.banxico.org.mx"], "methods": ["GET"], "allowLocalNetwork": false },
    "keychain": { "keys": ["sie_api_token"] },
    "clipboard": "write-only",
    "filesystem": "none",
    "shell": "none",
    "notifications": false
  },
  "preferences": [
    { "name": "sie_api_token", "title": "Banxico SIE Token", "type": "secret", "required": true },
    { "name": "series", "title": "Default Series", "type": "dropdown", "default": "SF43718" }
  ],
  "commands": [
    { "name": "rates", "title": "Banxico Exchange Rates & UDI", "mode": "view" },
    { "name": "copy-fix", "title": "Copy Official USD/MXN FIX", "mode": "no-view" },
    { "name": "menu-ticker", "title": "USD/MXN FIX Ticker", "mode": "menu-bar", "interval": "30m" }
  ]
}`,
  },
];
