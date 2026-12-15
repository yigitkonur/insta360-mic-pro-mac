import fs from 'node:fs/promises';
import http from 'node:http';
import path from 'node:path';
import { chromium } from 'playwright-core';

const rootDir = path.resolve(import.meta.dirname, '..');
const distDir = path.join(rootDir, 'dist');
const outDir = path.join(rootDir, '.verify-site');
const chromePath = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.woff2': 'font/woff2',
  '.json': 'application/json; charset=utf-8',
};

const BANNED_JARGON = [
  'notary',
  'notarized',
  'rfcomm',
  'ble gatt',
  'nyquist',
  'core audio tap',
  'crc16',
  'crc32',
  'sha-256',
  'gatekeeper',
  'local ipc',
];

function startStaticServer(dir) {
  return new Promise((resolve) => {
    const server = http.createServer(async (req, res) => {
      try {
        const urlPath = new URL(req.url || '/', 'http://127.0.0.1').pathname;
        let rel = decodeURIComponent(urlPath);
        if (rel.endsWith('/')) rel += 'index.html';
        const fullPath = path.resolve(dir, `.${rel}`);
        if (!fullPath.startsWith(dir)) {
          res.writeHead(403);
          res.end('Forbidden');
          return;
        }
        const data = await fs.readFile(fullPath);
        const ext = path.extname(fullPath).toLowerCase();
        res.writeHead(200, { 'Content-Type': MIME[ext] || 'application/octet-stream' });
        res.end(data);
      } catch {
        res.writeHead(404);
        res.end('Not found');
      }
    });
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      resolve({ server, port: typeof addr === 'object' && addr ? addr.port : 4321 });
    });
  });
}

async function scrollAndSnap(page, selector, filename, waitMs = 600) {
  await page.locator(selector).first().scrollIntoViewIfNeeded();
  await page.evaluate((sel) => {
    const el = document.querySelector(sel);
    if (!el) return;
    const top = el.getBoundingClientRect().top + window.scrollY - 76;
    window.scrollTo({ top: Math.max(0, top), behavior: 'instant' });
  }, selector);
  await page.waitForTimeout(waitMs);
  await page.screenshot({ path: path.join(outDir, filename) });
}

async function measureHeroTabs(page, captureTabs = false) {
  const stepIds = ['overview', 'audio', 'controls', 'eink', 'recordings', 'ready'];
  const metrics = [];

  for (const id of stepIds) {
    await page.locator(`[data-step-trigger="${id}"]`).click();
    await page.waitForTimeout(420);
    const m = await page.evaluate(() => {
      const card = document.getElementById('onboard-card');
      const copy = card?.querySelector('.onboard-copy');
      const stepper = document.querySelector('.onboard-stepper');
      const cr = card?.getBoundingClientRect();
      const sr = stepper?.getBoundingClientRect();
      return {
        cardWidth: cr ? Math.round(cr.width * 10) / 10 : 0,
        cardHeight: cr ? Math.round(cr.height * 10) / 10 : 0,
        stepperLeft: sr ? Math.round(sr.left * 10) / 10 : 0,
        stepperWidth: sr ? Math.round(sr.width * 10) / 10 : 0,
        copyOverflowPx: copy ? Math.max(0, Math.round(copy.scrollHeight - copy.clientHeight)) : 0,
      };
    });
    metrics.push({ id, ...m });
    if (captureTabs && (id === 'overview' || id === 'eink' || id === 'recordings')) {
      await page.screenshot({ path: path.join(outDir, `v3-desktop-hero-${id}.png`) });
    }
  }

  // Return to overview
  await page.locator('[data-step-trigger="overview"]').click();
  await page.waitForTimeout(300);

  const heights = metrics.map((m) => m.cardHeight);
  const widths = metrics.map((m) => m.cardWidth);
  const stepperLefts = metrics.map((m) => m.stepperLeft);
  return {
    metrics,
    maxHeightDelta: Math.round((Math.max(...heights) - Math.min(...heights)) * 10) / 10,
    maxWidthDelta: Math.round((Math.max(...widths) - Math.min(...widths)) * 10) / 10,
    maxStepperLeftDelta: Math.round((Math.max(...stepperLefts) - Math.min(...stepperLefts)) * 10) / 10,
    maxCopyOverflowPx: Math.max(...metrics.map((m) => m.copyOverflowPx)),
  };
}

