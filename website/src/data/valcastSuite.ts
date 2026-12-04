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
  version: 'v0.6.0',
  installedMB: 31,
  downloadMB: 16,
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
    valcastModule: 'Launcher, AI, Extensions & iCloud Sync',
    competitor: 'Raycast Pro',
    sizeMB: 105,
    priceLabel: '$96/yr',
    oneTimeUSD: 0,
    annualUSD: 96,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Fuzzy apps, Spotlight + FSEvents content search, ⌘Y Quick Look, Raycast Store extensions in native JavaScriptCore, Apple Intelligence + Claude/Codex/Cursor/MCP, free iCloud Sync & .rayconfig import.',
    parityNote: 'Full launcher + extensions, $0 sync & BYOK AI',
  },
  {
    id: 'cleanshot',
    index: '02',
    category: 'Capture',
    valcastModule: 'Screen Capture & Annotate Studio',
    competitor: 'CleanShot X',
    sizeMB: 70,
    measuredLocally: true,
    priceLabel: '$35 + $19/yr',
    oneTimeUSD: 35,
    annualUSD: 0,
    renewalFromYear2USD: 19,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Crosshair capture, Quick Access hover card (Pin, Annotate, OCR, Copy, Save, swipe-to-dismiss), Annotate editor + 224pt Background Studio (15 gradients, padding, corners, shadow, aspect), irreversible Core Image redactions, Scrolling Capture, MP4/GIF recording & Pinned floating windows.',
    parityNote: 'Local feature parity without cloud lock-in',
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
      'Hidden & always-hidden menu bar sections, ⌘-drag live icon arrangement, hover/click reveal, multi-display hit detection & zero focus stealing.',
    parityNote: 'Zero extra background helper bloat',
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
    valcastModule: 'Clipboard History & Transforms',
    competitor: 'Paste',
    sizeMB: 165,
    priceLabel: '$30/yr',
    oneTimeUSD: 0,
    annualUSD: 30,
    presets: ['dev', 'creator'],
    valcastHighlights:
      'Local text, image & file history, ⌘P source-app filter, ⌘Y Quick Look, JSON formatting, whitespace trim, letter-case transforms, Smart Paste & Keychain password exclusions.',
    parityNote: 'Local-only privacy, zero subscription',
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
    valcastModule: 'Floating Drag-and-Drop Shelf',
    competitor: 'Dropover Pro',
    sizeMB: 89,
    measuredLocally: true,
    priceLabel: '$8 one-time',
    oneTimeUSD: 8,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'Temporary floating file shelf across Spaces and windows, shake-to-summon, batch drag & drop, AirDrop and quick system Share sheet.',
    parityNote: 'Native floating panel + Notch drop target',
  },
  {
    id: 'soundsource',
    index: '12',
    category: 'System',
    valcastModule: 'Audio Switcher & Mic Mute HUD',
    competitor: 'SoundSource',
    sizeMB: 35,
    priceLabel: '$39 one-time',
    oneTimeUSD: 39,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'Instant output/input device switching, quick volume controls, global microphone mute hotkey & floating muted badge with hover Unmute.',
    parityNote: 'Core device routing & mute HUD built in',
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
    valcastModule: 'Notch Dynamic HUD',
    competitor: 'Alcove',
    sizeMB: 15,
    priceLabel: '$15 one-time',
    oneTimeUSD: 15,
    annualUSD: 0,
    presets: ['creator'],
    valcastHighlights:
      'Native MacBook notch pill for Now Playing media controls, live countdown timers, quick file shelf drop zone & smooth spring transitions.',
    parityNote: 'Zero extra notch daemon required',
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
    valcastModule: 'Keep Awake (Caffeine Cup)',
    competitor: 'Lungo / Caffeine',
    sizeMB: 7,
    measuredLocally: true,
    priceLabel: '$5 one-time',
    oneTimeUSD: 5,
    annualUSD: 0,
    presets: ['dev', 'minimal'],
    valcastHighlights:
      'Authentic single-silhouette menu bar coffee cup that fills with coffee & steam in-place, timed sessions, low-battery floor guard & display sleep toggle.',
    parityNote: 'Exact Caffeine interaction + battery safety',
  },
  {
    id: 'system-pack',
    index: '20',
    category: 'System',
    valcastModule: 'Keyboard Clean, Scroll, Browser Router & Uninstaller',
    competitor: 'KeyboardCleanTool + LinearMouse + Velja + AppCleaner',
    sizeMB: 50,
    priceLabel: 'Free (4 daemons)',
    oneTimeUSD: 0,
    annualUSD: 0,
    presets: ['dev', 'creator', 'minimal'],
    valcastHighlights:
      'Pure-black multi-display Keyboard Clean wipe mode, per-device mouse scroll & acceleration tuning, smart default-browser URL rules, idle-app auto-quitter & leftover-file app uninstaller.',
    parityNote: '4 separate utilities unified into zero-overhead toggles',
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
