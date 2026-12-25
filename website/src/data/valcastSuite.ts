export type StackPreset = 'all' | 'dev' | 'creator' | 'minimal';

export interface CompetitorItem {
  id: string;
  index: string;
  category: 'Core' | 'Capture' | 'Automation' | 'Utilities' | 'System';
  valcastModule: string;
  competitor: string;
  sizeMB: number;
  measuredLocally?: boolean;
  priceLabel: string;
  oneTimeUSD: number;
  annualUSD: number;
  /** Optional renewal cost starting in year 2 (e.g., CleanShot X optional updates). */
  renewalFromYear2USD?: number;
  presets: Exclude<StackPreset, 'all'>[];
  valcastHighlights: string;
  parityNote: string;
}

export const VALCAST_STATS = {
  version: 'v0.18.1',
  installedMB: 31,
  downloadMB: 17.3,
  universalDownloadMB: 31.7,
  idleRamMB: 35,
  paletteOpenMs: 24,
  launchMs: 968,
  toolboxToolCount: 22,
  replacedAppCount: 20,
} as const;

export const COMPETITORS: CompetitorItem[] = [
  {
    id: 'raycast',
    index: '01',
    category: 'Core',
    valcastModule: 'Launcher, AI, Local MCP & iCloud Sync',
    competitor: 'Raycast Pro',
    sizeMB: 105,
    priceLabel: '$96/yr',
    oneTimeUSD: 0,
    annualUSD: 96,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Fuzzy apps, Spotlight + FSEvents content search, ⌘Y Quick Look, Raycast Store extensions in native JavaScriptCore, built-in Local Agent MCP server (20 tools), Apple Intelligence + BYOK AI, free iCloud Sync & .rayconfig import.',
    parityNote: 'Full launcher + MCP + extensions, $0 sync & BYOK AI',
  },
  {
    id: 'cleanshot',
    index: '02',
    category: 'Capture',
    valcastModule: 'All-in-One Capture, Scrolling & Annotate',
    competitor: 'CleanShot X',
    sizeMB: 70,
    measuredLocally: true,
    priceLabel: '$35 + $19/yr',
    oneTimeUSD: 35,
    annualUSD: 0,
    renewalFromYear2USD: 19,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'All-in-One Capture (⌘⇧5 adjustable frame with Screenshot, OCR Text, Scrolling, MP4, GIF), Quick Access hover card, Annotate + 15-gradient Background Studio, irreversible redactions, OCR link Open HUD, row-aligned Scrolling Capture, recording countdown + mic/system audio mixing & Pinned windows.',
    parityNote: 'All-in-One ⌘⇧5, Scrolling & Annotate without cloud lock-in',
  },
  {
    id: 'hazel',
    index: '03',
    category: 'Automation',
    valcastModule: 'Automated Folder Rules',
    competitor: 'Hazel 6',
    sizeMB: 46,
    measuredLocally: true,
    priceLabel: '$42 one-time',
    oneTimeUSD: 42,
    annualUSD: 0,
    presets: ['dev', 'creator'],
    valcastHighlights:
      'Live FSEvents + adaptive 60s scheduler, dwell delays (Immediately to 7 days), Spotlight last-used & unopened predicates, chained multi-action pipelines (move, rename, tag, archive, trash), live dry-run preview with countdowns, Run Now, Pause/Resume & full Undo.',
    parityNote: 'Rule delays, dry-run preview & Undo built in',
  },
  {
    id: 'numi',
    index: '04',
    category: 'Utilities',
    valcastModule: 'Natural-Language Scratchpad Calc',
    competitor: 'Numi',
    sizeMB: 45,
    measuredLocally: true,
    priceLabel: '$20 one-time',
    oneTimeUSD: 20,
    annualUSD: 0,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Pixel-matched matte monospace canvas, variables, percentages, live fiat & crypto exchange rates, units, CSS px/em/rem, dates & timezones, color conversions, block sum/avg, mixed-currency Total:, multi-sheet search & menu bar popover.',
    parityNote: 'Pixel-for-pixel canvas + live rates, no paywall',
  },
  {
    id: 'mactoolbox',
    index: '05',
    category: 'Utilities',
    valcastModule: '22-Tool Offline Native Toolbox',
    competitor: 'MacToolbox',
    sizeMB: 25,
    priceLabel: '$19 one-time',
    oneTimeUSD: 19,
    annualUSD: 0,
    presets: ['dev', 'creator'],
    valcastHighlights:
      '100% on-device studio: JSON/CSV, JWT, Base64/URL, Hashes, UUID/Password, Timestamp, Regex, Link Cleaner, QR/Wi-Fi QR, Vision Remove Background & Auto-Blur Faces, Strip EXIF, Image Convert/Resize, PDF Merge/Split/Lock/OCR, Apple networkQuality Speed Test, Batch Rename + Undo, MP4 Compress, Audio Extract, Video→GIF & Speech→SRT.',
    parityNote: '22 native Apple Vision/PDFKit/AVFoundation tools',
  },
  {
    id: 'bartender',
    index: '06',
    category: 'System',
    valcastModule: 'Menu Bar Manager',
    competitor: 'Bartender 7',
    sizeMB: 53,
    priceLabel: '$20 one-time',
    oneTimeUSD: 20,
    annualUSD: 0,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Visual layout editor in Settings, Hidden & Always-Hidden sections, native in-place expansion (default) or floating panel for notched displays, single-item move with real right-click forwarding & Search Menu Bar Icons.',
    parityNote: 'Visual layout editor + native in-place expand',
  },
  {
    id: 'swish',
    index: '07',
    category: 'System',
    valcastModule: 'Trackpad Window Gestures & Rooms',
    competitor: 'Swish',
    sizeMB: 23,
    measuredLocally: true,
    priceLabel: '$16 one-time',
    oneTimeUSD: 16,
    annualUSD: 0,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Titlebar & modifier trackpad swipes/pinches, ⇧ Shift Secondary (thirds, two-thirds, top/bottom halves, contextual quarters, ⇧+pinch quit), ⌃ Control General (close, fullscreen, spaces, hide) plus 35 keyboard window commands & saved Workspace Rooms.',
    parityNote: 'Composable modifiers + 35 keyboard tiling actions',
  },
  {
    id: 'paste',
    index: '08',
    category: 'Core',
    valcastModule: 'Clipboard History & Paste as Typing',
    competitor: 'Paste',
    sizeMB: 165,
    priceLabel: '$30/yr',
    oneTimeUSD: 0,
    annualUSD: 30,
    presets: ['dev', 'creator'],
    valcastHighlights:
      'Local text, image & file history, Paste as Typing (for fields that block paste events), Paste Sequentially, ⌘P filter, ⌘Y Quick Look, out-of-process Vision OCR search, JSON/case/trim transforms & Keychain exclusions.',
    parityNote: 'Local-only privacy + Paste as Typing, $0 forever',
  },
  {
    id: 'textexpander',
    index: '09',
    category: 'Core',
    valcastModule: 'Snippets & Dynamic Expansion',
    competitor: 'TextExpander',
    sizeMB: 120,
    priceLabel: '$60/yr',
    oneTimeUSD: 0,
    annualUSD: 60,
    presets: ['dev'],
    valcastHighlights:
      'Instant keyword expansion across apps with dynamic date, clipboard & cursor placeholders, Markdown formatting, private iCloud Sync & opt-in keystroke safety.',
    parityNote: 'Unlimited snippets synced via Apple iCloud',
  },
  {
    id: 'superwhisper',
    index: '10',
    category: 'Core',
    valcastModule: 'On-Device Voice Dictation',
    competitor: 'Superwhisper Pro',
    sizeMB: 88,
    priceLabel: '$85/yr',
    oneTimeUSD: 0,
    annualUSD: 85,
    presets: ['creator'],
    valcastHighlights:
      'Hold-to-talk hotkey dictation backed by Apple on-device speech recognition with instant text injection into any focused app and zero cloud audio uploads.',
    parityNote: '100% local speech, zero monthly quota',
  },
  {
    id: 'dropover',
    index: '11',
    category: 'Automation',
    valcastModule: 'Floating Shelf & Instant Actions',
    competitor: 'Dropover Pro',
    sizeMB: 89,
    measuredLocally: true,
    priceLabel: '$8 one-time',
    oneTimeUSD: 8,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'Cross-Space floating file shelf with shake-to-summon, fan-out Instant Actions (AirDrop, ZIP, Resize, Remove Background, Vision OCR, Combine PDF), pinned shelves across relaunches & Liquid Glass File Preview.',
    parityNote: 'Fan-out Instant Actions + Notch drop target',
  },
  {
    id: 'soundsource',
    index: '12',
    category: 'System',
    valcastModule: 'Audio Switcher & Per-App Sound Mixer',
    competitor: 'SoundSource',
    sizeMB: 35,
    priceLabel: '$39 one-time',
    oneTimeUSD: 39,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'Instant output/input device switching, Core Audio per-app volume mixer inside the Notch Sound page, global microphone mute hotkey & floating muted badge with hover Unmute.',
    parityNote: 'Core Audio per-app process taps + mute HUD',
  },
  {
    id: 'airbuddy',
    index: '13',
    category: 'System',
    valcastModule: 'Bluetooth Battery & Quick Connect',
    competitor: 'AirBuddy 3',
    sizeMB: 38,
    priceLabel: '$20 one-time',
    oneTimeUSD: 20,
    annualUSD: 0,
    presets: ['minimal'],
    valcastHighlights:
      'Non-focus-stealing menu bar panel with circular battery rings and one-click connect/disconnect for AirPods, headphones, mice & keyboards.',
    parityNote: 'Native CoreBluetooth & IOBluetooth telemetry',
  },
  {
    id: 'alcove',
    index: '14',
    category: 'System',
    valcastModule: 'Notch Dynamic Island, AI Agents & DDC',
    competitor: 'Alcove',
    sizeMB: 15,
    priceLabel: '$15 one-time',
    oneTimeUSD: 15,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'MacBook Notch pill with AI Agents (Claude Code, Codex & zero-hook T3 Code threads), Now Playing + synced LRCLIB lyrics, DDC/CI external monitor controls, mic call indicator, download/screenshot flashes & optional Liquid Glass.',
    parityNote: 'AI Agents + Lyrics + DDC/CI displays in one island',
  },
  {
    id: 'colorslurp',
    index: '15',
    category: 'Capture',
    valcastModule: 'System Color Picker & History',
    competitor: 'ColorSlurp Pro',
    sizeMB: 15,
    priceLabel: '$20/yr',
    oneTimeUSD: 0,
    annualUSD: 20,
    presets: ['dev', 'creator'],
    valcastHighlights:
      'Native NSColorSampler pixel loupe with searchable two-column swatch history and instant 1-click copy in Hex, RGBA, HSL, Oklch & SwiftUI Color.',
    parityNote: 'All 5 modern color formats unlocked',
  },
  {
    id: 'keystroke',
    index: '16',
    category: 'Capture',
    valcastModule: 'Live Keystroke Overlay',
    competitor: 'Keystroke Pro',
    sizeMB: 20,
    priceLabel: '$15 one-time',
    oneTimeUSD: 15,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'Crisp on-screen keycap visualizer for screencasts, live demos & tutorials with custom screen corner, fade timing & full shadow padding.',
    parityNote: 'Pairs directly with built-in Screen Recording',
  },
  {
    id: 'istat',
    index: '17',
    category: 'System',
    valcastModule: 'Menu Bar System Stats',
    competitor: 'iStat Menus 7',
    sizeMB: 24,
    priceLabel: '$12 one-time',
    oneTimeUSD: 12,
    annualUSD: 0,
    presets: ['dev'],
    valcastHighlights:
      'Live CPU, memory pressure, network up/down throughput, disk I/O & battery adapter wattage right inside your menu bar.',
    parityNote: 'Lightweight Mach/IOKit sampling',
  },
  {
    id: 'daisydisk',
    index: '18',
    category: 'Automation',
    valcastModule: 'Disk Usage Sunburst & Treemap',
    competitor: 'DaisyDisk',
    sizeMB: 15,
    priceLabel: '$10 one-time',
    oneTimeUSD: 10,
    annualUSD: 0,
    presets: ['dev', 'minimal'],
    valcastHighlights:
      'APFS-aware sunburst & treemap visualizer with hard-link/clone deduplication, purgeable space readout & drag-to-Collector Trash staging.',
    parityNote: 'Sunburst + Treemap + APFS clone awareness',
  },
  {
    id: 'caffeine',
    index: '19',
    category: 'System',
    valcastModule: 'Keep Awake (Caffeine & Closed-Lid)',
    competitor: 'Lungo / Amphetamine',
    sizeMB: 7,
    measuredLocally: true,
    priceLabel: '$5 one-time',
    oneTimeUSD: 5,
    annualUSD: 0,
    presets: ['dev', 'minimal'],
    valcastHighlights:
      'Persistent sessions that survive updates & relaunches, menu bar cup with countdown, closed-lid clamshell mode via privileged SMAppService XPC helper, app/power/display/download/schedule triggers & battery floor guard.',
    parityNote: 'Persistent sessions + closed-lid helper + triggers',
  },
  {
    id: 'system-pack',
    index: '20',
    category: 'System',
    valcastModule: 'Keyboard Clean, Scroll, Browser Router & System Actions',
    competitor: 'KeyboardCleanTool + LinearMouse + Velja + AppCleaner',
    sizeMB: 50,
    priceLabel: 'Free (4 daemons)',
    oneTimeUSD: 0,
    annualUSD: 0,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Pure-black multi-display Keyboard Clean wipe mode, per-device mouse scroll tuning, smart default-browser URL rules, idle-app auto-quitter, leftover-file uninstaller, 1Password search & 30+ system actions (including Restart Dock & Notification Center).',
    parityNote: '4 separate utilities + 30+ system actions unified',
  },
];