async function main() {
  await fs.mkdir(outDir, { recursive: true });
  const { server, port } = await startStaticServer(distDir);
  const url = `http://127.0.0.1:${port}/`;

  const browser = await chromium.launch({
    executablePath: chromePath,
    headless: true,
    args: [
      '--use-gl=angle',
      '--use-angle=metal',
      '--enable-webgl',
      '--ignore-gpu-blocklist',
      '--no-sandbox',
    ],
  });

  const errors = [];

  try {
    // 1. Desktop 1440x900
    const context = await browser.newContext({
      viewport: { width: 1440, height: 900 },
      deviceScaleFactor: 2,
    });
    const page = await context.newPage();
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(`console.error: ${msg.text()}`);
    });
    page.on('pageerror', (err) => errors.push(`pageerror: ${err.message}`));

    await page.goto(url, { waitUntil: 'networkidle' });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(900);

    const overflowDesktop = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );

    const heroStability1440 = await measureHeroTabs(page, true);

    // Check rendered copy for banned technical/AI jargon
    const jargonLeaks = await page.evaluate((banned) => {
      const text = (document.body.innerText || '').toLowerCase();
      return banned.filter((word) => text.includes(word));
    }, BANNED_JARGON);

    // Scroll through every section and capture screenshots
    await scrollAndSnap(page, '#how', 'v3-desktop-how.png', 700);
    await scrollAndSnap(page, '#features', 'v3-desktop-features.png', 700);
    await scrollAndSnap(page, '#anatomy', 'v3-desktop-anatomy.png', 850);
    await scrollAndSnap(page, '#protocol', 'v3-desktop-protocol.png', 700);
    await scrollAndSnap(page, '#ecosystem', 'v3-desktop-ecosystem.png', 650);
    await scrollAndSnap(page, '#compare', 'v3-desktop-compare.png', 600);
    await scrollAndSnap(page, '#app-showcase', 'v3-desktop-app.png', 600);
    await scrollAndSnap(page, '#fasttalk', 'v3-desktop-fasttalk.png', 900);
    await scrollAndSnap(page, '#privacy', 'v3-desktop-privacy.png', 900);
    await scrollAndSnap(page, '#faq', 'v3-desktop-faq.png', 500);
    await scrollAndSnap(page, '.closing-band', 'v3-desktop-closing.png', 600);
    await scrollAndSnap(page, '.site-footer', 'v3-desktop-footer.png', 700);

    // Verify all images loaded cleanly after full page scroll
    const imageStats = await page.evaluate(() => {
      const imgs = Array.from(document.querySelectorAll('img'));
      const broken = imgs
        .filter((img) => !img.complete || img.naturalWidth === 0)
        .map((img) => img.getAttribute('src'));
      const logosLoaded = imgs.filter(
        (img) => (img.getAttribute('src') || '').includes('/media/logos/') && img.naturalWidth > 0,
      ).length;
      return { total: imgs.length, broken, logosLoaded };
    });

    await context.close();

    // 2. Narrow Desktop 1100x800 (Hero container stability & zero clipping check)
    const narrowCtx = await browser.newContext({
      viewport: { width: 1100, height: 800 },
      deviceScaleFactor: 2,
    });
    const nPage = await narrowCtx.newPage();
    await nPage.goto(url, { waitUntil: 'networkidle' });
    await nPage.evaluate(() => document.fonts.ready);
    await nPage.waitForTimeout(700);
    const heroStability1100 = await measureHeroTabs(nPage, false);
    await narrowCtx.close();

    // 3. Mobile 390x844
    const mobileCtx = await browser.newContext({
      viewport: { width: 390, height: 844 },
      deviceScaleFactor: 2,
    });
    const mPage = await mobileCtx.newPage();
    mPage.on('pageerror', (err) => errors.push(`mobile pageerror: ${err.message}`));
    await mPage.goto(url, { waitUntil: 'networkidle' });
    await mPage.evaluate(() => document.fonts.ready);
    await mPage.waitForTimeout(900);
    const overflowMobile = await mPage.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );
    await mPage.screenshot({ path: path.join(outDir, 'v3-mobile-hero.png') });
    await scrollAndSnap(mPage, '#ecosystem', 'v3-mobile-ecosystem.png', 650);
    await scrollAndSnap(mPage, '#fasttalk', 'v3-mobile-fasttalk.png', 800);
    await mobileCtx.close();

    const ok =
      errors.length === 0 &&
      overflowDesktop <= 0 &&
      overflowMobile <= 0 &&
      imageStats.broken.length === 0 &&
      imageStats.logosLoaded >= 16 &&
      jargonLeaks.length === 0 &&
      heroStability1440.maxHeightDelta === 0 &&
      heroStability1440.maxWidthDelta === 0 &&
      heroStability1440.maxStepperLeftDelta <= 1 &&
      heroStability1440.maxCopyOverflowPx === 0 &&
      heroStability1100.maxHeightDelta === 0 &&
      heroStability1100.maxStepperLeftDelta <= 1 &&
      heroStability1100.maxCopyOverflowPx === 0;

    console.log(
      JSON.stringify(
        {
          ok,
          overflowDesktop,
          overflowMobile,
          imageStats,
          jargonLeaks,
          heroStability1440,
          heroStability1100,
          errors,
          outDir,
        },
        null,
        2,
      ),
    );
    if (!ok) {
      process.exitCode = 1;
    }
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
