export const POWERPACK = {
  name: 'Mic Pro Powerpack',
  version: '1.3.1',
  tagline: 'Use your Insta360 Mic Pro on Mac without the receiver.',
  description:
    'Unofficial, fan-made free Mac app for Insta360 Mic Pro. Built by reverse-engineering the mic’s Bluetooth protocols so you can leave the USB-C receiver in your bag and get clear 48 kHz wireless voice with zero AirPods Max distortion, live controls, custom collar screen art, and cable-free recordings.',
  trademarkNotice:
    'Unofficial fan-made project. Mic Pro Powerpack was built purely for fun and shared free for fellow Mic Pro owners — with no affiliation, endorsement, or commercial interest with Insta360 (Arashi Vision Inc.). “Insta360” and “Mic Pro” are trademarks of their respective owners.',
  siteUrl: 'https://insta360micpro.com',
  repoUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac',
  releaseUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest',
  releaseNotesUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest',
  dmgUrl: '/download',
  dmgSizeLabel: '5.4 MB',
  requirements: 'macOS 15+ · Apple Silicon',
  virtualMicName: 'Insta360 Mic Pro - 48 kHz Hi-Fi',
} as const;

export interface OnboardingStepSpec {
  id: 'overview' | 'audio' | 'controls' | 'eink' | 'recordings';
  pill: string;
  title: string;
  body: string;
}

export const ONBOARDING_STEPS: OnboardingStepSpec[] = [
  {
    id: 'overview',
    pill: 'Overview',
    title: 'Use your Insta360 Mic Pro on Mac, no\u00a0receiver.',
    body: 'We reverse-engineered the Mic Pro’s Bluetooth protocols on top of open-source community work — so you can leave that chunky USB-C receiver out of your MacBook and go straight wireless in any\u00a0app.',
  },
  {
    id: 'audio',
    pill: 'Sound',
    title: 'Clearer voice over\u00a0Bluetooth.',
    body: 'Normally, your Mac squeezes wireless microphones down into flat phone-call audio. Powerpack skips that bottleneck so your voice lands crisp and full in Zoom, OBS, and Fast\u00a0Talk.',
  },
  {
    id: 'controls',
    pill: 'Controls',
    title: 'Tune your mic without reaching for your\u00a0phone.',
    body: 'Click any bar on the 3D mic controls or pick a preset below to switch sound profiles, flash the locate light on a messy desk, adjust gain, or\u00a0mute.',
  },
  {
    id: 'eink',
    pill: 'Screen',
    title: 'Refresh the screen on your\u00a0collar.',
    body: 'Change your Mic Pro’s 6-color display anytime from your Mac using photos, badges, or prompts — Powerpack always backs up your current screen first so you can undo in one\u00a0click.',
  },
  {
    id: 'recordings',
    pill: 'Recordings',
    title: 'Grab saved clips without taking it\u00a0off.',
    body: 'Browse recordings stored inside your Mic Pro and copy them straight to your Mac over Bluetooth. Originals always stay safely untouched on the\u00a0mic.',
  },
];

export const AUDIO_MODE_NOTES = {
  'lc3-48k': {
    badge: 'Studio voice unlocked',
    summary:
      'Smooth, full vocal clarity straight into Zoom, Google Meet, OBS, and Fast Talk — no USB-C receiver plugged into your MacBook.',
  },
  'hfp-16k': {
    badge: 'Standard Mac Bluetooth',
    summary:
      'What macOS gives you without Powerpack: thin, compressed phone-call audio that makes calls, recordings, and dictation miss crisp words.',
  },
} as const;

export const DSP_PRESET_NOTES = {
  studio: {
    badge: 'Studio preset',
    summary:
      'Balanced, crisp voice for quiet rooms and desk calls. Ready in one click from your menu bar.',
  },
  noisy: {
    badge: 'Noisy Room preset',
    summary:
      'Lifts background noise reduction so your voice cuts cleanly over cafés, traffic, or room echo.',
  },
  podcast: {
    badge: 'Podcast preset',
    summary:
      'Warms up your voice tone and keeps a safety backup track rolling inside your collar mic.',
  },
} as const;

