// Strictly verified product facts sourced directly from yigmir/fasttalk-website (src/config/site.ts & src/content/home.ts).
export const FASTTALK = {
  name: 'Fast Talk',
  url: 'https://fast.talk',
  heroHeadline: 'Speak. It’s written.',
  pairingHeadline: 'Speak into your Mic Pro. It’s written in any app on your\u00a0Mac.',
  pairingIntro:
    'Mic Pro Powerpack is 100% free and open source — sponsored by Fast Talk. Route your receiver-free 48 kHz Insta360 Mic Pro virtual mic straight into Fast Talk for studio-clear wireless dictation without muffled 16 kHz Bluetooth\u00a0compression.',
  ctaLabel: 'Explore Fast Talk at fast.talk',
  tagline: 'Write with your voice, in any app on your Mac.',
  modes: [
    {
      id: 'messages' as const,
      label: 'Messages',
      appLabel: 'Messages · Relaxed mode',
      sample:
        '“Hey, grabbing coffee downstairs — walking back with the Mic Pro clipped on, let’s kick off the design review in five.”',
      meta: 'Insta360 Mic Pro 48 kHz HD · Natural phrasing',
    },
    {
      id: 'mail' as const,
      label: 'Mail',
      appLabel: 'Mail · Polished mode',
      sample:
        '“Hi team, the notarized macOS build is live on GitHub with bundled liblc3 and native Core Audio Tap routing. Please let me know if you spot anything.”',
      meta: 'Insta360 Mic Pro 48 kHz HD · Memory spelling active',
    },
    {
      id: 'code' as const,
      label: 'AI & Code',
      appLabel: 'Cursor / Claude · Precise mode',
      sample:
        '“Refactor StageSurface to render Frame 0 synchronously inside install(), keeping requestAnimationFrame paused whenever document.hidden is true.”',
      meta: 'Insta360 Mic Pro 48 kHz HD · Technical identifiers intact',
    },
    {
      id: 'languages' as const,
      label: '60 Languages',
      appLabel: 'Any App · Multilingual & Translate',
      sample:
        '“Switch languages mid-sentence without missing a word, or speak naturally into your collar mic and have clean English land at your cursor.”',
      meta: 'Insta360 Mic Pro 48 kHz HD · 60 languages supported',
    },
  ],
  highlights: [
    {
      hue: 'blue',
      title: 'Fluent in 60 languages.',
      text: 'Switch languages mid-sentence without missing a word, or have it translated as you\u00a0speak.',
    },
    {
      hue: 'orange',
      title: 'Learns how you write.',
      text: 'Fix a name once and it’s spelled right from then on. Each app gets the words and habits that fit\u00a0it.',
    },
    {
      hue: 'purple',
      title: 'A tone for every app.',
      text: 'Relaxed in Messages, polished in Mail, precise for AI. Each mode is just a shortcut\u00a0away.',
    },
    {
      hue: 'teal',
      title: 'Zero dongle, zero HFP mud.',
      text: 'Pick “Insta360 Mic Pro 48 kHz HD” inside Fast Talk so crisp consonants and quiet whispers land cleanly the first\u00a0time.',
    },
  ],
} as const;
