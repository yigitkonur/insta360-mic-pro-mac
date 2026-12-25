import {
  ANATOMY_LAYERS,
  APP_SCREENS,
  AUDIO_MODE_NOTES,
  DSP_PRESET_NOTES,
  ECOSYSTEM_ROW_1,
  ECOSYSTEM_ROW_2,
  FAQ_ITEMS,
  FEATURE_CARDS,
  HOW_FACTS,
  LOOP_STEPS,
  POWERPACK,
  TRUST_CARDS,
  VALUE_STATS,
} from '../data/powerpack.ts';
import { FASTTALK } from '../data/fasttalk.ts';

/** Every fact below is read from src/data, so the texts cannot disagree with the page. */

export const plain = (text: string) => text.replace(/\u00a0/g, ' ');
export const page = (anchor: string) => `${POWERPACK.siteUrl}/${anchor}`;
export const lines = (items: string[]) => items.map((item) => `- ${plain(item)}`).join('\n');

/** One value per build, so /llms.txt and /index.md stay byte-identical. */
export const BUILT_ON = new Date().toISOString().slice(0, 10);

const priceStat = VALUE_STATS.find((stat) => stat.value === '$0');
if (!priceStat) throw new Error('src/data/powerpack.ts no longer states the price as $0: rewrite the price facts.');

export const FEATURES = lines(
  FEATURE_CARDS.map((card) => `${card.title} ${card.body} ${page(card.href)}`),
);

export const HOW = lines(HOW_FACTS.map((fact) => `${fact.title}. ${fact.body}`));

export const SOUND = `${lines([
  `With ${POWERPACK.name}: ${AUDIO_MODE_NOTES['lc3-48k'].summary}`,
  AUDIO_MODE_NOTES['hfp-16k'].summary,
  `The microphone to choose in Zoom, Meet, OBS or any other app is called "${POWERPACK.virtualMicName}".`,
])}

| Preset | What the site says it is for |
|---|---|
${Object.values(DSP_PRESET_NOTES)
  .map((preset) => `| ${preset.badge.replace(' preset', '')} | ${plain(preset.summary)} |`)
  .join('\n')}`;

export const HARDWARE = lines(ANATOMY_LAYERS.map((layer) => `${layer.title}. ${layer.body}`));

export const NUMBERS = lines(
  VALUE_STATS.filter((stat) => stat !== priceStat).map((stat) => `${stat.value} ${stat.label}`),
);

export const PRICE = `${priceStat.value} ${priceStat.label} The site lists no paid plan, no trial and no offer code.`;

/** Changes with every release, so it stays out of the pinned frompt. */
export const RELEASE = lines([
  `When this text was built, on ${BUILT_ON}, the current version was ${POWERPACK.version}, a disk image of ${POWERPACK.dmgSizeLabel}. The page refreshes both by itself from ${POWERPACK.siteUrl}/api/latest-release. If a newer version stands there, that one is right and this line is old.`,
]);

export const GET_IT = lines([
  `Requirements: ${POWERPACK.requirements}.`,
  `Download: ${POWERPACK.siteUrl}${POWERPACK.dmgUrl} leads to the latest disk image.`,
  `Release notes: ${POWERPACK.releaseNotesUrl}`,
  `Source code: ${POWERPACK.repoUrl}`,
]);

const apps = [...ECOSYSTEM_ROW_1, ...ECOSYSTEM_ROW_2].map((app) => app.name).join(', ');

export const FIT = lines([
  `Fits: owners of an Insta360 Mic Pro whose Mac meets the requirements (${POWERPACK.requirements}) and who want its voice in Mac apps without the USB-C receiver.`,
  `Apps the site names: ${apps}. ${page('#ecosystem')}`,
  'Does not fit: a Mac outside those requirements, such as one with an Intel processor.',
  'Does not fit: anybody who needs an official Insta360 app. This one is fan-made and unofficial.',
]);

export const PRIVACY = lines([
  ...TRUST_CARDS.map((card) => `${card.title}. ${card.body}`),
  `Privacy details: ${POWERPACK.repoUrl}/blob/main/PRIVACY.md`,
]);

export const SPONSOR = lines([
  `${FASTTALK.name} sponsors ${POWERPACK.name}. The site calls it "our Mac voice-typing app", so what this site says about it comes from its own makers. ${FASTTALK.url}`,
  FASTTALK.pairingIntro,
  `${FASTTALK.sampleLabel}.`,
]);

export const SPONSOR_DETAILS = lines(FASTTALK.highlights.map((item) => `${item.title} ${item.text}`));

export const FAQ = FAQ_ITEMS.map((item) => `**${plain(item.q)}** ${plain(item.a)}`).join('\n\n');

export const DAILY_FLOW = lines(LOOP_STEPS.map((step) => `${step.title}. ${step.body}`));

export const SCREENS = lines(APP_SCREENS.map((screen) => `${screen.label}: ${screen.caption}`));

/** What people ask and src/data does not answer. Remove a line here once the site states it. */
export const NOT_PUBLISHED = lines([
  `How the ${VALUE_STATS[0].value} clearer voice was measured, and any latency or Bluetooth range in numbers.`,
  'A version for Windows, iPhone, iPad or Android, and support for other Insta360 microphones.',
  'Which Mic Pro firmware versions work, and what using the app means for the Insta360 warranty.',
  'Whether two Mic Pro units work at the same time.',
  'Limits on screen artwork made from a prompt.',
  'Dates for future versions or features, and the number of users.',
  `Prices and plans of ${FASTTALK.name}: ${FASTTALK.url}`,
  'Prices of the Mic Pro itself.',
]);

export const CONTACT = POWERPACK.repoUrl;

export const WRITE_TO = `The site gives no email address. The project's public GitHub page is the place for questions, problems and ideas: ${CONTACT}`;

export const INDEPENDENCE = plain(POWERPACK.trademarkNotice);
