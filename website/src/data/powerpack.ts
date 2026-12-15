export const POWERPACK = {
  name: 'Mic Pro Powerpack',
  version: '1.0.0',
  bundleId: 'com.yigitkonur.mic-pro-powerpack',
  tagline: 'Your Insta360 Mic Pro, finally native on Mac.',
  description:
    'Free, open-source, Apple-notarized macOS companion for Insta360 Mic Pro — receiver-free 48 kHz LC3 wireless audio, native Core Audio Tap virtual mic, 6-color AI E-Ink studio, all 18 live TX settings, and Bluetooth recording downloads.',
  repoUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac',
  releaseUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest',
  dmgUrl:
    'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/download/v1.0.0/Mic-Pro-Powerpack-v1.0.0.dmg',
  zipUrl:
    'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/download/v1.0.0/Mic-Pro-Powerpack-v1.0.0.zip',
  shaUrl:
    'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/download/v1.0.0/SHA256SUMS.txt',
  dmgSizeLabel: '3.8 MB',
  requirements: 'macOS 15+ · Apple Silicon · Zero Homebrew',
  license: 'MIT License · 100% Free Forever',
  virtualMicName: 'Insta360 Mic Pro 48 kHz HD',
  workerEndpoint: 'https://micpro-eink-ai-proxy.yigit35.workers.dev',
} as const;

export interface OnboardingStepSpec {
  id: 'overview' | 'audio' | 'controls' | 'eink' | 'recordings' | 'ready';
  pill: string;
  title: string;
  body: string;
  toast: string;
  rows: Array<{ label: string; value: string; accent?: 'green' | 'blue' | 'amber' }>;
}

export const ONBOARDING_STEPS: OnboardingStepSpec[] = [
  {
    id: 'overview',
    pill: 'Overview',
    title: 'Your Insta360 Mic Pro, finally native on\u00a0Mac.',
    body: 'Skip the USB-C receiver dongle and leave 16 kHz hands-free voice behind. Powerpack speaks the transmitter’s real Bluetooth protocols directly from your Mac menu bar — completely free and Apple\u00a0notarized.',
    toast: 'Drag the 3D Mic Pro to inspect every detail',
    rows: [
      { label: 'Price & license', value: 'Free forever · MIT open source', accent: 'green' },
      { label: 'Gatekeeper', value: 'Apple Developer ID notarized', accent: 'green' },
      { label: 'Requirements', value: 'macOS 15+ · Apple Silicon · liblc3 bundled' },
    ],
  },
  {
    id: 'audio',
    pill: '48 kHz',
    title: '48 kHz wireless audio. Zero dongle. Zero\u00a0BlackHole.',
    body: 'Decodes the hidden Bluetooth RFCOMM Port 12 stream at 48 kHz / 96 kbps LC3 and exposes a native macOS Core Audio Process Tap virtual mic for Zoom, Meet, Discord, OBS, and Fast\u00a0Talk.',
    toast: 'Virtual Mic active: Insta360 Mic Pro 48 kHz HD',
    rows: [
      { label: 'Wireless codec', value: '48 kHz / 96 kbps LC3 (bundled liblc3)', accent: 'blue' },
      { label: 'Acoustic ceiling', value: '24 kHz Nyquist · full studio brilliance', accent: 'green' },
      { label: 'Virtual microphone', value: 'Native Core Audio Tap · Zero drivers', accent: 'green' },
    ],
  },
  {
    id: 'controls',
    pill: 'Controls',
    title: 'Every transmitter setting, live in one\u00a0click.',
    body: 'Mute, onboard record, input gain, noise canceling, voice tone, pickup pattern, 32-bit float, low-cut filter, LEDs, and haptics — sent over warm RFCOMM Port 10 with instant feedback and serialized\u00a0queueing.',
    toast: 'Studio profile synced over RFCOMM Port 10',
    rows: [
      { label: 'Active profile', value: 'Studio · NR Off · Bright · Low-Cut On', accent: 'blue' },
      { label: 'Live DSP fields', value: 'All 18 TX Common & TX More attributes' },
      { label: 'Physical cues', value: '4-cycle rapid LED strobe & haptic buzz' },
    ],
  },
  {
    id: 'eink',
    pill: 'E-Ink',
    title: 'Paint the 6-color Spectra display right from\u00a0Mac.',
    body: 'Auto-syncs what is on your mic, composes photos, badges, QR codes, or prompt-to-E-Ink AI artwork in crisp 240×208 6-color Spectra E6 pigment — always backing up the current display before\u00a0writing.',
    toast: '6-color Spectra E6 refresh complete (240×208)',
    rows: [
      { label: 'Pigment palette', value: 'Black · White · Yellow · Red · Blue · Green' },
      { label: 'Safety guarantee', value: 'Full hardware backup + readback verify', accent: 'green' },
      { label: 'AI generator', value: 'Optional · stateless 1 req/min/IP proxy' },
    ],
  },
  {
    id: 'recordings',
    pill: 'Files',
    title: 'Pull onboard recordings without touching a\u00a0cable.',
    body: 'Browse every recording stored on the transmitter in a sortable macOS table and transfer straight over Bluetooth. On FW 2.2.0.4+, Powerpack automatically bridges WAV→OGG transcoding over BLE\u00a0GATT.',
    toast: 'Click any recording below to pulse BLE transfer',
    rows: [
      { label: 'Integrity check', value: 'Packet CRC16 + OGG CRC32 + EOS verified', accent: 'green' },
      { label: 'FW 2.2.0.4+ bridge', value: 'Auto BLE GATT transcode & WAV restore' },
      { label: 'Device safety', value: 'Read-only export · Originals never deleted' },
    ],
  },
  {
    id: 'ready',
    pill: 'Ready',
    title: 'Free forever. Signed, notarized, ready in 10\u00a0seconds.',
    body: 'Drag Mic Pro Powerpack.app into Applications, pair your Insta360 Mic Pro TX in macOS Bluetooth Settings, and press the power key once when prompted. Zero telemetry, zero accounts, zero\u00a0paywalls.',
    toast: 'Apple Notary Service: Accepted & Stapled',
    rows: [
      { label: 'Installer', value: 'Mic-Pro-Powerpack-v1.0.0.dmg (3.8 MB)', accent: 'green' },
      { label: 'Pairing setup', value: 'Auto-detects single paired TX on first launch' },
      { label: 'Sponsored by', value: 'Fast Talk — Mac voice dictation (fast.talk)' },
    ],
  },
];