export function summarizeCompetitors(items: CompetitorItem[]) {
  const totalSizeMB = items.reduce((sum, item) => sum + item.sizeMB, 0);
  const oneTimeUSD = items.reduce((sum, item) => sum + item.oneTimeUSD, 0);
  const annualUSD = items.reduce((sum, item) => sum + item.annualUSD, 0);
  const renewalYear2Plus = items.reduce((sum, item) => sum + (item.renewalFromYear2USD ?? 0), 0);
  const year1USD = oneTimeUSD + annualUSD;
  const threeYearUSD = oneTimeUSD + annualUSD * 3 + renewalYear2Plus * 2;
  const sizeRatio = totalSizeMB > 0 ? totalSizeMB / VALCAST_STATS.installedMB : 1;
  const sizeSavedPct =
    totalSizeMB > VALCAST_STATS.installedMB
      ? Math.round(((totalSizeMB - VALCAST_STATS.installedMB) / totalSizeMB) * 100)
      : 0;

  return {
    count: items.length,
    totalSizeMB,
    oneTimeUSD,
    annualUSD,
    year1USD,
    threeYearUSD,
    sizeRatio,
    sizeSavedPct,
  };
}

export const FULL_STACK_TOTALS = summarizeCompetitors(COMPETITORS);

export interface ToolboxPillar {
  code: string;
  title: string;
  count: number;
  framework: string;
  tools: string[];
}

