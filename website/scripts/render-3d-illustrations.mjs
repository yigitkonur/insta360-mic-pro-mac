// From any directory: node website/scripts/render-3d-illustrations.mjs
// Requires Google Chrome (or CHROME_PATH) and cwebp on PATH.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { copyFile, mkdir, mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { chromium } from 'playwright-core';

const root = fileURLToPath(new URL('../', import.meta.url));
const media = join(root, 'public/media');
const receipts = join(root, '.verify-3d/illustrations');
const jobs = [
  ...['pair', '48k', 'studio'].map((name) => ['step-' + name, 900, 720]),
  ...['lc3', 'dsp', 'eink', 'ble', 'menubar', 'cli'].map((name) => ['feat-' + name, 840, 840]),
  ...['notarized', 'local', 'backup'].map((name) => ['trust-' + name, 320, 320]),
  ['closing-dmg-mic', 960, 720],
  ['brand-logo', 256, 256],
  ['share-card', 1200, 630],
];

const requested = process.argv.slice(2);
for (const id of requested)
  assert(
    jobs.some(([name]) => name === id),
    'Unknown illustration ' + id,
  );
const selected = jobs.filter(([name]) => !requested.length || requested.includes(name));
const bundle = await build({
  absWorkingDir: root,
  entryPoints: ['src/three/illustrations/index.ts'],
  format: 'iife',
  globalName: 'illustrations',
  bundle: true,
  write: false,
});
const assets = await readFile(join(media, 'eink-zeo-hardware.png'));
async function capture(backend, temp) {
  const browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    args: ['--enable-webgl', '--use-gl=angle', '--use-angle=' + backend, '--enable-unsafe-swiftshader'],
  });
  try {
    const page = await browser.newPage({ deviceScaleFactor: 2 });
    await page.route('http://illustration.test/**', (route) => {
      const url = new URL(route.request().url());
      if (url.pathname === '/media/eink-zeo-hardware.png')
        return route.fulfill({ contentType: 'image/png', body: assets });
      return route.fulfill({ contentType: 'text/html', body: '<!doctype html><meta charset=utf-8>' });
    });
    await page.goto('http://illustration.test/');
    await page.addScriptTag({ content: bundle.outputFiles[0].text });
    const result = [];
    for (const [id, w, h] of selected) {
      const {
        png,
        bounds,
        backend: driver,
        source,
      } = await page.evaluate(
        ([name, width, height]) => window.illustrations.renderIllustration(name, width, height),
        [id, w, h],
      );
      if (backend === 'metal' && !/metal/i.test(driver)) throw Error('Metal request returned ' + driver);
      const social = id === 'share-card';
      const [left, top, right, bottom] = bounds;
      const fill = Math.max((right - left + 1) / w, (bottom - top + 1) / h);
      assert.deepEqual(source, [2 * w, 2 * h]);
      if (!social) {
        const maxFill = id === 'brand-logo' ? 0.94 : 0.76;
        assert(
          left > 0 && top > 0 && right < w - 1 && bottom < h - 1 && fill >= 0.62 && fill <= maxFill,
          id + ' frame ' + bounds + ' fill ' + fill,
        );
      } else assert.deepEqual(bounds, [0, 0, w - 1, h - 1]);
      const input = join(temp, id + '.png');
      await writeFile(input, Buffer.from(png.split(',')[1], 'base64'));
      const file = id + (social ? '.png' : '.webp');
      if (!social)
        execFileSync('cwebp', [
          '-quiet',
          '-q',
          '90',
          '-alpha_q',
          '100',
          '-m',
          '6',
          '-resize',
          String(w),
          String(h),
          input,
          '-o',
          join(temp, file),
        ]);
      const bytes = (await stat(join(temp, file))).size;
      assert(bytes > 1024, file + ' is unexpectedly small');
      result.push({ file, width: w, height: h, source, bounds, fill, bytes, driver });
      console.log(file, bytes + ' bytes', 'bounds ' + bounds, driver);
    }
    return result;
  } finally {
    await browser.close();
  }
}

const temp = await mkdtemp(join(tmpdir(), 'mic-pro-illustrations-'));
try {
  let results;
  try {
    results = await capture('metal', temp);
  } catch (error) {
    console.warn('Metal capture failed. Retrying on SwiftShader.', error.message);
    results = await capture('swiftshader', temp);
  }
  await mkdir(join(media, '3d'), { recursive: true });
  await mkdir(receipts, { recursive: true });
  for (const item of results) {
    const dest = item.file.endsWith('.webp') ? join(media, '3d') : media;
    await copyFile(join(temp, item.file), join(dest, item.file));
    if (item.file === 'brand-logo.webp') {
      execFileSync('sips', ['-s', 'format', 'png', '-z', '256', '256', join(temp, 'brand-logo.png'), '--out', join(media, 'brand-logo-3d.png')]);
    }
  }
  if (results.length === jobs.length)
    await writeFile(join(receipts, 'render.json'), JSON.stringify(results, null, 2) + '\n');
} finally {
  await rm(temp, { recursive: true, force: true });
}