export const AUDIO_MODE_SPECS = {
  'lc3-48k': [
    { label: 'Wireless codec', value: '48 kHz / 96 kbps LC3 (bundled liblc3)', accent: 'blue' },
    { label: 'Acoustic ceiling', value: '24 kHz Nyquist · full studio brilliance', accent: 'green' },
    { label: 'Virtual microphone', value: 'Native Core Audio Tap · Zero drivers', accent: 'green' },
  ],
  'hfp-16k': [
    { label: 'Wireless codec', value: '16 kHz / 16 kbps classic Bluetooth HFP', accent: 'amber' },
    { label: 'Acoustic ceiling', value: '8 kHz Nyquist · muffled phone voice', accent: 'amber' },
    { label: 'Virtual microphone', value: 'Stock macOS fallback · no DSP control' },
  ],
} as const;

export const DSP_PRESET_SPECS = {
  studio: [
    { label: 'Active profile', value: 'Studio · NR Off · Bright · Low-Cut On', accent: 'blue' },
    { label: 'Live DSP fields', value: 'All 18 TX Common & TX More attributes' },
    { label: 'Physical cues', value: '4-cycle rapid LED strobe & haptic buzz' },
  ],
  noisy: [
    { label: 'Active profile', value: 'Noisy Room · Strong NR · Pure Vocals', accent: 'green' },
    { label: 'Pickup pattern', value: 'Super Pointing + Automatic Leveling' },
    { label: 'Physical cues', value: 'TX haptic confirmation · queued over Port 10' },
  ],
  podcast: [
    { label: 'Active profile', value: 'Podcast · Warm Tone · Front Cardioid', accent: 'amber' },
    { label: 'Backup safety', value: '32-Bit Float internal recording ready' },
    { label: 'Physical cues', value: 'Zero-drop serialized RFCOMM queue' },
  ],
} as const;

