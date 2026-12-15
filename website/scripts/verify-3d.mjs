// Run from anywhere: node scripts/verify-3d.mjs
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { chromium } from 'playwright-core';

const root = fileURLToPath(new URL('../', import.meta.url));
const output = join(root, '.verify-3d');
const size = { width: 1200, height: 800 };
const shots = [
  ['backdrop-with-step-overview', 'overview'],
  ['step-audio-48k', 'audio'],
  ['step-controls-dock', 'controls'],
  ['step-eink-retro', 'eink'],
  ['step-recordings-ble', 'recordings'],
  ['step-ready-crystal', 'ready'],
  ['mic-back-view', 'back'],
  ['anatomy-exploded', 'anatomy'],
];

const entry = `
import { mountLiquidGlassBackdrop } from './src/three/LiquidGlassBackdrop';
import { mountOnboardingStage } from './src/three/OnboardingStageController';
import { mountExplodedAnatomy } from './src/three/ExplodedAnatomyController';
const bg = document.querySelector('#bg'), tx = document.querySelector('#tx'), detail = document.querySelector('#detail');
const backdrop = mountLiquidGlassBackdrop(bg), stage = mountOnboardingStage(tx, {onUserOrbit(){document.body.dataset.orbited='yes'}});
const anatomy = mountExplodedAnatomy(detail);
const canvases = [bg, tx, detail];
function visible(isDetail) {
  for (const c of canvases) c.style.visibility = (c === detail) === isDetail ? 'visible' : 'hidden';
}
function pose(id,t=id==='recordings' ? .11 : .32) {
  visible(id==='anatomy');
  if (id==='anatomy') {anatomy.seekPose(.85);return}
  const step=id==='back' ? 'overview' : id;
  backdrop.seekPose(step,t);
  stage.seekPose(step,t,id==='back' ? Math.PI*165/180+.52 : 0,id==='back' ? .36 : 0);
}
function pixels(canvas) {
  const gl=canvas.getContext('webgl2');
  const buffer=new Uint8Array(gl.drawingBufferWidth*gl.drawingBufferHeight*4);
  gl.readPixels(0,0,gl.drawingBufferWidth,gl.drawingBufferHeight,gl.RGBA,gl.UNSIGNED_BYTE,buffer);
  return buffer;
}
function check() {
  pose('eink',.73); const first=pixels(tx);
  pose('eink',.94);pose('ready',.23);const other=pixels(tx);
  pose('eink',.73);const last=pixels(tx);
  if(!first.every((v,i)=>v===last[i])) throw Error('E-Ink pixels changed after reverse seek');
  if(first.every((v,i)=>v===other[i])) throw Error('Ready and E-Ink produced the same pixels');
  const coverage=first.reduce((n,v,i)=>n+Number(i%4===3 && v>127),0)/(first.length/4);
  if(coverage<.12 || coverage>.80) throw Error('Unexpected device coverage '+coverage);
  const same=(a,b)=>a.every((v,i)=>v===b[i]);
  function variant(id,change,canvas=tx) {
    pose(id); const a=pixels(canvas);change();pose(id);
    if (same(a,pixels(canvas))) throw Error(id+' input produced no pixel change');
  }
  variant('audio',()=>stage.setAudioMode('hfp-16k'));stage.setAudioMode('lc3-48k');
  variant('controls',()=>stage.setDspPreset('noisy'));stage.setDspPreset('studio');
  variant('eink',()=>stage.setEInkPreset('on-air','RADIO'));
  variant('eink',()=>stage.setEInkPreset('on-air','LIVE'));
  variant('eink',()=>stage.setEInkPreset('fasttalk'));
  variant('eink',()=>stage.setEInkPreset('zeo-shield'));
  stage.setEInkPreset('retro-mic');
  variant('anatomy',()=>anatomy.setHighlightLayer('radio-core'),detail);
  anatomy.setHighlightLayer('all'); pose('anatomy');const opened=pixels(detail);
  anatomy.seekPose(0);if(same(opened,pixels(detail))) throw Error('Explode control did not move assemblies');
  anatomy.seekPose(.85);if(!same(opened,pixels(detail)))throw Error('Anatomy seek was history-dependent');
  pose('overview');const initialBg=pixels(bg);
  let dark=0;
  for(let i=0;i<initialBg.length;i+=4) if(Math.max(initialBg[i],initialBg[i+1],initialBg[i+2])<64)dark++;
  if(dark*4/initialBg.length>.012)throw Error('Backdrop contains black or underexposed glass');
  pose('ready',.6);if(same(initialBg,pixels(bg)))throw Error('Backdrop did not change');
  pose('overview');if(!same(initialBg,pixels(bg))) throw Error('Backdrop seek was history-dependent');
  return Math.round(100*coverage);
}
window.studio={pose,check,stage,dispose(){stage.dispose();backdrop.dispose();anatomy.dispose()}};
`;