export const HOW_FACTS = [
  {
    icon: 'dongle',
    title: 'Leave the receiver behind',
    body: 'No rectangle sticking out of your MacBook side ports. Direct Bluetooth frees every USB-C slot.',
  },
  {
    icon: 'driver',
    title: 'Zero AirPods distortion',
    body: 'Bundles a signed 48 kHz virtual mic that installs in one click — keeping AirPods Max & Bluetooth headphones crystal clear with zero BlackHole setup.',
  },
  {
    icon: 'shield',
    title: 'Never interrupts a live call',
    body: 'Detects when Zoom, Meet, or Fast Talk is actively listening and stays safely out of the way.',
  },
  {
    icon: 'open',
    title: 'One-tap mic authorization',
    body: 'Pair once in Mac Bluetooth settings and press the mic’s power button once when asked — ready in ten seconds.',
  },
] as const;

export const FEATURE_CARDS = [
  {
    id: 'lc3',
    art: '/media/3d/feat-lc3.webp',
    tint: 'is-cobalt',
    title: 'Clear studio voice in every Mac\u00a0app.',
    body: 'Skip the muffled Bluetooth headset sound and speak naturally in Zoom, Meet, OBS, and Fast\u00a0Talk.',
    cta: 'Try it in 3D',
    href: '#onboarding',
    heroStep: 'audio',
  },
  {
    id: 'dsp',
    art: '/media/3d/feat-dsp.webp',
    tint: 'is-stone',
    title: 'Every mic setting, one click\u00a0away.',
    body: 'Adjust volume, noise canceling, voice tone, pickup direction, and locate lights right from your\u00a0Mac.',
    cta: 'Try live presets',
    href: '#onboarding',
    heroStep: 'controls',
  },
  {
    id: 'eink',
    art: '/media/3d/feat-eink.webp',
    tint: 'is-warm',
    title: 'Customize the screen on your\u00a0collar.',
    body: 'Upload photos, create name badges or QR codes, or generate artwork from a short prompt — with instant\u00a0undo.',
    cta: 'See the 3D screen',
    href: '#onboarding',
    heroStep: 'eink',
  },
  {
    id: 'ble',
    art: '/media/3d/feat-ble.webp',
    tint: 'is-mint',
    title: 'Pull recordings without plugging\u00a0in.',
    body: 'See the clips saved inside your mic and copy them straight to your Mac over Bluetooth while originals stay\u00a0safe.',
    cta: 'See wireless transfer',
    href: '#onboarding',
    heroStep: 'recordings',
  },
  {
    id: 'menubar',
    art: '/media/3d/feat-menubar.webp',
    tint: 'is-violet',
    title: 'Lives quietly in your menu\u00a0bar.',
    body: 'Mute, start recording, check battery, and switch audio outputs in a single click without opening a full\u00a0window.',
    cta: 'See the Mac app',
    href: '#app-showcase',
    heroStep: '',
  },
  {
    id: 'cli',
    art: '/media/3d/feat-cli.webp',
    tint: 'is-slate',
    title: 'Works with Raycast & Stream\u00a0Deck.',
    body: 'Trigger mute, switch voice presets, or update your collar badge from keyboard shortcuts or quick\u00a0scripts.',
    cta: 'Learn more in FAQ',
    href: '#faq',
    heroStep: '',
  },
] as const;

export const ANATOMY_LAYERS = [
  {
    id: 'eink-face',
    index: '01',
    title: 'The color screen on the front',
    body: 'Show your logo, an “ON AIR” badge, a QR code, or custom art that stays crisp in bright sunlight and stays visible even when the mic is\u00a0off.',
    explodeFocus: 0.22,
    yaw: -0.22,
  },
  {
    id: 'bezel-array',
    index: '02',
    title: 'Three built-in microphones & locate light',
    body: 'Pick up the whole room, focus tightly on your own voice, or capture two people across a table — and flash the ring light whenever your mic hides under a\u00a0notebook.',
    explodeFocus: 0.52,
    yaw: -0.58,
  },
  {
    id: 'radio-core',
    index: '03',
    title: 'Direct Mac Bluetooth engine',
    body: 'Reverse-engineered Bluetooth communication sends clear voice, setting changes, screen art, and saved recordings straight to your Mac with zero receiver plugged\u00a0in.',
    explodeFocus: 0.82,
    yaw: -1.02,
  },
  {
    id: 'back-mount',
    index: '04',
    title: 'Magnetic wear & all-day battery',
    body: 'Snap it onto your shirt or collar and see your exact battery level right in your Mac menu bar for up to 10 hours of\u00a0talking.',
    explodeFocus: 0.16,
    yaw: 2.75,
  },
] as const;