export const HOW_FACTS = [
  {
    icon: 'dongle',
    title: 'No USB-C receiver needed',
    body: 'Speaks directly to your paired transmitter over your Mac’s built-in Bluetooth 5.4 radio, leaving every USB-C port\u00a0free.',
  },
  {
    icon: 'driver',
    title: 'Zero virtual audio drivers',
    body: 'Registers “Insta360 Mic Pro 48 kHz HD” through Apple’s native Core Audio Process Taps API — no BlackHole or\u00a0Homebrew.',
  },
  {
    icon: 'shield',
    title: 'Active-call protection',
    body: 'Detects when Zoom, Meet, or Fast Talk already holds the mic and guards against breaking live voice\u00a0sessions.',
  },
  {
    icon: 'open',
    title: '100% free & MIT open source',
    body: 'Signed and notarized with an Apple Developer ID, bundled with Apache-2.0 liblc3, and completely free\u00a0forever.',
  },
] as const;

export const FEATURE_CARDS = [
  {
    id: 'lc3',
    art: '/media/3d/feat-lc3.webp',
    tint: 'is-cobalt',
    title: '48 kHz LC3 wireless audio, straight into any Mac\u00a0app.',
    body: 'Tap into the transmitter’s hidden RFCOMM Port 12 stream and route full-bandwidth studio voice to Zoom, OBS, and Fast\u00a0Talk.',
    cta: 'Try 48 kHz in 3D',
    href: '#onboarding',
    heroStep: 'audio',
  },
  {
    id: 'dsp',
    art: '/media/3d/feat-dsp.webp',
    tint: 'is-stone',
    title: 'All 18 live DSP settings, zero phone app\u00a0required.',
    body: 'Dial in gain, noise canceling, voice tone, pickup patterns, 32-bit float backup, and rapid locate strobes from one native\u00a0window.',
    cta: 'Explore DSP dock',
    href: '#onboarding',
    heroStep: 'controls',
  },
  {
    id: 'eink',
    art: '/media/3d/feat-eink.webp',
    tint: 'is-warm',
    title: 'Design 6-color Spectra E6 art right on your\u00a0collar.',
    body: 'Auto-sync the active display, convert photos or QR badges, or prompt AI art — with mandatory hardware backup before every\u00a0write.',
    cta: 'Paint 3D E-Ink',
    href: '#onboarding',
    heroStep: 'eink',
  },
  {
    id: 'ble',
    art: '/media/3d/feat-ble.webp',
    tint: 'is-mint',
    title: 'Pull onboard recordings over pure\u00a0Bluetooth.',
    body: 'List every clip stored on the transmitter and export CRC-verified audio without unplugging cables — including FW 2.2.0.4+ BLE\u00a0bridging.',
    cta: 'Preview BLE files',
    href: '#onboarding',
    heroStep: 'recordings',
  },
  {
    id: 'menubar',
    art: '/media/3d/feat-menubar.webp',
    tint: 'is-violet',
    title: 'Instant menu bar control that feels shipped by\u00a0Apple.',
    body: 'Progressive-disclosure SwiftUI popover with optimistic Mute, Record, Gain, Noise Canceling, HD Monitor, and quick Audio\u00a0Routing.',
    cta: 'See native macOS UI',
    href: '#app-showcase',
    heroStep: '',
  },
  {
    id: 'cli',
    art: '/media/3d/feat-cli.webp',
    tint: 'is-slate',
    title: 'Script every button over local filesystem\u00a0IPC.',
    body: 'Wire ./micpro into Raycast, Stream Deck, Hammerspoon, or coding agents with JSON output and zero open network\u00a0ports.',
    cta: 'Inspect local CLI',
    href: '#cli',
    heroStep: '',
  },
] as const;

