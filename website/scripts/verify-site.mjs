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

    // Check horizontal overflow
    const overflowDesktop = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );

    // Step 1: Overview
    await page.screenshot({ path: path.join(outDir, 'desktop-hero-overview.png') });

    // Step 2: 48 kHz HD
    await page.click('[data-step-trigger="audio"]');
    await page.waitForTimeout(700);
    await page.screenshot({ path: path.join(outDir, 'desktop-hero-audio.png') });

    // Step 3: 18 Controls (Podcast preset + brushed dock)
    await page.click('[data-step-trigger="controls"]');
    await page.waitForTimeout(550);
    await page.click('[data-dsp-preset="podcast"]');
    await page.waitForTimeout(550);
    await page.screenshot({ path: path.join(outDir, 'desktop-hero-controls.png') });

    // Step 4: E-Ink Studio live painter
    await page.click('[data-step-trigger="eink"]');
    await page.waitForTimeout(600);
    await page.click('[data-eink-preset="retro-mic"]');
    await page.waitForTimeout(700);
    await page.screenshot({ path: path.join(outDir, 'desktop-hero-eink.png') });

    // Step 6: Ready crystal sphere
    await page.click('[data-step-trigger="ready"]');
    await page.waitForTimeout(700);
    await page.screenshot({ path: path.join(outDir, 'desktop-hero-ready.png') });

    // Scroll sections
    await page.locator('#anatomy').scrollIntoViewIfNeeded();
    await page.waitForTimeout(800);
    await page.screenshot({ path: path.join(outDir, 'desktop-anatomy.png') });

    await page.locator('#compare').scrollIntoViewIfNeeded();
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(outDir, 'desktop-compare.png') });

    await page.locator('#fasttalk').scrollIntoViewIfNeeded();
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(outDir, 'desktop-fasttalk.png') });

    await page.locator('#faq').scrollIntoViewIfNeeded();
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(outDir, 'desktop-faq.png') });

    await page.locator('.site-footer').scrollIntoViewIfNeeded();
    await page.waitForTimeout(400);
    await page.screenshot({ path: path.join(outDir, 'desktop-footer.png') });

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
    await mPage.screenshot({ path: path.join(outDir, 'mobile-hero.png') });
    await mPage.locator('#fasttalk').scrollIntoViewIfNeeded();
    await mPage.waitForTimeout(500);
    await mPage.screenshot({ path: path.join(outDir, 'mobile-fasttalk.png') });
    await mobileCtx.close();

    console.log(
      JSON.stringify(
        {
          ok: errors.length === 0 && overflowDesktop <= 0 && overflowMobile <= 0,
          overflowDesktop,
          overflowMobile,
          errors,
          outDir,
        },
        null,
        2,
      ),
    );
    if (errors.length > 0) process.exitCode = 1;
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