export const LOOP_STEPS = [
  {
    id: 'pair',
    label: 'Pair',
    pinClass: 'is-top at-n90',
    title: 'Pair once and forget about cables',
    body: 'Connect your Mic Pro in Mac Bluetooth settings once. Every time you turn it on after that, Powerpack finds it right away in your menu\u00a0bar.',
  },
  {
    id: 'sound',
    label: 'Clear voice',
    pinClass: 'is-right at-n30',
    title: 'Sound like a studio mic in every app',
    body: 'Choose Insta360 Mic Pro - 48 kHz Hi-Fi in Zoom, Meet, OBS, or Fast Talk. Your voice arrives crisp and full while your AirPods Max stay distortion-free.',
  },
  {
    id: 'controls',
    label: 'Live settings',
    pinClass: 'is-right at-30',
    title: 'Change sound settings mid-call',
    body: 'Cut out café noise, switch to a warmer podcast voice, or mute in one click — no fumbling with tiny buttons on your\u00a0collar.',
  },
  {
    id: 'screen',
    label: 'Screen art',
    pinClass: 'is-bottom at-90',
    title: 'Match your collar screen to the moment',
    body: 'Put up a studio badge, your channel logo, or a generated illustration in seconds, knowing your previous screen is always safely backed\u00a0up.',
  },
  {
    id: 'clips',
    label: 'Recordings',
    pinClass: 'is-left at-150',
    title: 'Bring saved clips straight to your Mac',
    body: 'Listen to recordings stored inside your mic and copy the ones you need over Bluetooth — no unplugging, no deleting\u00a0originals.',
  },
  {
    id: 'dictate',
    label: 'Dictate',
    pinClass: 'is-left at-210',
    title: 'For dictation on your Mac, try Fast Talk',
    body: 'Pair Powerpack’s clear wireless audio with Fast Talk to dictate messages, emails, and notes in any Mac app without sitting glued to your\u00a0desk.',
  },
] as const;

export const ECOSYSTEM_ROW_1 = [
  { name: 'Fast Talk', logo: '', isFastTalk: true },
  { name: 'Zoom', logo: '/media/logos/zoom.webp' },
  { name: 'Google Meet', logo: '/media/logos/meet.webp' },
  { name: 'OBS Studio', logo: '/media/logos/obs.webp' },
  { name: 'Discord', logo: '/media/logos/discord.webp' },
  { name: 'Slack', logo: '/media/logos/slack.webp' },
  { name: 'Loom', logo: '/media/logos/loom.webp' },
  { name: 'Riverside', logo: '/media/logos/riverside.webp' },
] as const;

export const ECOSYSTEM_ROW_2 = [
  { name: 'Microsoft Teams', logo: '/media/logos/teams.webp' },
  { name: 'YouTube', logo: '/media/logos/youtube.webp' },
  { name: 'Twitch', logo: '/media/logos/twitch.webp' },
  { name: 'Spotify', logo: '/media/logos/spotify.webp' },
  { name: 'Descript', logo: '/media/logos/descript.webp' },
  { name: 'DaVinci Resolve', logo: '/media/logos/blackmagic.webp' },
  { name: 'Audacity', logo: '/media/logos/audacity.webp' },
  { name: 'Raycast', logo: '/media/logos/raycast.webp' },
  { name: 'Stream Deck', logo: '/media/logos/elgato.webp' },
] as const;

export const VALUE_STATS = [
  {
    value: '3×',
    label: 'clearer wireless voice than standard Mac Bluetooth — crisp speech instead of muffled headset sound.',
  },
  {
    value: '18',
    label: 'live mic controls right from your Mac menu bar — gain, noise canceling, tone, mute, and locate.',
  },
  {
    value: '6',
    label: 'colors on the collar screen, customizable from any photo, badge, QR code, or short prompt.',
  },
  {
    value: '$0',
    label: 'forever. Free, open source, and sponsored by Fast Talk so every Mic Pro owner can use it.',
  },
] as const;

