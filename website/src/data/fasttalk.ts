// Strictly verified product facts sourced directly from yigmir/fasttalk-website (src/config/site.ts & src/content/home.ts).
export const FASTTALK = {
  name: 'Fast Talk',
  url: 'https://fast.talk',
  heroHeadline: 'Speak. It’s written.',
  pairingHeadline: 'Speak into your Mic Pro. It’s written in any app on your\u00a0Mac.',
  pairingIntro:
    'Mic Pro Powerpack is free and open source — sponsored by Fast Talk. Send your Mic Pro’s clear wireless audio straight into Fast Talk to dictate naturally across the room without muffled Bluetooth\u00a0sound.',
  ctaLabel: 'Explore Fast Talk at fast.talk',
  tagline: 'Write with your voice, in any app on your Mac.',
  modes: [
    {
      id: 'messages' as const,
      label: 'Messages',
      appLabel: 'Messages · Relaxed',
      sample:
        '“Hey, grabbing coffee downstairs — walking back with my mic clipped on, let’s kick off the review in five.”',
    },
    {
      id: 'mail' as const,
      label: 'Mail',
      appLabel: 'Mail · Polished',
      sample:
        '“Hi team, the new Mac build is ready to download and works straight over Bluetooth without the receiver. Let me know how it sounds on your next call.”',
    },
    {
      id: 'code' as const,
      label: 'Notes & AI',
      appLabel: 'Notes & AI · Precise',
      sample:
        '“Summarize the key decisions from this morning’s call into three short bullet points and draft a friendly follow-up for the design team.”',
    },
    {
      id: 'languages' as const,
      label: '60 Languages',
      appLabel: 'Any App · 60 Languages',
      sample:
        '“Switch languages mid-sentence without missing a word, or speak naturally into your collar mic and have clean text land right at your cursor.”',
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
      title: 'Walk around and write.',
      text: 'Clear wireless audio from your Mic Pro means quiet whispers and quick thoughts land accurately the first\u00a0time.',
    },
  ],
} as const;