export const TOOLBOX_PILLARS: ToolboxPillar[] = [
  {
    code: '01',
    title: 'Dev & Text Studio',
    count: 9,
    framework: 'Foundation · CryptoKit · CoreImage',
    tools: [
      'JSON & CSV Formatter',
      'JWT Inspector',
      'Base64 & URL Codec',
      'SHA / MD5 Hash Generator',
      'UUID & Password Generator',
      'Unix Timestamp Converter',
      'Live Regex Tester',
      'Case, Word & Link Cleaner',
      'QR & Wi-Fi QR Generator',
    ],
  },
  {
    code: '02',
    title: 'On-Device Vision Images',
    count: 4,
    framework: 'Apple Vision · ImageIO · CoreImage',
    tools: [
      'Remove Background (Subject Lift)',
      'Auto-Blur Faces',
      'Strip EXIF & GPS Metadata',
      'Batch Convert & Resize (PNG/JPG/WebP/HEIC)',
    ],
  },
  {
    code: '03',
    title: 'PDF Studio',
    count: 3,
    framework: 'PDFKit · Vision Text Recognition',
    tools: [
      'Merge PDFs & Images',
      'Split & Extract Page Ranges',
      'Lock / Unlock PDF, PNG Export & Vision OCR',
    ],
  },
  {
    code: '04',
    title: 'Mac & Media Utilities',
    count: 6,
    framework: 'AVFoundation · Speech · networkQuality',
    tools: [
      'Native Network Speed Test',
      'Batch File Rename with Undo',
      'Fix "App Is Damaged" Quarantine',
      'Presentation Mode & Eject All Disks',
      'Dead Pixel Full-Screen Check',
      'MP4 Compress, M4A Extract, Video→GIF & Speech→SRT',
    ],
  },
];