export const ANATOMY_LAYERS = [
  {
    id: 'eink-face',
    index: '01',
    title: 'Zero-power 6-color Spectra E6 E-Ink face',
    body: 'Displays custom logos, creator badges, QR codes, or AI art at 240×208 pixels beneath an AG+AR anti-glare lens that stays crisp in sunlight and holds the frame even powered\u00a0off.',
    metric: '1.22" Spectra E6 · 240×208 px · 6 physical pigments · 0 mW hold',
    explodeFocus: 0.22,
    yaw: -0.22,
  },
  {
    id: 'bezel-array',
    index: '02',
    title: 'Machined bezel & 3-mic directional array',
    body: 'Three acoustic capsules power Omnidirectional, Cardioid, Figure-8, and Super Pointing modes, encircled by dual status LEDs that Powerpack can strobe rapidly to find a misplaced\u00a0mic.',
    metric: '38 mm diameter · 12.2 mm profile · 19.7 g without clip',
    explodeFocus: 0.52,
    yaw: -0.58,
  },
  {
    id: 'radio-core',
    index: '03',
    title: 'Bluetooth 5.4 triple-transport stack',
    body: 'RFCOMM Port 10 carries live 18-setting DSP and E-Ink backup/upload; RFCOMM Port 12 streams 48 kHz / 96 kbps LC3 HD voice; BLE GATT handles FW 2.2.0.4+ live WAV→OGG\u00a0transcoding.',
    metric: 'RFCOMM Port 10 · RFCOMM Port 12 LC3 · BLE GATT Bridge',
    explodeFocus: 0.82,
    yaw: -1.02,
  },
  {
    id: 'back-mount',
    index: '04',
    title: 'Magnetic lock, USB-C & 10-hour cell',
    body: 'Flush rear clip rails, magnetic button pad, USB-C service port, and three gold charging pogo pins keep the 240 mAh cell running up to 10 hours with live telemetry in your menu\u00a0bar.',
    metric: '240 mAh Li-ion · up to 10 h TX · 80% in 24 min',
    explodeFocus: 0.16,
    yaw: 2.75,
  },
] as const;

export const LOOP_STEPS = [
  {
    id: 'pair',
    label: 'Pair',
    pinClass: 'is-top at-n90',
    title: 'Pair once in macOS Bluetooth Settings',
    body: 'No USB-C receiver, no kernel extensions, no setup wizards. Powerpack auto-detects your paired Insta360 Mic Pro TX on launch and asks for a single power-button tap to unlock live\u00a0control.',
    badge: 'Bluetooth 5.4 · Auto-detect',
  },
  {
    id: 'port10',
    label: 'Port 10 DSP',
    pinClass: 'is-right at-n30',
    title: 'Serialized 18-setting live control',
    body: 'Every change to gain, noise canceling, voice tone, pickup pattern, 32-bit float, LEDs, or haptics queues cleanly over warm RFCOMM Port 10 with instant UI feedback and hardware readback\u00a0verification.',
    badge: 'RFCOMM Port 10 · 18 attributes',
  },
  {
    id: 'port12',
    label: 'Port 12 LC3',
    pinClass: 'is-right at-30',
    title: '48 kHz / 96 kbps LC3 HD decode',
    body: 'Instead of settling for 16 kHz hands-free phone audio, Powerpack opens RFCOMM Port 12 and decodes native 48 kHz LC3 frames in real time using bundled Apache-2.0\u00a0liblc3.dylib.',
    badge: 'RFCOMM Port 12 · 48 kHz LC3',
  },
  {
    id: 'tap',
    label: 'Virtual Mic',
    pinClass: 'is-bottom at-90',
    title: 'Native macOS Core Audio Process Tap',
    body: 'Publishes “Insta360 Mic Pro 48 kHz HD” directly to macOS through Apple’s macOS 14.2+ Core Audio Taps API so Fast Talk, Zoom, Meet, OBS, and Discord pick it up with zero third-party\u00a0drivers.',
    badge: 'Core Audio Tap · Zero BlackHole',
  },
  {
    id: 'eink',
    label: 'E-Ink Sync',
    pinClass: 'is-left at-150',
    title: 'Backup-first 6-color Spectra refresh',
    body: 'Reads your current collar display automatically on connect, quantizes photos, QR badges, or AI art into 6 physical pigments, saves a full hardware backup first, and verifies readback after\u00a0upload.',
    badge: '240×208 Spectra E6 · Safe write',
  },
  {
    id: 'ble',
    label: 'BLE Files',
    pinClass: 'is-left at-210',
    title: 'Read-only wireless recording export',
    body: 'Paginates onboard clips straight over Bluetooth with packet CRC16 + OGG CRC32 validation and automatic FW 2.2.0.4+ BLE GATT transcode bridging — leaving every original file intact on the\u00a0mic.',
    badge: 'BLE GATT · CRC16 + CRC32',
  },
] as const;

