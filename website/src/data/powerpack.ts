export const POWERPACK = {
  name: 'Mic Pro Powerpack',
  version: '1.0.0',
  tagline: 'Use your Insta360 Mic Pro on Mac without the receiver.',
  description:
    'Unofficial, fan-made free Mac app for Insta360 Mic Pro. Clear studio voice over Bluetooth with no receiver, live menu bar controls, custom collar screen art, and cable-free recordings. Not affiliated with Insta360.',
  trademarkNotice:
    'Unofficial fan-made project. Mic Pro Powerpack was built purely for fun and shared free for fellow Mic Pro owners — with no affiliation, endorsement, or commercial interest with Insta360 (Arashi Vision Inc.). “Insta360” and “Mic Pro” are trademarks of their respective owners.',
  siteUrl: 'https://insta360micpro.com',
  repoUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac',
  releaseUrl: 'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest',
  dmgUrl:
    'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/download/v1.0.0/Mic-Pro-Powerpack-v1.0.0.dmg',
  dmgSizeLabel: '3.8 MB',
  requirements: 'Apple Silicon Macs (macOS 15+)',
  virtualMicName: 'Insta360 Mic Pro 48 kHz HD',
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
    title: 'Use your Insta360 Mic Pro on Mac, no\u00a0receiver.',
    body: 'Leave the USB-C dongle in your bag. Clip on your mic and get clear studio voice, live controls, custom screen art, and wireless recordings right from your Mac menu\u00a0bar.',
    toast: 'Drag the mic to look around',
    rows: [
      { label: 'Price', value: 'Free forever · Open source', accent: 'green' },
      { label: 'Receiver dongle', value: 'Not needed — direct Bluetooth', accent: 'green' },
      { label: 'Works on', value: 'Apple Silicon Macs (macOS 15+)' },
    ],
  },
  {
    id: 'audio',
    pill: 'Sound',
    title: 'Clear studio voice. No muffled phone\u00a0sound.',
    body: 'Normally, Mac squeezes Bluetooth microphones into flat headset audio. Powerpack unlocks your Mic Pro’s real sound straight into Zoom, OBS, and Fast\u00a0Talk.',
    toast: 'Clear studio voice active',
    rows: [
      { label: 'Voice quality', value: 'Full studio clarity (48 kHz)', accent: 'blue' },
      { label: 'Extra drivers', value: 'None — works out of the box', accent: 'green' },
      { label: 'Live calls', value: 'Protects apps already using your mic' },
    ],
  },
  {
    id: 'controls',
    pill: 'Controls',
    title: 'Tune your mic without reaching for your\u00a0phone.',
    body: 'Mute, hit record, adjust gain, cut background noise, warm up your voice, or flash the light to spot your mic on a messy desk — all from one quiet\u00a0window.',
    toast: 'Studio profile active on mic',
    rows: [
      { label: 'Active preset', value: 'Studio · Clean room · Bright voice', accent: 'blue' },
      { label: 'Live settings', value: 'Gain, mute, noise canceling, tone & more' },
      { label: 'Find my mic', value: 'Flashes the light & buzzes the mic' },
    ],
  },
  {
    id: 'eink',
    pill: 'Screen',
    title: 'Put anything on the screen on your\u00a0collar.',
    body: 'Drop in a photo, type a live badge, make a QR code, or describe an idea to create artwork. Your current screen is always backed up first so you can switch back\u00a0anytime.',
    toast: 'Screen updated in 6 colors',
    rows: [
      { label: 'Collar display', value: '6 colors · stays sharp in sunlight' },
      { label: 'Safe restore', value: 'Always backs up your old screen first', accent: 'green' },
      { label: 'Always visible', value: 'Holds the picture even when powered off' },
    ],
  },
  {
    id: 'recordings',
    pill: 'Recordings',
    title: 'Copy recordings off your mic with no\u00a0cable.',
    body: 'See every clip saved inside your Mic Pro and copy them straight to your Mac over Bluetooth. Your originals stay safely untouched on the\u00a0mic.',
    toast: 'Click any clip to preview wireless copy',
    rows: [
      { label: 'Transfer', value: 'Direct over Bluetooth — stay clipped on', accent: 'green' },
      { label: 'Originals', value: 'Never deleted from your mic' },
      { label: 'Ready to use', value: 'Plays right away in Finder or your editor' },
    ],
  },
  {
    id: 'ready',
    pill: 'Download',
    title: 'Free for Mac. Ready in ten\u00a0seconds.',
    body: 'Drop Mic Pro Powerpack into Applications, pair your mic in Mac Bluetooth settings, and press the mic’s power button once when asked. No account, no sign-in, no\u00a0catch.',
    toast: 'Free Mac app · ready in seconds',
    rows: [
      { label: 'Download size', value: '3.8 MB · Free forever', accent: 'green' },
      { label: 'First launch', value: 'Finds your paired mic automatically' },
      { label: 'Made possible by', value: 'Fast Talk — voice typing for Mac' },
    ],
  },
];

