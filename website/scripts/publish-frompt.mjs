// Freezes the current guide as src/prompts/<id>/<version>.frompt.md. A published version never changes.
import { createHash } from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import { renderFrompt } from '../src/steering/frompt.ts';
import { FROMPT_PATH } from '../src/steering/guide.ts';

const file = path.join(import.meta.dirname, '../src', FROMPT_PATH);
const text = renderFrompt();
const published = await fs.readFile(file, 'utf8').catch(() => null);

if (published !== null && published !== text) {
  console.error(`${FROMPT_PATH} is already published with other bytes. Raise GUIDE.version and GUIDE.date in src/steering/guide.ts.`);
  process.exit(1);
}
await fs.mkdir(path.dirname(file), { recursive: true });
await fs.writeFile(file, text);
console.log(`${FROMPT_PATH}  sha256:${createHash('sha256').update(text).digest('hex')}`);
console.log(`public/_headers needs a block for this exact address (type and immutable cache).`);