async function launch() {
  const executablePath =
    process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  const errors = [];
  for (const backend of ['metal', 'swiftshader']) {
    let browser;
    try {
      browser = await chromium.launch({
        executablePath,
        headless: true,
        timeout: 12_000,
        args: ['--enable-webgl', '--use-gl=angle', '--use-angle=' + backend],
      });
      const page = await browser.newPage({ viewport: size, deviceScaleFactor: 1, reducedMotion: 'reduce' });
      const supported = await page.evaluate(() =>
        Boolean(document.createElement('canvas').getContext('webgl2')),
      );
      if (!supported) throw Error('WebGL2 context unavailable');
      console.log('WebGL2 via ANGLE ' + backend);
      return { browser, page };
    } catch (e) {
      errors.push(backend + ' — ' + e.message.split('\n')[0]);
      await browser?.close();
    }
  }
  throw Error('Could not launch local Chromium. ' + errors.join('\n'));
}

const temp = await mkdtemp(join(tmpdir(), 'mic-pro-verify-'));
let browser, server;
try {
  await mkdir(output, { recursive: true });
  const bundle = await build({
    stdin: { contents: entry, resolveDir: root },
    bundle: true,
    write: false,
    format: 'iife',
  });
  const html = join(temp, 'stage.html');
  await writeFile(
    html,
    `<!doctype html><meta charset="utf-8"><style>
    *{box-sizing:border-box}html,body{margin:0;width:100%;height:100%;overflow:hidden}
    body{background:radial-gradient(ellipse at 43% 30%,#fff 0%,#f2f4f9 56%,#e1e6f0 100%)}
    canvas{position:absolute;inset:0;width:100%;height:100%;display:block}
    #detail{visibility:hidden}
    </style><canvas id="bg"></canvas><canvas id="tx"></canvas><canvas id="detail"></canvas>
    <script>${bundle.outputFiles[0].text.replaceAll('</script', '<\\/script')}</script>`,
  );
  const files = new Map([
    ['/', ['text/html', await readFile(html)]],
    [
      '/media/eink-zeo-hardware.png',
      ['image/png', await readFile(join(root, 'public/media/eink-zeo-hardware.png'))],
    ],
  ]);
  server = createServer((req, res) => {
    const file = files.get(req.url);
    if (!file) {
      res.writeHead(404).end();
      return;
    }
    res.writeHead(200, { 'content-type': file[0] });
    res.end(file[1]);
  });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const session = await launch();
  browser = session.browser;
  const { page } = session;
  const errors = [];
  page.on('pageerror', (error) => errors.push(error.message));
  page.on('console', (msg) => {
    if (/THREE.WebGLProgram|GL_INVALID|Context Lost/i.test(msg.text())) errors.push(msg.text());
  });
  await page.goto('http://127.0.0.1:' + server.address().port, { waitUntil: 'load' });
  assert.deepEqual(errors, []);
  const coverage = await page.evaluate(() => window.studio.check());
  console.log('Exact reverse-seek pixels match on all 3 canvases. E-Ink device coverage ' + coverage + '%.');
  console.log(
    'Audio, DSP, artwork, custom text, assembly highlight and explosion change the rendered pixels.',
  );
  await page.evaluate(() => window.studio.pose('overview'));
  await page.mouse.move(610, 405);
  await page.mouse.down();
  await page.mouse.move(730, 435, { steps: 6 });
  await page.mouse.up();
  assert.equal(
    await page.locator('body').getAttribute('data-orbited'),
    'yes',
    'Drag did not reach the orbit handler',
  );
  await page.evaluate(() => window.studio.stage.setEInkPreset('cyberpunk-cat'));
  for (const [name, step] of shots) {
    if (step === 'eink') await page.evaluate(() => window.studio.stage.setEInkPreset('retro-mic'));
    await page.evaluate((id) => window.studio.pose(id), step);
    await page.screenshot({ path: join(output, name + '.png'), animations: 'disabled' });
    console.log(name + '.png');
  }
  assert.deepEqual(errors, []);
  await page.evaluate(() => window.studio.dispose());
} finally {
  await browser?.close();
  if (server?.listening) await new Promise((resolve) => server.close(resolve));
  await rm(temp, { recursive: true, force: true });
}