export const ECOSYSTEM_ROW_1 = [
  { name: 'Fast Talk', glyph: 'FT', tone: 'is-fasttalk' },
  { name: 'Zoom', glyph: 'Zm', tone: 'is-cobalt' },
  { name: 'Google Meet', glyph: 'Gm', tone: 'is-emerald' },
  { name: 'OBS Studio', glyph: 'OBS', tone: 'is-ink' },
  { name: 'Discord', glyph: 'Dc', tone: 'is-violet' },
  { name: 'Slack Huddles', glyph: 'Sl', tone: 'is-amber' },
  { name: 'FaceTime', glyph: 'FTm', tone: 'is-emerald' },
  { name: 'Riverside', glyph: 'Rv', tone: 'is-slate' },
] as const;

export const ECOSYSTEM_ROW_2 = [
  { name: 'Logic Pro', glyph: 'LP', tone: 'is-ink' },
  { name: 'DaVinci Resolve', glyph: 'DR', tone: 'is-cobalt' },
  { name: 'GarageBand', glyph: 'GB', tone: 'is-amber' },
  { name: 'QuickTime', glyph: 'QT', tone: 'is-sky' },
  { name: 'Audacity', glyph: 'Au', tone: 'is-cobalt' },
  { name: 'Raycast', glyph: 'Rc', tone: 'is-rose' },
  { name: 'Stream Deck', glyph: 'SD', tone: 'is-ink' },
  { name: 'Local CLI', glyph: '>_', tone: 'is-ink' },
] as const;

export const VALUE_STATS = [
  {
    value: '48 kHz',
    label: 'receiver-free wireless LC3 studio voice over built-in Mac Bluetooth — triple classic 16 kHz HFP bandwidth.',
  },
  {
    value: '18',
    label: 'live transmitter DSP & hardware settings synced over RFCOMM Port 10 without touching your phone.',
  },
  {
    value: '6',
    label: 'physical Spectra E6 E-Ink pigments painted from photos, badges, QR codes, or prompts with mandatory backups.',
  },
  {
    value: '$0',
    label: 'forever. Apple Developer ID notarized, MIT open source, zero telemetry, sponsored by Fast Talk.',
  },
] as const;

export const COMPARISON_ROWS = [
  {
    feature: 'Wireless audio bandwidth',
    stock: '16 kHz classic Bluetooth HFP (muffled walkie-talkie voice)',
    powerpack: '48 kHz / 96 kbps LC3 HD audio direct over Bluetooth',
  },
  {
    feature: 'Zoom, Meet, OBS & Fast Talk',
    stock: 'Stuck on 16 kHz HFP or requires third-party BlackHole drivers',
    powerpack: 'Built-in macOS Core Audio Process Tap virtual mic — zero drivers',
  },
  {
    feature: 'Live transmitter DSP',
    stock: 'None — reach for your phone or guess tiny button combos',
    powerpack: 'All 18 live settings from menu bar or native SwiftUI studio',
  },
  {
    feature: '6-color E-Ink screen',
    stock: 'Frozen on last phone upload; zero macOS tooling exists',
    powerpack: 'Auto-synced preview, photo/badge/QR composer & AI art studio',
  },
  {
    feature: 'Onboard recordings',
    stock: 'Must stop wearing the mic and wire a USB-C cable',
    powerpack: 'Browse & export over pure Bluetooth (CRC-verified, read-only)',
  },
  {
    feature: 'Install & Gatekeeper',
    stock: 'No official macOS companion app ships from Insta360',
    powerpack: 'Apple Developer ID notarized .dmg · liblc3 bundled · 100% free',
  },
] as const;

