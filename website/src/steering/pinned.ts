import { FROMPT_PATH } from './guide.ts';
import { renderFrompt } from './frompt.ts';

/** Every published frompt, old versions included: address -> exact text. */
const files = import.meta.glob<string>('/src/prompts/**/*.frompt.md', {
  query: '?raw',
  import: 'default',
  eager: true,
});

export const PUBLISHED = Object.fromEntries(
  Object.entries(files).map(([path, text]) => [path.replace('/src', ''), text]),
);

const current = PUBLISHED[FROMPT_PATH];
if (!current) throw new Error(`${FROMPT_PATH} is not published yet: run "npm run frompt:publish".`);
if (current !== renderFrompt()) {
  console.warn(
    `[steering] The facts or the guide changed after ${FROMPT_PATH} was published. That text stays as it is. To pin the new one, raise GUIDE.version and GUIDE.date in src/steering/guide.ts and run "npm run frompt:publish".`,
  );
}

const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(current));

/** SHA-256 of the bytes that /prompts/… serves for the current version. */
export const FROMPT_SHA256 = Array.from(new Uint8Array(digest), (byte) =>
  byte.toString(16).padStart(2, '0'),
).join('');
