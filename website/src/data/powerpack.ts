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
    title: 'Your Insta360 Mic Pro, finally native on Mac.',
    body: 'Skip the USB-C receiver dongle and leave 16 kHz hands-free voice behind. Powerpack speaks the transmitter’s real Bluetooth protocols directly from your Mac menu bar — completely free and Apple notarized.',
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
    title: '48 kHz wireless audio. Zero dongle. Zero BlackHole.',
    body: 'Decodes the hidden Bluetooth RFCOMM Port 12 stream at 48 kHz / 96 kbps LC3 and exposes a native macOS Core Audio Process Tap virtual mic for Zoom, Meet, Discord, OBS, and Fast Talk.',
    toast: 'Virtual Mic active: Insta360 Mic Pro 48 kHz HD',
    rows: [
      { label: 'Wireless codec', value: '48 kHz / 96 kbps LC3 (bundled liblc3)', accent: 'blue' },
      { label: 'Virtual microphone', value: 'Native Core Audio Tap · Zero drivers', accent: 'green' },
      { label: 'Call protection', value: 'Live HFP capture detection & guardrails' },
    ],
  },
  {
    id: 'controls',
    pill: 'Controls',
    title: 'Every transmitter setting, live in one click.',
    body: 'Mute, onboard record, input gain, noise canceling, voice tone, pickup pattern, 32-bit float, low-cut filter, LEDs, and haptics — sent over warm RFCOMM Port 10 with instant feedback and serialized queueing.',
    toast: 'DSP profile synced over RFCOMM Port 10',
    rows: [
      { label: 'Live DSP fields', value: 'All 18 TX Common & TX More attributes' },
      { label: 'Quick presets', value: 'Studio · Noisy Room · Podcast' },
      { label: 'Physical cues', value: '4-cycle rapid LED strobe & haptic buzz' },
    ],
  },
  {
    id: 'eink',
    pill: 'E-Ink',
    title: 'Paint the 6-color Spectra display right from Mac.',
    body: 'Auto-syncs what is on your mic, composes photos, badges, QR codes, or prompt-to-E-Ink AI artwork in crisp 240×208 6-color Spectra E6 pigment — always backing up the current display before writing.',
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
    title: 'Pull onboard recordings without touching a cable.',
    body: 'Browse every recording stored on the transmitter in a sortable macOS table and transfer straight over Bluetooth. On FW 2.2.0.4+, Powerpack automatically bridges WAV→OGG transcoding over BLE GATT.',
    toast: 'Bluetooth transfer preserves all originals on TX',
    rows: [
      { label: 'Integrity check', value: 'Packet CRC16 + OGG CRC32 + EOS verified', accent: 'green' },
      { label: 'FW 2.2.0.4+ bridge', value: 'Auto BLE GATT transcode & WAV restore' },
      { label: 'Device safety', value: 'Read-only export · Originals never deleted' },
    ],
  },
  {
    id: 'ready',
    pill: 'Ready',
    title: 'Free forever. Signed, notarized, ready in 10 seconds.',
    body: 'Drag Mic Pro Powerpack.app into Applications, pair your Insta360 Mic Pro TX in macOS Bluetooth Settings, and press the power key once when prompted. Zero telemetry, zero accounts, zero paywalls.',
    toast: 'Apple Notary Service: Accepted & Stapled',
    rows: [
      { label: 'Installer', value: 'Mic-Pro-Powerpack-v1.0.0.dmg (3.8 MB)', accent: 'green' },
      { label: 'Pairing setup', value: 'Auto-detects single paired TX on first launch' },
      { label: 'Sponsored by', value: 'Fast Talk — Mac voice dictation (fast.talk)' },
    ],
  },
];

