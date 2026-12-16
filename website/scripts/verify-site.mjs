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
        if (urlPath === '/api/latest-release') {
          res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
          res.end(
            JSON.stringify({
              version: '1.2.0',
              tag: 'v1.2.0',
              dmgUrl:
                'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/download/v1.2.0/Mic-Pro-Powerpack-v1.2.0.dmg',
              dmgFilename: 'Mic-Pro-Powerpack-v1.2.0.dmg',
              dmgSizeBytes: 5000000,
              dmgSizeLabel: '5.0 MB',
              releaseNotesUrl:
                'https://github.com/yigitkonur/insta360-mic-pro-mac/releases/tag/v1.2.0',
              appcastUrl: 'https://insta360micpro.com/appcast.xml',
              publishedAt: '2026-12-17T00:00:00Z',
              source: 'mock-local',
            }),
          );
          return;
        }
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
  const stepIds = ['overview', 'audio', 'controls', 'eink', 'recordings'];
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
    if (captureTabs && (id === 'overview' || id === 'audio' || id === 'controls' || id === 'eink' || id === 'recordings')) {
      await page.screenshot({ path: path.join(outDir, `v4-desktop-hero-${id}.png`) });
    }
  }

  // Ensure zero 2-choice binary .seg-group toggles exist anywhere on the site
  const binaryTogglesCount = await page.evaluate(() => {
    return Array.from(document.querySelectorAll('.seg-group')).filter(
      (g) => g.querySelectorAll('button').length === 2,
    ).length;
  });

  await page.locator('[data-step-trigger="controls"]').click();
  await page.locator('[data-dsp-preset="podcast"]').click();
  await page.locator('[data-step-trigger="overview"]').click();
  await page.locator('[data-step-trigger="controls"]').click();
  const preservedDsp = await page.locator('#dsp-feedback-badge').textContent();

  // Test E-Ink cycling through 3 presets via single button (zero binary toggle)
  await page.locator('[data-step-trigger="eink"]').click();
  await page.locator('#eink-cycle-btn').click();
  const retroActive = (await page.locator('#eink-active-label').textContent())?.trim() === 'Retro Mic';

  // Test B13: Probe 3D bar clickability in Controls
  await page.locator('[data-step-trigger="controls"]').click();
  await page.locator('[data-dsp-preset="studio"]').click();
  await page.waitForTimeout(350);
  const canvasBox = await page.locator('#onboarding-3d-canvas').boundingBox();
  let clicked3DBarPreset = null;
  if (canvasBox) {
    // Scan horizontal strip along lower-right where the 3D dock sits
    for (const fx of [0.58, 0.65, 0.72, 0.52]) {
      for (const fy of [0.76, 0.80, 0.72]) {
        await page.mouse.click(canvasBox.x + canvasBox.width * fx, canvasBox.y + canvasBox.height * fy);
        await page.waitForTimeout(120);
        const cur = await page.evaluate(() => {
          const active = document.querySelector('[data-dsp-preset].is-active');
          return active?.getAttribute('data-dsp-preset') || null;
        });
        if (cur && cur !== 'studio') {
          clicked3DBarPreset = cur;
          break;
        }
      }
      if (clicked3DBarPreset) break;
    }
  }

  // Return cleanly to overview
  await page.locator('[data-dsp-preset="studio"]').click({ force: true }).catch(() => {});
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
    binaryTogglesCount,
    preservedDsp,
    retroActive,
    clicked3DBarPreset,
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

    // B03 check: Topbar CTA hidden when Hero CTA is visible at scrollY=0
    const topbarCtaAtHero = await page.evaluate(() => {
      const btn = document.getElementById('topbar-cta');
      return btn ? getComputedStyle(btn).opacity : null;
    });

    const navArchitecture = await page.evaluate(() => {
      const rulerTicks = document.querySelectorAll('.ruler-ticks i').length;
      const rulerMajors = document.querySelectorAll('.ruler-ticks i.is-major').length;
      const storyScrubbers = document.querySelectorAll('.story-scrubber').length;
      const legacyAnatomyPills = document.querySelectorAll('.anatomy-view-pills').length;
      const downloadLinks = Array.from(document.querySelectorAll('[data-release-dmg-link]')).map((a) =>
        a.getAttribute('href'),
      );
      const staleVersionLinks = Array.from(document.querySelectorAll('a[href]'))
        .map((a) => a.getAttribute('href') || '')
        .filter((href) => /v1\.0\.[01]/.test(href));
      const stepper = document.querySelector('.onboard-stepper.is-ruler-stops');
      const stepperClipDesktop = stepper ? Math.max(0, Math.round(stepper.scrollWidth - stepper.clientWidth)) : 999;
      return {
        rulerTicks,
        rulerMajors,
        storyScrubbers,
        legacyAnatomyPills,
        downloadLinksCount: downloadLinks.length,
        allDownloadDynamic: downloadLinks.length >= 4 && downloadLinks.every((h) => h === '/download'),
        staleVersionLinks,
        stepperClipDesktop,
      };
    });

    const heroStability1440 = await measureHeroTabs(page, true);

    const jargonLeaks = await page.evaluate((banned) => {
      const text = (document.body.innerText || '').toLowerCase();
      return banned.filter((word) => text.includes(word));
    }, BANNED_JARGON);

    // Scroll sections
    await scrollAndSnap(page, '#how', 'v4-desktop-how.png', 700);

    // After scrolling to #how, Topbar CTA should be visible & opacity=1
    const topbarCtaAfterScroll = await page.evaluate(() => {
      const btn = document.getElementById('topbar-cta');
      return btn ? getComputedStyle(btn).opacity : null;
    });

    await scrollAndSnap(page, '#features', 'v4-desktop-features.png', 700);

    // Scroll-driven Exploded Anatomy check (B28)
    const anatomyTop = await page.evaluate(() => {
      const el = document.getElementById('anatomy');
      return el ? el.getBoundingClientRect().top + window.scrollY : 0;
    });
    await page.evaluate((y) => window.scrollTo({ top: y - 500, behavior: 'instant' }), anatomyTop);
    await page.waitForTimeout(250);
    const anatomyValStart = await page.locator('#anatomy-explode-val').textContent();
    await page.evaluate((y) => window.scrollTo({ top: y + 180, behavior: 'instant' }), anatomyTop);
    await page.waitForTimeout(350);
    const anatomyValEnd = await page.locator('#anatomy-explode-val').textContent();
    await scrollAndSnap(page, '#anatomy', 'v4-desktop-anatomy.png', 700);

    await scrollAndSnap(page, '#protocol', 'v4-desktop-protocol.png', 700);
    await scrollAndSnap(page, '#ecosystem', 'v4-desktop-ecosystem.png', 650);
    await scrollAndSnap(page, '#app-showcase', 'v4-desktop-app.png', 650);

    // Check Retina pixel ratio on App Showcase image (physical naturalWidth / rendered CSS width >= 1.9)
    const appRetinaRatio = await page.evaluate(() => {
      const el = document.getElementById('showcase-img');
      if (!el || !(el instanceof HTMLImageElement)) return 0;
      const w = el.getBoundingClientRect().width;
      return w > 0 ? Math.round((el.naturalWidth / w) * 100) / 100 : 0;
    });

    // Switch App Showcase to Menu Bar (popover) to verify crisp 2x scaling on tall card
    const popoverTab = page.locator('#screen-tab-popover');
    if (await popoverTab.count()) {
      await popoverTab.click();
      await page.waitForTimeout(450);
      await page.screenshot({ path: path.join(outDir, 'v4-desktop-app-popover.png') });
    }

    await scrollAndSnap(page, '#fasttalk', 'v4-desktop-fasttalk.png', 850);
    await scrollAndSnap(page, '#privacy', 'v4-desktop-privacy.png', 850);
    await scrollAndSnap(page, '#faq', 'v4-desktop-faq.png', 500);
    await scrollAndSnap(page, '.closing-band', 'v4-desktop-closing.png', 600);
    await scrollAndSnap(page, '.site-footer', 'v4-desktop-footer.png', 700);

    // G3 check: scroll all the way back to top and ensure no topbar nav link remains stuck .is-active
    await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
    await page.waitForTimeout(400);
    const stuckNavCount = await page.evaluate(
      () => document.querySelectorAll('.topbar-nav a.is-active').length,
    );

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

    // Mobile 390x844
    const mobileCtx = await browser.newContext({
      viewport: { width: 390, height: 844 },
      deviceScaleFactor: 2,
    });
    const mPage = await mobileCtx.newPage();
    mPage.on('pageerror', (err) => errors.push(`mobile pageerror: ${err.message}`));
    await mPage.goto(url, { waitUntil: 'networkidle' });
    await mPage.evaluate(() => document.fonts.ready);
    await mPage.waitForTimeout(800);
    const overflowMobile = await mPage.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );
    const stepperClipMobile = await mPage.evaluate(() => {
      const stepper = document.querySelector('.onboard-stepper.is-ruler-stops');
      return stepper ? Math.max(0, Math.round(stepper.scrollWidth - stepper.clientWidth)) : 999;
    });
    await mPage.screenshot({ path: path.join(outDir, 'v4-mobile-hero.png') });
    await scrollAndSnap(mPage, '#how', 'v4-mobile-how.png', 650);
    await scrollAndSnap(mPage, '#anatomy', 'v4-mobile-anatomy.png', 650);
    await scrollAndSnap(mPage, '#app-showcase', 'v4-mobile-app.png', 650);
    await mobileCtx.close();

    const ok =
      errors.length === 0 &&
      overflowDesktop <= 0 &&
      overflowMobile <= 0 &&
      navArchitecture.rulerTicks === 25 &&
      navArchitecture.rulerMajors === 5 &&
      navArchitecture.storyScrubbers === 4 &&
      navArchitecture.legacyAnatomyPills === 0 &&
      navArchitecture.allDownloadDynamic === true &&
      navArchitecture.staleVersionLinks.length === 0 &&
      navArchitecture.stepperClipDesktop === 0 &&
      stepperClipMobile === 0 &&
      imageStats.broken.length === 0 &&
      imageStats.logosLoaded >= 16 &&
      jargonLeaks.length === 0 &&
      heroStability1440.maxHeightDelta === 0 &&
      heroStability1440.maxWidthDelta === 0 &&
      heroStability1440.maxStepperLeftDelta <= 1 &&
      heroStability1440.maxCopyOverflowPx === 0 &&
      heroStability1440.binaryTogglesCount === 0 &&
      heroStability1440.preservedDsp === 'Podcast preset' &&
      heroStability1440.retroActive === true &&
      topbarCtaAtHero === '0' &&
      topbarCtaAfterScroll === '1' &&
      anatomyValStart !== anatomyValEnd &&
      appRetinaRatio >= 1.9 &&
      stuckNavCount === 0;

    console.log(
      JSON.stringify(
        {
          ok,
          overflowDesktop,
          overflowMobile,
          stepperClipMobile,
          navArchitecture,
          topbarCtaAtHero,
          topbarCtaAfterScroll,
          anatomyValStart,
          anatomyValEnd,
          appRetinaRatio,
          stuckNavCount,
          imageStats,
          jargonLeaks,
          heroStability1440,
          errors,
          outDir,
        },
        null,
        2,
      ),
    );
    if (!ok) process.exitCode = 1;
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
