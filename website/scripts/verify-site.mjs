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

    // Hero
    await page.screenshot({ path: path.join(outDir, 'v2-desktop-hero.png') });

    // All sections in order
    await scrollAndSnap(page, '#how', 'v2-desktop-how.png', 700);
    await scrollAndSnap(page, '#features', 'v2-desktop-features.png', 700);
    await scrollAndSnap(page, '#anatomy', 'v2-desktop-anatomy.png', 850);
    await scrollAndSnap(page, '#protocol', 'v2-desktop-protocol.png', 700);
    await scrollAndSnap(page, '#ecosystem', 'v2-desktop-ecosystem.png', 600);
    await scrollAndSnap(page, '#compare', 'v2-desktop-compare.png', 600);
    await scrollAndSnap(page, '#app-showcase', 'v2-desktop-app.png', 600);
    await scrollAndSnap(page, '#fasttalk', 'v2-desktop-fasttalk.png', 900);
    await scrollAndSnap(page, '#privacy', 'v2-desktop-privacy.png', 900);
    await scrollAndSnap(page, '#cli', 'v2-desktop-cli.png', 600);
    await scrollAndSnap(page, '#faq', 'v2-desktop-faq.png', 500);
    await scrollAndSnap(page, '.closing-band', 'v2-desktop-closing.png', 600);
    await scrollAndSnap(page, '.site-footer', 'v2-desktop-footer.png', 700);

    // Check every image loaded cleanly after scrolling entire page
    const brokenImages = await page.evaluate(() => {
      return Array.from(document.querySelectorAll('img'))
        .filter((img) => !img.complete || img.naturalWidth === 0)
        .map((img) => img.getAttribute('src'));
    });

    await context.close();

    // 2. Mobile 390x844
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
    await mPage.screenshot({ path: path.join(outDir, 'v2-mobile-hero.png') });
    await scrollAndSnap(mPage, '#how', 'v2-mobile-how.png', 600);
    await scrollAndSnap(mPage, '#fasttalk', 'v2-mobile-fasttalk.png', 800);
    await scrollAndSnap(mPage, '#privacy', 'v2-mobile-privacy.png', 800);
    await mobileCtx.close();

    console.log(
      JSON.stringify(
        {
          ok: errors.length === 0 && overflowDesktop <= 0 && overflowMobile <= 0 && brokenImages.length === 0,
          overflowDesktop,
          overflowMobile,
          brokenImages,
          errors,
          outDir,
        },
        null,
        2,
      ),
    );
    if (errors.length > 0 || brokenImages.length > 0 || overflowDesktop > 0 || overflowMobile > 0) {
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