export const APP_SCREENS = [
  {
    id: 'hd-audio',
    label: 'Clear Audio',
    isPopover: false,
    image: '/media/hd-audio-virtual-mic.png',
    summary: 'Switch on clear wireless audio and pick your virtual mic in one click.',
    caption:
      'Turn on full-clarity wireless audio, listen live in headphones, or test a quick recording right inside the Mac window.',
  },
  {
    id: 'popover',
    label: 'Menu Bar',
    isPopover: true,
    image: '/media/menubar-popover.png',
    summary: 'Mute, record, and switch presets fast without opening a big window.',
    caption:
      'Lives quietly in your menu bar — mute, adjust gain, toggle noise canceling, and check battery in one click.',
  },
  {
    id: 'eink',
    label: 'Screen Studio',
    isPopover: false,
    image: '/media/eink-ai-studio.png',
    summary: 'Drop in photos, badges, QR codes, or generate artwork — old screen saved first.',
    caption:
      'See what is currently on your mic, drop in custom graphics, or describe an illustration to create 6-color collar art.',
  },
  {
    id: 'settings',
    label: 'Mic Settings',
    isPopover: false,
    image: '/media/mic-settings.png',
    summary: 'Fine-tune tone, noise canceling, pickup angle, and locate lights.',
    caption:
      'Adjust voice warmth, background noise reduction, pickup direction, safety backup recording, and locate lights live.',
  },
  {
    id: 'recordings',
    label: 'Recordings',
    isPopover: false,
    image: '/media/recordings-bluetooth.png',
    summary: 'Browse saved clips on your mic and copy them wirelessly over Bluetooth.',
    caption:
      'See every recording saved inside your Mic Pro and pull copies straight to Finder without unplugging from your collar.',
  },
] as const;

export const TRUST_CARDS = [
  {
    focus: 0 as const,
    icon: '/media/3d/trust-local.webp',
    title: 'Private on your Mac',
    body: 'Your voice, settings, and recordings stay on your computer. No accounts, no analytics, no background uploads.',
  },
  {
    focus: 1 as const,
    icon: '/media/3d/trust-backup.webp',
    title: 'Always backs up your screen',
    body: 'Saves whatever is already on your mic before writing a new image, so you can always restore the original in one click.',
  },
  {
    focus: 2 as const,
    icon: '/media/3d/trust-notarized.webp',
    title: 'Originals stay untouched',
    body: 'Copying recordings over Bluetooth only saves a copy to your Mac — nothing stored on your mic is ever erased.',
  },
] as const;

export const FAQ_ITEMS = [
  {
    q: 'Is this an official Insta360 app?',
    a: 'No — Mic Pro Powerpack is an independent, fan-made open-source project built purely for fun after reverse-engineering the mic’s Bluetooth protocols. We have no affiliation, partnership, or commercial interest with Insta360 (Arashi Vision Inc.). “Insta360” and “Mic Pro” are trademarks of their respective owners.',
  },
  {
    q: 'Is it really free — what’s the catch?',
    a: 'No catch at all. Mic Pro Powerpack is free and open source on GitHub. It’s sponsored by Fast Talk — our Mac voice-typing app that works naturally with the Mic Pro’s clear wireless audio.',
  },
  {
    q: 'Do I need the USB-C receiver or third-party tools like BlackHole?',
    a: 'No. You can keep the chunky black USB-C receiver in your bag so nothing sticks out of your MacBook ports. Powerpack bundles its own signed one-click 48 kHz Virtual Microphone so Zoom, Meet, OBS, and Fast Talk get full studio voice while AirPods Max stay completely distortion-free.',
  },
  {
    q: 'How does it work with Fast Talk for wireless dictation?',
    a: 'For the best dictation experience on your Mac, install the built-in 48 kHz Virtual Mic in Powerpack (it auto-selects “Insta360 Mic Pro - 48 kHz Hi-Fi” when your mic connects) and turn on Fast Talk Instant Mode. You can stand up, pace the room, and dictate cleanly into any Mac app.',
  },
  {
    q: 'How do I install Mic Pro Powerpack?',
    a: 'Download the Mac disk image, drag Mic Pro Powerpack into your Applications folder, and open it. Every release is signed with an Apple Developer ID, checked by Apple for clean launches, and checks for future updates automatically with built-in release notes.',
  },
  {
    q: 'Which Macs does it work on?',
    a: 'Mic Pro Powerpack is built for Apple Silicon Macs (M1, M2, M3, M4, and newer) running macOS 15 or later.',
  },
  {
    q: 'Does it send my voice or recordings over the internet?',
    a: 'Never. Everything runs locally on your Mac. The app only touches the network to check for signed app updates (which you can turn off in Settings) or if you choose to generate new screen artwork from a text prompt in Screen Studio.',
  },
  {
    q: 'Can I control it from Raycast, Stream Deck, or my own shortcuts?',
    a: 'Yes. Powerpack includes a small local command helper in the repository so power users can trigger mute, switch voice presets, or update the collar screen from Raycast, Stream Deck, or scripts.',
  },
] as const;
