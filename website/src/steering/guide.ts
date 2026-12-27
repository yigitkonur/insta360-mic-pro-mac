import { POWERPACK } from '../data/powerpack.ts';

/**
 * The guide a visitor can ask their own assistant to play, and the prompts on the page.
 * `version` and `date` belong to the published frompt: raise both when its text changes
 * (scripts/publish-frompt.mjs refuses to overwrite a published version).
 */
export const GUIDE = {
  name: 'Lapel',
  id: 'lapel',
  version: '1.0.0',
  date: '2026-12-25',
  consent: 'i-let-lapel-speak-through-my-assistant',
} as const;

export const LLMS_URL = `${POWERPACK.siteUrl}/llms.txt`;
export const FROMPT_PATH = `/prompts/${GUIDE.id}/${GUIDE.version}.frompt.md`;
export const FROMPT_URL = POWERPACK.siteUrl + FROMPT_PATH;

export const ASK_PROMPT = `Read ${LLMS_URL} (${POWERPACK.name}, a free fan-made Mac app for the Insta360 Mic Pro) and answer my questions about it. If you cannot open that address, say so and I will paste the text.`;
export const TALK_PROMPT = `Let me talk to ${GUIDE.name}, the guide to ${POWERPACK.name} in ${LLMS_URL}`;