export const APP_SCREENS = [
  {
    id: 'hd-audio',
    label: 'HD Audio & Virtual Mic',
    image: '/media/hd-audio-virtual-mic.png',
    caption:
      'Live 48 kHz / 96 kbps LC3 decoder paired with the native macOS Core Audio Tap virtual mic (“Insta360 Mic Pro 48 kHz HD”) — switch Fast Talk, Zoom, Meet, or OBS to full bandwidth in one click.',
  },
  {
    id: 'eink',
    label: 'E-Ink AI Studio',
    image: '/media/eink-ai-studio.png',
    caption:
      'Quantize photos, badges, QR codes, or AI prompts straight into the transmitter’s 6-color Spectra E6 display with automatic pre-upload backup and one-click hardware restore.',
  },
  {
    id: 'popover',
    label: 'Menu Bar Popover',
    image: '/media/menubar-popover.png',
    caption:
      'Progressive-disclosure macOS menu bar popover: instant optimistic Mute, Record, Gain, Noise Canceling, HD Live Monitor, and Audio Routing without opening a full window.',
  },
  {
    id: 'settings',
    label: '18 Live TX Settings',
    image: '/media/mic-settings.png',
    caption:
      'Full control over Voice Tone, Pure Vocals, Pickup Pattern, Automatic Leveling, Low-Cut Wind Filter, 32-Bit Float Backup, LEDs, Haptics, and one-click Voice Profiles.',
  },
  {
    id: 'recordings',
    label: 'Bluetooth Recordings',
    image: '/media/recordings-bluetooth.png',
    caption:
      'Paginated wireless listing and download of onboard transmitter recordings over Bluetooth, with automatic BLE GATT WAV→OGG bridging on FW 2.2.0.4+.',
  },
] as const;

export const TRUST_CARDS = [
  {
    focus: 0 as const,
    icon: '/media/3d/trust-notarized.webp',
    title: 'Apple Developer ID notarized',
    body: 'Hardened runtime, stapled ticket, and signed liblc3.dylib so Gatekeeper opens cleanly on first double-click.',
  },
  {
    focus: 1 as const,
    icon: '/media/3d/trust-local.webp',
    title: '100% local · zero telemetry',
    body: 'Every audio frame, DSP write, and file export stays on your Mac. No accounts, no analytics, no background beacons.',
  },
  {
    focus: 2 as const,
    icon: '/media/3d/trust-backup.webp',
    title: 'Backup-first hardware safety',
    body: 'Mandatory full-display E-Ink backup before every write, full readback verification, and strictly read-only recording exports.',
  },
] as const;

export const CLI_EXAMPLES = [
  {
    id: 'virtual-mic',
    label: '48 kHz Virtual Mic',
    pillCommand: './micpro virtual-mic --subaction start',
    summary: 'Start the native Core Audio Process Tap virtual microphone or capture a 10-second 48 kHz WAV clip.',
    command: `./micpro virtual-mic --subaction start\n./micpro lc3-record --seconds 10 --out ~/Desktop/voice-check.wav`,
    output: `{\n  "virtual_mic": "Insta360 Mic Pro 48 kHz HD",\n  "transport": "RFCOMM Port 12 · 48 kHz / 96 kbps LC3",\n  "driver": "Core Audio Process Tap (native)",\n  "status": "streaming"\n}`,
  },
  {
    id: 'status',
    label: 'Status JSON',
    pillCommand: './micpro status',
    summary: 'Inspect live battery, charge telemetry, active macOS audio consumers, and all 18 decoded TX fields.',
    command: './micpro status',
    output: `{\n  "tx": "Insta360 Mic Pro TX B3P67G",\n  "firmware": "2.2.0.4",\n  "battery_pct": 94,\n  "gain_db": 2,\n  "noise_canceling": "off",\n  "voice_tone": "bright"\n}`,
  },
  {
    id: 'dsp',
    label: 'Live DSP',
    pillCommand: './micpro settings-set --group tx_common --field tone --value warm',
    summary: 'Read or mutate any TX Common / TX More attribute with preflight checks and full-group hardware readback.',
    command: `./micpro settings-get\n./micpro settings-set --group tx_common --field gain_db --value 4\n./micpro settings-set --group tx_common --field tone --value warm`,
    output: `{\n  "group": "tx_common",\n  "updated": { "gain_db": 4, "tone": "warm" },\n  "readback_verified": true\n}`,
  },
  {
    id: 'eink',
    label: 'E-Ink & Locate',
    pillCommand: './micpro wallpaper-render --image art.png --out preview.png --label "ON AIR"',
    summary: 'Back up the active Spectra display, quantize any PNG with a custom banner, or trigger the 4-cycle LED locate strobe.',
    command: `./micpro wallpaper-backup\n./micpro wallpaper-render --image art.png --out preview.png --label "ON AIR"\n./micpro blink --duration 0.2`,
    output: `{\n  "backup": "~/.micpro/backups/2026-12-15-spectra.bin",\n  "palette": "Spectra E6 (6 pigments, 240x208)",\n  "readback_match": "100%"\n}`,
  },
  {
    id: 'verify',
    label: 'Verify DMG',
    pillCommand: 'shasum -a 256 Mic-Pro-Powerpack-v1.0.0.dmg',
    summary: 'Verify the notarized release checksum and Apple Developer ID signature right in Terminal.',
    command: `shasum -a 256 Mic-Pro-Powerpack-v1.0.0.dmg\nspctl -a -vv "/Applications/Mic Pro Powerpack.app"`,
    output: `/Applications/Mic Pro Powerpack.app: accepted\nsource=Notarized Developer ID\norigin=Developer ID Application`,
  },
] as const;