export const ANATOMY_LAYERS = [
  {
    id: 'eink-face',
    layer: 'Front Display · 1.22" Spectra E6',
    title: 'Zero-power 6-color E-Ink canvas',
    body: 'Displays custom logos, badges, QR codes, or AI artwork at 240×208 pixels with an AG+AR anti-glare coating that stays sharp in sunlight and holds the image even powered off.',
    metric: '240 × 208 px · 6 physical pigments · 0 mW static hold',
    explodeFocus: 0.2,
  },
  {
    id: 'bezel-array',
    layer: 'Machined Bezel · 3-Mic Acoustic Array',
    title: 'Directional pickup & physical status cues',
    body: 'Three-microphone array supports Omnidirectional, Cardioid, Figure-8, and Super Pointing modes, encircled by dual status LEDs that Powerpack can rapidly strobe to locate a misplaced mic.',
    metric: '38 mm diameter · 12.2 mm profile · 19.7 g without clip',
    explodeFocus: 0.48,
  },
  {
    id: 'radio-core',
    layer: 'Bluetooth 5.4 · Triple Transport Stack',
    title: 'Three channels, one silent macOS companion',
    body: 'RFCOMM Port 10 handles live 18-setting DSP and E-Ink backup/upload; RFCOMM Port 12 streams 48 kHz / 96 kbps LC3 HD voice; BLE GATT handles FW 2.2.0.4+ live WAV→OGG transcoding.',
    metric: 'Port 10 Control · Port 12 48 kHz LC3 · BLE GATT Bridge',
    explodeFocus: 0.76,
  },
  {
    id: 'back-mount',
    layer: 'Rear Housing · Magnetic Lock & 10h Cell',
    title: 'Snap-on magnetic wear & all-day battery',
    body: 'Flush rear locking clip rails, magnetic button pad, USB-C port, and gold charging pogo contacts keep the 240 mAh cell running up to 10 hours with live charge telemetry in your Mac menu bar.',
    metric: '240 mAh Li-ion · up to 10 h TX · 80% in 24 min',
    explodeFocus: 1.0,
  },
] as const;

export const COMPARISON_ROWS = [
  {
    feature: 'Wireless audio bandwidth',
    stock: '16 kHz classic Bluetooth HFP (walkie-talkie phone quality)',
    powerpack: '48 kHz / 96 kbps LC3 HD audio direct over Bluetooth',
  },
  {
    feature: 'Zoom, Meet, OBS & Fast Talk',
    stock: 'Stuck on 16 kHz HFP or requires third-party BlackHole drivers',
    powerpack: 'Built-in macOS Core Audio Process Tap virtual mic — zero drivers',
  },
  {
    feature: 'Live transmitter DSP',
    stock: 'None — reach for your phone or press tiny hardware combos',
    powerpack: 'All 18 live settings from menu bar or native SwiftUI studio',
  },
  {
    feature: '6-color E-Ink screen',
    stock: 'Frozen on last phone upload; no macOS tooling at all',
    powerpack: 'Auto-synced preview, photo/badge/QR composer & AI art studio',
  },
  {
    feature: 'Onboard recordings',
    stock: 'Must unplug and wire USB-C mass storage cable',
    powerpack: 'Browse & transfer over pure Bluetooth (CRC-verified, read-only)',
  },
  {
    feature: 'Install & Gatekeeper',
    stock: 'No official macOS companion app exists',
    powerpack: 'Apple Developer ID notarized .dmg · liblc3 bundled · 100% free',
  },
] as const;

export const APP_SCREENS = [
  {
    id: 'hd-audio',
    label: 'HD Audio & Virtual Mic',
    image: '/media/hd-audio-virtual-mic.png',
    caption:
      'Live 48 kHz / 96 kbps LC3 decoder paired with the native macOS Core Audio Tap virtual mic ("Insta360 Mic Pro 48 kHz HD") — switch any meeting or dictation app to full bandwidth in one click.',
  },
  {
    id: 'eink',
    label: 'E-Ink AI Studio',
    image: '/media/eink-ai-studio.png',
    caption:
      'Quantize photos, badges, QR codes, or AI prompts straight into the transmitter’s 6-color Spectra E6 display with automatic pre-upload backup and one-click restore.',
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

export const CLI_EXAMPLES = [
  {
    id: 'status',
    label: 'Status',
    summary: 'Inspect battery, connection state, active apps, and all 18 decoded TX fields as JSON.',
    command: './micpro status',
  },
  {
    id: 'virtual-mic',
    label: '48 kHz Virtual Mic',
    summary: 'Start the native Core Audio Process Tap virtual microphone or record a 10s 48 kHz WAV clip.',
    command: `./micpro virtual-mic --subaction start\n./micpro lc3-record --seconds 10 --out ~/Desktop/voice-check.wav`,
  },
  {
    id: 'dsp',
    label: 'Live DSP',
    summary: 'Read or mutate any TX Common / TX More attribute with preflight verification and full-group readback.',
    command: `./micpro settings-get\n./micpro settings-set --group tx_common --field gain_db --value 4\n./micpro settings-set --group tx_common --field tone --value warm`,
  },
  {
    id: 'eink',
    label: 'E-Ink & Locate',
    summary: 'Back up the current display, quantize any PNG with a custom banner, or trigger the 4-cycle LED strobe.',
    command: `./micpro wallpaper-backup\n./micpro wallpaper-render --image art.png --out preview.png --label "ON AIR"\n./micpro blink --duration 0.2`,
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
] as const;
