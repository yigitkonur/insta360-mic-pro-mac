// Strictly verified product facts sourced directly from yigmir/fasttalk-website (src/config/site.ts & src/content/home.ts).
export const FASTTALK = {
  name: 'Fast Talk',
  url: 'https://fast.talk',
  heroHeadline: 'Speak. It’s written.',
  pairingHeadline: 'Speak into your Mic Pro. It’s written in any app on your Mac.',
  pairingIntro:
    'Mic Pro Powerpack is 100% free and open source — sponsored by Fast Talk. Route your receiver-free 48 kHz Insta360 Mic Pro virtual mic straight into Fast Talk for studio-clear wireless dictation without muffled 16 kHz Bluetooth compression.',
  ctaLabel: 'Explore Fast Talk at fast.talk',
  tagline: 'Write with your voice, in any app on your Mac.',
  highlights: [
    {
      hue: 'blue',
      label: 'Languages',
      title: 'Fluent in 60 languages.',
      text: 'Switch languages mid-sentence without missing a word, or have it translated as you speak.',
    },
    {
      hue: 'orange',
      label: 'Memory',
      title: 'Learns how you write.',
      text: 'Fix a name once and it’s spelled right from then on. Each app gets the words and habits that fit it.',
    },
    {
      hue: 'purple',
      label: 'Modes',
      title: 'A tone for every app.',
      text: 'Relaxed in Messages, polished in Mail, precise for AI. Each mode is just a shortcut away.',
    },
    {
      hue: 'teal',
      label: '48 kHz Pairing',
      title: 'Zero dongle, zero HFP mud.',
      text: 'Pick “Insta360 Mic Pro 48 kHz HD” inside Fast Talk so crisp consonants and quiet whispers land cleanly the first time.',
    },
  ],
} as const;