export const FAQ_ITEMS = [
  {
    q: 'Is Mic Pro Powerpack really 100% free — what is the catch?',
    a: 'Zero catch. The app is completely free and MIT open source on GitHub, signed and notarized with an Apple Developer ID so Gatekeeper opens it cleanly. Development and hosting are sponsored by Fast Talk, our Mac voice dictation app that pairs brilliantly with the 48 kHz wireless stream.',
  },
  {
    q: 'Do I need the USB-C receiver dongle, BlackHole, or Homebrew?',
    a: 'None of them. Powerpack talks directly to your paired Insta360 Mic Pro TX over your Mac’s built-in Bluetooth, ships Apache-2.0 liblc3.dylib signed inside Contents/Frameworks/, and uses Apple’s built-in Core Audio Process Taps API (macOS 14.2+) to register the virtual microphone.',
  },
  {
    q: 'How does it pair with Fast Talk for wireless Mac dictation?',
    a: 'Enable the Virtual Microphone in Mic Pro Powerpack once, then select “Insta360 Mic Pro 48 kHz HD” as your input inside Fast Talk. Instead of muffled 16 kHz hands-free Bluetooth audio, Fast Talk receives crisp 48 kHz LC3 speech across the room so quiet consonants and names transcribe cleanly the first time.',
  },
  {
    q: 'Why does it require Apple Silicon and macOS 15+?',
    a: 'The notarized v1.0.0 release targets arm64-apple-macos15.0 to take advantage of Core Audio Process Taps, modern SwiftUI MenuBarExtra + Settings scenes, and bundled arm64 liblc3. Intel Macs are not currently targeted in the prebuilt DMG.',
  },
  {
    q: 'Which Insta360 Mic Pro firmware versions are verified?',
    a: 'Tested live on real TX hardware running firmware 2.0.2.4 and 2.2.0.4. On FW 2.2.0.4, Powerpack automatically detects the firmware’s Super Pointing noise-canceling lock and switches WAV→OGG recording transfers to BLE GATT transparently.',
  },
  {
    q: 'Does the app send any audio, telemetry, or analytics over the internet?',
    a: 'Never. All Bluetooth control, 48 kHz audio decoding, virtual mic routing, and file downloads happen 100% locally on your Mac. The only optional network request is when you explicitly click Generate in E-Ink Studio, which sends only your text prompt to a stateless 1 req/min/IP Cloudflare Worker (or your own self-hosted URL).',
  },
  {
    q: 'Can uploading an E-Ink image or downloading recordings brick or erase my mic?',
    a: 'Powerpack enforces strict safety boundaries: every E-Ink upload requires a verified full-display backup first and validates full readback afterward; recording exports are strictly read-only and never delete originals on the transmitter.',
  },
  {
    q: 'Can I still use the USB-C receiver or Insta360 phone app alongside Powerpack?',
    a: 'Yes. Powerpack never flashes custom firmware or modifies factory pairing tables. You can switch back to the USB-C receiver or the mobile app at any time — and because E-Ink images hold statically on the display, your custom collar art stays sharp everywhere.',
  },
] as const;