export type PaletteCategory = 'Capture' | 'AI & MCP' | 'Productivity' | 'Utilities' | 'System';

export interface PaletteCommandItem {
  id: string;
  title: string;
  owner: string;
  category: PaletteCategory;
  kind: 'Command' | 'System Action' | 'Tool';
  badge: string;
  shortcut: string;
  keywords: string[];
  summary: string;
  highlights: string[];
  hudMessage: string;
  copySnippet?: string;
  copyLabel?: string;
}

export const PALETTE_COMMANDS: PaletteCommandItem[] = [
  {
    id: 'command:capture-all-in-one',
    title: 'All-in-One Capture',
    owner: 'Screen Capture',
    category: 'Capture',
    kind: 'Command',
    badge: 'CAP',
    shortcut: '⌘⇧5',
    keywords: ['screenshot', 'screen', 'record', 'gif', 'video', 'ocr', 'scrolling', 'cleanshot'],
    summary:
      'Draws one adjustable selection frame with drag handles and a floating Liquid Glass bar for Screenshot (1), Text OCR (2), Scrolling (3), Video (4), and GIF (5). Press Return to repeat your last pick.',
    highlights: [
      'ScreenCaptureKit capture with Valcast windows excluded',
      'Recording countdown (3s) + system audio & microphone mixing',
      'Quick Access hover card with Pin, Annotate & 15-gradient Background Studio',
    ],
    hudMessage: 'All-in-One Capture · Selection bar (1 Screenshot · 2 Text · 3 Scroll · 4 Video · 5 GIF)',
  },
  {
    id: 'command:capture-scrolling',
    title: 'Capture Scrolling Area',
    owner: 'Screen Capture',
    category: 'Capture',
    kind: 'Command',
    badge: 'SCR',
    shortcut: '↵',
    keywords: ['tall', 'stitch', 'long', 'page', 'auto-scroll', 'screenshot'],
    summary:
      'Captures vertical frames while you scroll (or with Auto-Scroll) and stitches them into one crisp PNG using whole-overlap row agreement with Valcast windows filtered out.',
    highlights: [
      'Floating Scrolling bar excluded via SCContentFilter',
      'Rejects ambiguous repeating-row aliases using scroll distance',
      'Opaque strip compositing prevents ghosted seams',
    ],
    hudMessage: 'Scrolling Capture · Scroll vertically or press Auto-Scroll',
  },
  {
    id: 'command:capture-text',
    title: 'Capture Text from Screen',
    owner: 'Screen Capture',
    category: 'Capture',
    kind: 'Command',
    badge: 'OCR',
    shortcut: '↵',
    keywords: ['ocr', 'qr', 'barcode', 'link', 'url', 'vision', 'copy text'],
    summary:
      'Runs Apple Vision text and QR/barcode recognition out-of-process in ClipboardTextHelper. When a link is scanned, the HUD pill copies it immediately and offers a one-click Open button.',
    highlights: [
      'Automatic language detection + QR & barcode priority',
      'Inline Open action in HUD pill for http/https, mailto & tel links',
      'Helper exits immediately so Vision allocations never linger',
    ],
    hudMessage: 'Copied OCR link · [Open] available right inside the HUD pill',
  },
  {
    id: 'command:open-notch',
    title: 'Toggle Notch — AI Agents, Sound & Displays',
    owner: 'Notch',
    category: 'AI & MCP',
    kind: 'Command',
    badge: 'NTC',
    shortcut: '↵',
    keywords: ['claude', 'codex', 't3 code', 'agents', 'lyrics', 'ddc', 'volume', 'mixer', 'island'],
    summary:
      'Opens the MacBook Notch Dynamic Island with live Claude Code & Codex permission prompts, zero-hook T3 Code thread tracking, Core Audio per-app volume mixer, synced LRCLIB lyrics, and DDC/CI monitor sliders.',
    highlights: [
      'Follows Claude, Codex, Antigravity & DeepSeek threads in T3 Code read-only',
      'Approve or Deny Claude Code tool calls directly from the notch',
      'Optional Liquid Glass island, Summary home tiles & mic call indicator',
    ],
    hudMessage: 'Notch Island · Agents · Sound Mixer · Displays · Now Playing',
  },
  {
    id: 'command:agent-mcp',
    title: 'Local Agent MCP Server',
    owner: 'Agent MCP',
    category: 'AI & MCP',
    kind: 'Tool',
    badge: 'MCP',
    shortcut: '⌘C',
    keywords: ['claude code', 'cursor', 'codex', 'windsurf', 't3 code', 'stdio', 'json-rpc', 'automation'],
    summary:
      'Exposes 20 tools and 4 resources over stdio (--role=mcp) or opt-in Bearer-authenticated loopback HTTP so local AI agents can inspect, configure, and run Valcast safely.',
    highlights: [
      'UNIX socket (~/.config/valcast/mcp.sock, 0600) with zero secrets leaked',
      'Read & update settings, run commands, manage snippets, rooms & folder rules',
      'Copyable setup snippets for Claude Code, Cursor, Codex & Windsurf',
    ],
    hudMessage: 'Copied Claude Code MCP registration command',
    copySnippet:
      "claude mcp add valcast -- '/Applications/Valcast.app/Contents/MacOS/Valcast' --role=mcp --launch",
    copyLabel: 'Copy MCP CLI command',
  },
  {
    id: 'command:ai-chat',
    title: 'Quick AI & AI Chat',
    owner: 'AI',
    category: 'AI & MCP',
    kind: 'Command',
    badge: 'AI',
    shortcut: '↵',
    keywords: ['apple intelligence', 'claude', 'openai', 'chat', 'ask', 'byok', 'screen'],
    summary:
      'Ask on-device Apple Intelligence for free or bring your own API keys and connected MCP servers. Pair with Ask AI About Screen to attach a captured region directly to a chat.',
    highlights: [
      'On-device Apple Intelligence never leaves your Mac',
      'BYOK across providers with zero markup, zero credits, zero accounts',
      'Saved conversations in a native NSSplitViewController window',
    ],
    hudMessage: 'AI Chat · On-device Apple Intelligence + BYOK ready',
  },
  {
    id: 'command:search-files',
    title: 'Search Files',
    owner: 'File Search',
    category: 'Productivity',
    kind: 'Command',
    badge: 'FIL',
    shortcut: '⌘Y',
    keywords: ['finder', 'spotlight', 'quick look', 'fsevents', 'batch', 'zip', 'preview'],
    summary:
      'Merges an instant FSEvents filename index with async Spotlight content snippets, Tab-into-folder scoping, Shift+Arrow multi-file batch actions, and native ⌘Y Quick Look.',
    highlights: [
      '5s timeout on async Spotlight queries prevents thread starvation',
      'Batch Open, Copy, Compress .zip, Share & Move to Trash',
      'Live Finder selection actions + selectable text preview',
    ],
    hudMessage: 'Search Files · Tab into folders · ⌘Y native Quick Look',
  },
  {
    id: 'command:clipboard-history',
    title: 'Clipboard History',
    owner: 'Clipboard',
    category: 'Productivity',
    kind: 'Command',
    badge: 'CLP',
    shortcut: '⌘P',
    keywords: ['paste', 'copy', 'ocr', 'json', 'pin', 'quick look', 'history', 'plain text'],
    summary:
      'SQLite + trigram FTS5 local history for text, images, colors, links, and referenced files—with ⌘P type filters, ⌘Y Quick Look, Edit Entry (⌘E), and optional out-of-process Vision OCR search.',
    highlights: [
      '100% local on your Mac with automatic Keychain/password exclusions',
      'Pin entries (⌘.), Paste Sequentially & Paste and Keep Open (⌥↵)',
      'Inline JSON format/minify, trim & letter-case transforms',
    ],
    hudMessage: 'Clipboard History · ⌘P filter · ⌘Y Quick Look · ⌘. pin',
  },
  {
    id: 'command:paste-as-typing',
    title: 'Paste as Typing',
    owner: 'Clipboard',
    category: 'Productivity',
    kind: 'Command',
    badge: 'TYP',
    shortcut: '↵',
    keywords: ['type', 'password', 'blocked paste', 'keystroke', 'form', 'clipboard'],
    summary:
      'Types your clipboard or any Clipboard History entry into the frontmost app one synthetic key event per character so web forms that block paste events still accept it.',
    highlights: [
      'Waits for shortcut modifiers to release before typing',
      'Maps line breaks to Return and tabs to Tab naturally',
      'Cancels immediately on Escape, app switch, or second trigger',
    ],
    hudMessage: 'Paste as Typing · Typing clipboard safely (Esc to stop)',
  },
  {
    id: 'command:new-shelf',
    title: 'Floating File Shelf & Instant Actions',
    owner: 'Shelf',
    category: 'Productivity',
    kind: 'Command',
    badge: 'SHF',
    shortcut: '↵',
    keywords: ['dropover', 'drag', 'drop', 'airdrop', 'zip', 'resize', 'pdf', 'ocr'],
    summary:
      'Shake your cursor while dragging (or summon via command) to collect files across Spaces. Hover the lightning trigger for fan-out Instant Actions: AirDrop, ZIP, Resize, Remove Background, OCR & Combine PDF.',
    highlights: [
      'Pinned shelves store macOS bookmarks and survive relaunches',
      'Vision OCR & background removal run out-of-process in helper',
      'Pair with Liquid Glass File Preview (including Office & iWork)',
    ],
    hudMessage: 'New Shelf · Drop files or hover ⚡ for Instant Actions',
  },
  {
    id: 'command:scratchpad-calc',
    title: 'Scratchpad Calc',
    owner: 'Scratchpad Calc',
    category: 'Utilities',
    kind: 'Command',
    badge: 'CLC',
    shortcut: '⌘\\',
    keywords: ['numi', 'math', 'currency', 'mxn', 'usd', 'units', 'css', 'crypto', 'budget'],
    summary:
      'Matte monospace natural-language calculator canvas with variables, percentages, 150+ fiat & crypto currencies, CSS px/em/rem, dates, timezones, block sum/avg, and multi-sheet search.',
    highlights: [
      'Live FX & crypto rates fetched on private .ephemeral URLSession',
      'Automatic mixed-currency Total: footer with 1-click copy',
      'Also available inline right here — try typing "42 * 18" above!',
    ],
    hudMessage: 'Scratchpad Calc · Try typing "1250 usd in mxn" or "42 * 18"',
  },
  {
    id: 'command:open-toolbox',
    title: '22-Tool Offline Native Toolbox',
    owner: 'Toolbox',
    category: 'Utilities',
    kind: 'Command',
    badge: 'TBX',
    shortcut: '↵',
    keywords: ['json', 'jwt', 'base64', 'regex', 'qr', 'pdf', 'speed test', 'exif', 'background', 'mactoolbox'],
    summary:
      '22 daily developer, image, PDF, and media utilities built directly on Apple Vision, PDFKit, CoreImage, CryptoKit, AVFoundation, Speech, and networkQuality—100% offline.',
    highlights: [
      'JSON/CSV, JWT, Base64/URL, SHA/MD5, UUID, Regex, QR & Wi-Fi QR',
      'Vision Remove Background, Auto-Blur Faces, Strip EXIF & Resize',
      'PDF Merge/Split/Lock/OCR, Batch Rename + Undo & MP4/GIF/SRT',
    ],
    hudMessage: 'Offline Toolbox · 22 native tools running 100% on-device',
  },
  {
    id: 'command:pick-color',
    title: 'Pick Color & Swatch History',
    owner: 'Color Picker',
    category: 'Capture',
    kind: 'Command',
    badge: 'CLR',
    shortcut: '↵',
    keywords: ['eyedropper', 'hex', 'rgb', 'hsl', 'oklch', 'swiftui', 'swatch', 'colorslurp'],
    summary:
      'Launches macOS NSColorSampler pixel loupe and saves every picked swatch into a searchable two-column history with one-click copy in Hex, RGBA, HSL, Oklch, and SwiftUI Color.',
    highlights: [
      'Try typing "#3DF2B0" in the search bar above for live conversion',
      'Shared ColorValue parser powers both Clipboard and Launcher cards',
      'Zero external color frameworks or background helpers',
    ],
    hudMessage: 'Color Picker · Try typing "#3DF2B0" above to inspect formats',
  },
  {
    id: 'command:run-folder-rules-now',
    title: 'Automated Folder Rules',
    owner: 'Folder Rules',
    category: 'Productivity',
    kind: 'Command',
    badge: 'RUL',
    shortcut: '↵',
    keywords: ['hazel', 'downloads', 'organize', 'rename', 'tag', 'archive', 'trash', 'undo'],
    summary:
      'Watches Downloads, Desktop, or any folder with FSEvents + dwell delays (5m to 7d), Spotlight unopened/last-used filters, chained multi-action pipelines, live dry-run preview, and full Undo.',
    highlights: [
      'Move, rename, tag, archive, deduplicate, or trash automatically',
      'Protects system metadata & prevents infinite rule loops',
      'Per-folder Pause/Resume and Run Now right from the palette',
    ],
    hudMessage: 'Folder Rules · Dry-run preview, dwell delays & Undo ready',
  },
  {
    id: 'command:switch-room',
    title: 'Window Gestures, Tiling & Rooms',
    owner: 'Window Management',
    category: 'System',
    kind: 'Command',
    badge: 'WIN',
    shortcut: '↵',
    keywords: ['swish', 'trackpad', 'tile', 'layout', 'workspace', 'snap', 'halves', 'thirds'],
    summary:
      'Combines Swish-style trackpad titlebar & modifier gestures (⇧ Shift halves/thirds/quarters, ⌃ Control close/spaces/hide) with 35 keyboard tiling commands and named Workspace Rooms.',
    highlights: [
      'Capture & restore multi-window layouts with one command',
      'Tidy Current Room aligns windows without Stage Manager',
      'Full-screen Dock scroll lockup protection built in',
    ],
    hudMessage: 'Window Rooms · 35 keyboard tiling commands + Swish gestures',
  },
  {
    id: 'command:search-menu-bar-icons',
    title: 'Menu Bar Manager & Icon Search',
    owner: 'Menu Bar',
    category: 'System',
    kind: 'Command',
    badge: 'BAR',
    shortcut: '↵',
    keywords: ['bartender', 'ice', 'status', 'hide', 'icons', 'panel', 'notch'],
    summary:
      'Organize status items with a visual drag-and-drop layout board in Settings, expand hidden icons natively in place (or in a floating panel on notched Macs), and trigger any icon from the palette.',
    highlights: [
      'Native in-place expansion default with real app right-clicks',
      'Single-item temporary move for crowded notched displays',
      'Search Menu Bar Icons runs ↵ left-click or ⌘↵ right-click',
    ],
    hudMessage: 'Menu Bar Manager · Visual layout board + Search Menu Bar Icons',
  },
  {
    id: 'command:toggle-keep-awake',
    title: 'Toggle Keep Awake (Caffeine & Closed-Lid)',
    owner: 'Keep Awake',
    category: 'System',
    kind: 'Command',
    badge: 'AWK',
    shortcut: '↵',
    keywords: ['caffeine', 'amphetamine', 'sleep', 'clamshell', 'lid', 'battery', 'download'],
    summary:
      'Keeps your Mac awake indefinitely, on presets, while downloads finish, or via triggers—with sessions persisted across updates/relaunches and optional closed-lid mode via SMAppService XPC helper.',
    highlights: [
      'Active manual sessions survive Valcast updates & relaunches',
      'Privileged KeepAwakeHelper safely restores disablesleep 0 on exit',
      'Low-battery cutoff & automatic app/AC/display/schedule triggers',
    ],
    hudMessage: 'Keep Awake · Active session persisted + battery guard armed',
  },
  {
    id: 'command:disk-usage-map',
    title: 'Disk Usage Sunburst & Treemap',
    owner: 'Disk Usage',
    category: 'Utilities',
    kind: 'Command',
    badge: 'DSK',
    shortcut: '↵',
    keywords: ['daisydisk', 'storage', 'apfs', 'space', 'clean', 'trash', 'folders'],
    summary:
      'Scans any drive or folder into an interactive sunburst and treemap that accurately deduplicates APFS clones & hard links, reports purgeable space, and stages deletions in a Collector drawer.',
    highlights: [
      'APFS clone-aware accounting prevents double-counting snapshots',
      'Instant switch between radial Sunburst and proportional Treemap',
      'Drag large folders to Collector before moving to Trash',
    ],
    hudMessage: 'Disk Usage · APFS-aware Sunburst & Treemap scanner ready',
  },
  {
    id: 'system-action:restart-dock',
    title: 'Restart Dock',
    owner: 'System Actions',
    category: 'System',
    kind: 'System Action',
    badge: 'SYS',
    shortcut: '↵',
    keywords: ['dock', 'killall', 'stuck', 'mission control', 'spaces', 'refresh'],
    summary:
      'Cleanly restarts the macOS Dock process via killall when Spaces, Mission Control, or a frozen wallpaper/Dock animation gets stuck—macOS relaunches it immediately.',
    highlights: [
      'Zero Terminal required — runs straight from the launcher',
      'Pairs with Restart Notification Center & 30+ other system actions',
      'Bindable to any custom alias or global hotkey',
    ],
    hudMessage: 'Restart Dock · Relaunching macOS Dock cleanly',
  },
  {
    id: 'system-action:restart-notification-center',
    title: 'Restart Notification Center',
    owner: 'System Actions',
    category: 'System',
    kind: 'System Action',
    badge: 'SYS',
    shortcut: '↵',
    keywords: ['notifications', 'banner', 'stuck', 'cpu', 'killall', 'alerts'],
    summary:
      'Instantly clears a stuck macOS notification banner or runaway 100% CPU Notification Center process by restarting NotificationCenter cleanly.',
    highlights: [
      'Fixes stuck hover banners in one keystroke',
      'macOS automatically relaunches Notification Center immediately',
      'Zero background daemon overhead',
    ],
    hudMessage: 'Restart Notification Center · Clearing stuck banners',
  },
  {
    id: 'command:preview-selected-file',
    title: 'File Preview (Liquid Glass)',
    owner: 'File Preview',
    category: 'Utilities',
    kind: 'Command',
    badge: 'PRV',
    shortcut: '↵',
    keywords: ['quick look', 'word', 'office', 'iwork', 'hex', 'raw bytes', 'inspector'],
    summary:
      'Opens any selected Finder or Shelf file in a native Liquid Glass unified toolbar window with Quick Look support for Word/Office/iWork documents, code highlighting, and Raw Bytes inspection.',
    highlights: [
      'Native macOS unified Liquid Glass titlebar & toolbar',
      'Supports Word, Excel, PowerPoint, Pages, Numbers & Keynote',
      'More › Show Raw Bytes reveals a crisp hex dump on demand',
    ],
    hudMessage: 'File Preview · Liquid Glass inspector + Office/iWork Quick Look',
  },
  {
    id: 'command:show-performance',
    title: 'Show Performance',
    owner: 'Diagnostics',
    category: 'System',
    kind: 'Command',
    badge: 'PRF',
    shortcut: '↵',
    keywords: ['ram', 'memory', 'latency', 'cpu', 'benchmark', 'phys_footprint', 'uptime'],
    summary:
      'Inspects Valcast’s live phys_footprint memory across helpers, CPU usage, uptime, and p50/p95 palette-open frame latency measured directly on your own Mac.',
    highlights: [
      'Live on-device telemetry — nothing ever leaves your Mac',
      'Verify the 35 MB idle footprint & ~24 ms palette open yourself',
      'Matches ./Scripts/bench-launchers.sh methodology',
    ],
    hudMessage: 'Performance · 35.2 MB idle · p50 23.9 ms palette open (M5 Pro ref)',
    copySnippet: './Scripts/bench-launchers.sh --launch',
    copyLabel: 'Copy benchmark command',
  },
];