export const AUDIO_MODE_SPECS = {
  'lc3-48k': [
    { label: 'Voice quality', value: 'Full studio clarity (48 kHz)', accent: 'blue' },
    { label: 'Extra drivers', value: 'None — works out of the box', accent: 'green' },
    { label: 'Live calls', value: 'Protects apps already using your mic' },
  ],
  'hfp-16k': [
    { label: 'Voice quality', value: 'Muffled phone-call audio (16 kHz)', accent: 'amber' },
    { label: 'What gets lost', value: 'Crisp voices, whispers, and warmth', accent: 'amber' },
    { label: 'Mic controls', value: 'None available on Mac' },
  ],
} as const;

export const DSP_PRESET_SPECS = {
  studio: [
    { label: 'Active preset', value: 'Studio · Clean room · Bright voice', accent: 'blue' },
    { label: 'Live settings', value: 'Gain, mute, noise canceling, tone & more' },
    { label: 'Find my mic', value: 'Flashes the light & buzzes the mic' },
  ],
  noisy: [
    { label: 'Active preset', value: 'Noisy Room · Strong noise canceling', accent: 'green' },
    { label: 'Voice focus', value: 'Keeps your voice clear over cafés & traffic' },
    { label: 'Confirmation', value: 'Gentle buzz on the mic when switched' },
  ],
  podcast: [
    { label: 'Active preset', value: 'Podcast · Warm, rich vocal tone', accent: 'amber' },
    { label: 'Backup track', value: 'Saves a safety recording inside the mic' },
    { label: 'Confirmation', value: 'Gentle buzz on the mic when switched' },
  ],
} as const;

export const HOW_FACTS = [
  {
    icon: 'dongle',
    title: 'Leave the receiver behind',
    body: 'Connects straight to your Mac’s built-in Bluetooth so every USB-C port stays\u00a0free.',
  },
  {
    icon: 'driver',
    title: 'Nothing extra to install',
    body: 'Works right out of the box with Zoom, OBS, and Fast Talk — no virtual cables or extra\u00a0setup.',
  },
  {
    icon: 'shield',
    title: 'Never interrupts a live call',
    body: 'Knows when another app is already listening to your mic and stays safely out of the\u00a0way.',
  },
  {
    icon: 'open',
    title: 'Free, with no account',
    body: 'Open-source and free forever. No sign-ups, no paywalls, and no background\u00a0tracking.',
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
    cta: 'Paint the 3D screen',
    href: '#onboarding',
    heroStep: 'eink',
  },
  {
    id: 'ble',
    art: '/media/3d/feat-ble.webp',
    tint: 'is-mint',
    title: 'Pull recordings without plugging\u00a0in.',
    body: 'See the clips saved inside your mic and copy them straight to your Mac over Bluetooth while originals stay\u00a0safe.',
    cta: 'See wireless clips',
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
    body: 'Show your logo, a quick “ON AIR” sign, a QR code, or custom art that stays crisp in bright sunlight and stays visible even when the mic is\u00a0off.',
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
    body: 'Sends full-clarity voice, live setting changes, screen art, and saved recordings straight to your Mac at the same time — no receiver plugged\u00a0in.',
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
    body: 'Choose Insta360 Mic Pro 48 kHz HD in Zoom, Meet, OBS, or Fast Talk. Your voice arrives crisp and full instead of tinny phone-call\u00a0audio.',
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
    title: 'Talk across the room and watch it write',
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

export const COMPARISON_ROWS = [
  {
    feature: 'Wireless sound on Mac',
    stock: 'Muffled phone-call quality over standard Bluetooth',
    powerpack: 'Clear, full studio voice straight over Bluetooth',
  },
  {
    feature: 'Zoom, Meet, OBS & Fast Talk',
    stock: 'Sounds flat unless you plug in the USB-C receiver',
    powerpack: 'Ready in every app with no receiver and no extra drivers',
  },
  {
    feature: 'Changing mic settings',
    stock: 'Reach for your phone or guess button combinations',
    powerpack: 'Every control live in your Mac menu bar',
  },
  {
    feature: 'The front color screen',
    stock: 'Stuck on whatever you last uploaded from your phone',
    powerpack: 'Update with photos, badges, QR codes, or AI art from Mac',
  },
  {
    feature: 'Saved mic recordings',
    stock: 'Take the mic off and plug in a USB-C cable',
    powerpack: 'Browse and copy clips wirelessly over Bluetooth',
  },
] as const;

export const APP_SCREENS = [
  {
    id: 'hd-audio',
    label: 'Clear Audio',
    image: '/media/hd-audio-virtual-mic.png',
    caption:
      'Turn on full-clarity wireless audio in one click, hear yourself live in headphones, or test your voice with a quick recording.',
  },
  {
    id: 'eink',
    label: 'Screen Studio',
    image: '/media/eink-ai-studio.png',
    caption:
      'See what is currently on your mic, drop in photos or badges, or describe an illustration — your old screen is always saved first.',
  },
  {
    id: 'popover',
    label: 'Menu Bar',
    image: '/media/menubar-popover.png',
    caption:
      'Mute, start recording, adjust gain, toggle noise canceling, and check battery right from your menu bar.',
  },
  {
    id: 'settings',
    label: 'Mic Settings',
    image: '/media/mic-settings.png',
    caption:
      'Fine-tune voice warmth, background noise reduction, pickup direction, safety backup recording, and locate lights.',
  },
  {
    id: 'recordings',
    label: 'Recordings',
    image: '/media/recordings-bluetooth.png',
    caption:
      'See every recording saved on your mic and copy them straight to your Mac over Bluetooth without touching a cable.',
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
    a: 'No — Mic Pro Powerpack is an independent, fan-made open-source project built purely for fun for fellow Mic Pro owners. We have no affiliation, partnership, or commercial interest with Insta360 (Arashi Vision Inc.). “Insta360” and “Mic Pro” are trademarks of their respective owners.',
  },
  {
    q: 'Is it really free — what’s the catch?',
    a: 'No catch at all. Mic Pro Powerpack is free and open source on GitHub. It’s sponsored by Fast Talk, our Mac voice-typing app that pairs naturally with the Mic Pro’s clear wireless audio.',
  },
  {
    q: 'Do I need the USB-C receiver or extra audio software?',
    a: 'No. Powerpack talks straight to your Mic Pro over your Mac’s built-in Bluetooth and shows up automatically as a microphone in Zoom, Meet, OBS, and Fast Talk — no dongle and no third-party audio drivers.',
  },
  {
    q: 'How does it work with Fast Talk for wireless dictation?',
    a: 'Turn on the clear virtual mic in Powerpack, then select “Insta360 Mic Pro 48 kHz HD” inside Fast Talk. You can stand up, walk around the room, and dictate into Slack, Mail, or your notes with studio clarity.',
  },
  {
    q: 'Which Macs does it work on?',
    a: 'Mic Pro Powerpack is built for Apple Silicon Macs (M1, M2, M3, M4, and newer) running macOS 15 or later.',
  },
  {
    q: 'Does it send my voice or recordings over the internet?',
    a: 'Never. Everything runs locally on your Mac. The only time the app touches the network is if you choose to generate new screen artwork from a text prompt in Screen Studio.',
  },
  {
    q: 'Can I still use the USB-C receiver or the Insta360 phone app?',
    a: 'Yes. Powerpack never changes your mic’s firmware or breaks pairing with your camera, receiver, or phone. Any artwork you put on the screen stays there everywhere you use the mic.',
  },
  {
    q: 'Can I control it from Raycast, Stream Deck, or my own shortcuts?',
    a: 'Yes. Powerpack includes a small local command helper in the repository so power users can trigger mute, switch voice presets, or update the collar screen from Raycast, Stream Deck, or scripts.',
  },
] as const;
