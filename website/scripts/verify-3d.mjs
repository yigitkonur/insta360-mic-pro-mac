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
  ['anatomy-rear', 'anatomy-rear'],
  ['fasttalk-stage', 'fasttalk'],
  ['security-cubes', 'security'],
];

const entry = `
import { BoxGeometry, Mesh, MeshBasicMaterial } from 'three';
import { mountLiquidGlassBackdrop } from './src/three/LiquidGlassBackdrop';
import { mountOnboardingStage } from './src/three/OnboardingStageController';
import { mountExplodedAnatomy } from './src/three/ExplodedAnatomyController';
import { mountFastTalkStage } from './src/three/FastTalk3DController';
import { mountSecurityCubes } from './src/three/SecurityCubesController';
import { StageSurface } from './src/three/StageSurface';

Object.defineProperty(document, 'hidden', { value: true, configurable: true });
const bg = document.querySelector('#bg'), tx = document.querySelector('#tx'), detail = document.querySelector('#detail');
const fasttalk = document.querySelector('#fasttalk'), security = document.querySelector('#security');
const firstFrames = {};
function mount(name, canvas, create) {
  const handle = create(canvas);
  firstFrames[name] = coverage(pixels(canvas));
  if (firstFrames[name] < .01) throw Error(name + ' was blank immediately after mounting in a hidden document');
  return handle;
}
const backdrop = mount('Backdrop', bg, mountLiquidGlassBackdrop);
const stage = mount('Onboarding', tx, (canvas) => mountOnboardingStage(canvas, {
  onUserOrbit() { document.body.dataset.orbited = 'yes'; },
}));
const anatomy = mount('Anatomy', detail, mountExplodedAnatomy);
const fastTalkStage = mount('Fast Talk', fasttalk, mountFastTalkStage);
const cubes = mount('Security', security, mountSecurityCubes);
const canvases = [bg, tx, detail, fasttalk, security];
function show(id, ...visible) {
  document.body.dataset.scene = id;
  for (const canvas of canvases) canvas.style.visibility = visible.includes(canvas) ? 'visible' : 'hidden';
}
function pose(id, t = id === 'recordings' ? .11 : .32) {
  if (id === 'fasttalk') {
    show(id, fasttalk);
    fastTalkStage.seekPose('messages', .28);
    return;
  }
  if (id === 'security') {
    show(id, security);
    cubes.seekPose(0, .39);
    return;
  }
  if (id === 'anatomy' || id === 'anatomy-rear') {
    show(id, detail);
    anatomy.seekPose(id === 'anatomy' ? .85 : 0);
    if (id === 'anatomy-rear') anatomy.setViewAngle(Math.PI, .12);
    return;
  }
  show(id, bg, tx);
  const step=id==='back' ? 'overview' : id;
  backdrop.seekPose(step,t);
  stage.seekPose(step,t,id==='back' ? Math.PI*165/180+.52 : 0,id==='back' ? .36 : 0);
}
function pixels(canvas) {
  const gl=canvas.getContext('webgl2');
  if (gl.drawingBufferWidth !== canvas.clientWidth || gl.drawingBufferHeight !== canvas.clientHeight) {
    throw Error(canvas.id + ' WebGL drawing buffer did not match the canvas size');
  }
  const buffer=new Uint8Array(gl.drawingBufferWidth*gl.drawingBufferHeight*4);
  gl.readPixels(0,0,gl.drawingBufferWidth,gl.drawingBufferHeight,gl.RGBA,gl.UNSIGNED_BYTE,buffer);
  return buffer;
}
function coverage(buffer) {
  let opaque = 0;
  for (let i = 3; i < buffer.length; i += 4) {
    if (buffer[i] > 127) opaque++;
  }
  return opaque * 4 / buffer.length;
}
function same(a, b) {
  return a.length === b.length && a.every((v, i) => v === b[i]);
}
function pixelDifference(before, after) {
  let different = 0;
  for (let i = 0; i < before.length; i += 4) {
    if (Math.abs(before[i] - after[i]) > 3 || Math.abs(before[i + 1] - after[i + 1]) > 3 ||
        Math.abs(before[i + 2] - after[i + 2]) > 3 || Math.abs(before[i + 3] - after[i + 3]) > 3) different++;
  }
  return different * 4 / before.length;
}
function changed(before, after, name) {
  const fraction = pixelDifference(before, after);
  if (fraction < .001) throw Error(name + ' affected only ' + (fraction * 100).toFixed(3) + '% of pixels');
  return fraction;
}
function liveChange(canvas, name, update) {
  const before = pixels(canvas);
  update();
  const after = pixels(canvas);
  if (coverage(after) < .01) throw Error(name + ' cleared the canvas');
  return changed(before, after, name);
}
function checkHiddenSetters() {
  pose('overview', 0);
  liveChange(bg, 'Hidden backdrop step', () => backdrop.setStep('ready'));
  liveChange(tx, 'Hidden onboarding step', () => stage.setStep('audio'));
  liveChange(tx, 'Hidden audio mode', () => stage.setAudioMode('hfp-16k'));
  stage.setAudioMode('lc3-48k');
  stage.setStep('controls');
  liveChange(tx, 'Hidden DSP preset', () => stage.setDspPreset('noisy'));
  stage.setDspPreset('studio');
  stage.setEInkPreset('cyberpunk-cat');
  stage.setStep('eink');
  liveChange(tx, 'Hidden E-Ink preset', () => stage.setEInkPreset('retro-mic'));
  stage.setEInkPreset('cyberpunk-cat');
  anatomy.seekPose(0);
  liveChange(detail, 'Hidden anatomy progress', () => anatomy.setProgress(.85));
  liveChange(detail, 'Hidden anatomy layer highlight', () => anatomy.setHighlightLayer('radio-core'));
  anatomy.setHighlightLayer('all');
  anatomy.seekPose(0);
  const front = pixels(detail);
  liveChange(detail, 'Hidden anatomy rear angle', () => anatomy.setViewAngle(Math.PI, .12));
  const rear = pixels(detail);
  liveChange(detail, 'Hidden anatomy pitch', () => anatomy.setViewAngle(Math.PI, -.35));
  anatomy.setViewAngle(Math.PI, .12);
  if (!same(rear, pixels(detail))) throw Error('Returning to the same anatomy angle changed the pixels');
  anatomy.seekPose(0);
  if (!same(front, pixels(detail))) throw Error('Anatomy seek did not reset the rear angle');
}
function checkSculpture(canvas, controller, states, setState, name) {
  const time = .43;
  const frames = states.map((state) => {
    controller.seekPose(state, time);
    const rgba = pixels(canvas);
    if (coverage(rgba) < .01) throw Error(name + ' state ' + state + ' was blank');
    return rgba;
  });
  for (let i = 0; i < states.length; i++) {
    for (let j = 0; j < i; j++) {
      changed(frames[i], frames[j], name + ' states ' + states[i] + ' and ' + states[j]);
    }
  }
  controller.seekPose(states[0], time);
  liveChange(canvas, 'Hidden ' + name + ' state', () => setState(states[1]));
  controller.seekPose(states[0], time, .57, -.16);
  const orbited = pixels(canvas);
  changed(frames[0], orbited, name + ' orbit');
  controller.seekPose(states[0], .81, .57, -.16);
  changed(orbited, pixels(canvas), name + ' animation time');
  controller.seekPose(states.at(-1), .94, -.53, .27);
  controller.seekPose(states[0], time, .57, -.16);
  if (!same(orbited, pixels(canvas))) throw Error(name + ' pixels changed after reverse seek');
}
let resizeProbe;
function nextPaint() {
  return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
}
async function checkResize() {
  const canvas = document.querySelector('#resize');
  const mesh = new Mesh(new BoxGeometry(2, 2, 2), new MeshBasicMaterial({ color: 0xff2099 }));
  const surface = new StageSurface(canvas, true);
  surface.scene.add(mesh);
  let frames = 0;
  surface.install((dt, snap) => {
    if (dt !== 0 || !snap) throw Error('Static resize should snap the pose');
    frames++;
    return true;
  });
  resizeProbe = {
    frames: () => frames,
    surface,
    dispose() { mesh.geometry.dispose(); mesh.material.dispose(); surface.dispose(); },
  };
  if (frames !== 0) throw Error('Hidden zero-sized canvas rendered before it was expanded');
  const initial = await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      observer.disconnect();
      reject(Error('Timed out waiting for the hidden canvas resize'));
    }, 5000);
    const observer = new ResizeObserver(() => {
      if (!canvas.clientWidth) return;
      observer.disconnect();
      clearTimeout(timeout);
      try {
        const rgba = pixels(canvas);
        if (frames === 0 || coverage(rgba) < .01) throw Error('Hidden canvas stayed blank after expanding');
        resolve(frames);
      } catch (error) {
        reject(error);
      }
    });
    observer.observe(canvas);
    canvas.style.display = 'block';
  });
  await nextPaint();
  if (frames !== initial) throw Error('The continuous canvas kept drawing in a hidden tab');
}
async function checkReducedMotion() {
  const { frames, surface } = resizeProbe;
  await nextPaint();
  if (!matchMedia('(prefers-reduced-motion: reduce)').matches) throw Error('Reduced motion setup failed');
  Object.defineProperty(document, 'hidden', { value: false, configurable: true });
  try {
    const before = frames();
    surface.live();
    const still = frames();
    if (still !== before + 1 || coverage(pixels(surface.canvas)) < .01) {
      throw Error('Reduced motion live update did not draw a single still frame');
    }
    await nextPaint();
    if (frames() !== still) throw Error('Reduced motion kept drawing continuous frames');
  } finally {
    Object.defineProperty(document, 'hidden', { value: true, configurable: true });
  }
}
function withForegroundFrames(check) {
  const raf = window.requestAnimationFrame;
  const cancel = window.cancelAnimationFrame;
  const performanceNow = Object.getOwnPropertyDescriptor(performance, 'now');
  const queue = new Map();
  let time = performance.now(), nextId = 0;
  const advance = (ms) => {
    time += ms;
    const draws = [...queue.values()];
    queue.clear();
    for (const draw of draws) draw(time);
  };
  Object.defineProperty(document, 'hidden', { value: false, configurable: true });
  Object.defineProperty(performance, 'now', { value: () => time, configurable: true });
  window.requestAnimationFrame = (callback) => { queue.set(++nextId, callback); return nextId; };
  window.cancelAnimationFrame = (id) => queue.delete(id);
  try {
    check(advance);
  } finally {
    Object.defineProperty(document, 'hidden', { value: true, configurable: true });
    if (performanceNow) Object.defineProperty(performance, 'now', performanceNow);
    else delete performance.now;
    window.requestAnimationFrame = raf;
    window.cancelAnimationFrame = cancel;
  }
}
function checkForeground() {
  show('anatomy', detail);
  anatomy.seekPose(0);
  anatomy.setViewAngle(Math.PI, .12);
  const rear = pixels(detail);
  withForegroundFrames((advance) => {
    anatomy.seekPose(0);
    const front = pixels(detail);
    anatomy.setViewAngle(Math.PI, .12);
    advance(16);
    advance(50);
    const middle = pixels(detail);
    changed(front, middle, 'Foreground anatomy interpolation');
    changed(middle, rear, 'Foreground anatomy intermediate to rear');
    for (let i = 0; i < 30; i++) advance(50);
    if (pixelDifference(pixels(detail), rear) > .001) throw Error('Foreground anatomy did not reach the rear angle');
    anatomy.seekPose(0);

    show('recordings', bg, tx);
    function animateRecording(pulse) {
      stage.seekPose('recordings', .11);
      if (pulse) stage.triggerFilePulse();
      else stage.setStep('recordings');
      advance(16);
      const first = pixels(tx);
      for (let i = 0; i < 9; i++) advance(50);
      const middle = pixels(tx);
      for (let i = 0; i < 10; i++) advance(50);
      const last = pixels(tx);
      stage.seekPose('recordings', .11);
      return { first, middle, last };
    }
    const idle = animateRecording(false);
    const pulse = animateRecording(true);
    changed(idle.first, pulse.first, 'Foreground recording pulse start');
    changed(idle.middle, pulse.middle, 'Foreground recording pulse midpoint');
    if (!same(idle.last, pulse.last)) throw Error('Foreground recording pulse lasted beyond 900 ms');
  });
}
function check() {
  pose('eink',.73); const first=pixels(tx);
  pose('eink',.94);pose('ready',.23);const other=pixels(tx);
  pose('eink',.73);const last=pixels(tx);
  if(!same(first,last)) throw Error('E-Ink pixels changed after reverse seek');
  if(same(first,other)) throw Error('Ready and E-Ink produced the same pixels');
  const filled=coverage(first);
  if(filled<.12 || filled>.80) throw Error('Unexpected device coverage '+filled);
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
  checkHiddenSetters();
  checkSculpture(fasttalk, fastTalkStage, ['messages', 'mail', 'code', 'languages'],
    (mode) => fastTalkStage.setMode(mode), 'Fast Talk');
  checkSculpture(security, cubes, [0, 1, 2], (focus) => cubes.setFocus(focus), 'Security');
  return Math.round(100*filled);
}
window.studio = {
  pose, check, checkResize, checkReducedMotion, checkForeground, stage, firstFrames,
  pulse() {
    return liveChange(tx, 'Hidden recording pulse', () => stage.triggerFilePulse());
  },
  dispose() {
    stage.dispose();
    backdrop.dispose();
    anatomy.dispose();
    fastTalkStage.dispose();
    cubes.dispose();
    resizeProbe?.dispose();
  },
};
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
      const page = await browser.newPage({ viewport: size, deviceScaleFactor: 1, reducedMotion: 'no-preference' });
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
    body[data-scene="fasttalk"]{background:#141216}
    body[data-scene="security"]{background:#f1f1ef}
    canvas{position:absolute;inset:0;width:100%;height:100%;display:block}
    #detail,#fasttalk,#security{visibility:hidden}
    #resize{display:none;visibility:hidden;width:320px;height:240px}
    </style><canvas id="bg"></canvas><canvas id="tx"></canvas><canvas id="detail"></canvas>
    <canvas id="fasttalk"></canvas><canvas id="security"></canvas><canvas id="resize"></canvas>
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
  const firstFrames = await page.evaluate(() => window.studio.firstFrames);
  console.log('Synchronous hidden-tab Frame 0 opacity coverage:',
    Object.entries(firstFrames).map(([name, fraction]) => name + ' ' + (fraction * 100).toFixed(1) + '%').join(', '),
  );
  const coverage = await page.evaluate(() => window.studio.check());
  console.log('Exact reverse-seek pixels match on all five canvases. E-Ink device coverage ' + coverage + '%.');
  console.log('All four Fast Talk modes and three Security focus states differ. Orbit and time both change pixels.');
  console.log(
    'Hidden setters render immediately. Audio, DSP, artwork, custom text, layer highlight, explosion and rear angle change pixels.',
  );
  await page.evaluate(() => window.studio.checkResize());
  console.log('An initially collapsed canvas paints when resized in a hidden tab.');
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.evaluate(() => window.studio.checkReducedMotion());
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  console.log('Continuous animation pauses while hidden or under reduced motion.');
  await page.evaluate(() => window.studio.checkForeground());
  console.log('Foreground animation moves through an intermediate rear angle and renders the pulse at its start and midpoint.');
  await page.evaluate(() => window.studio.pose('recordings'));
  const idleRecording = await page.screenshot({ animations: 'disabled' });
  const pulseArea = await page.evaluate(() => {
    window.studio.pose('recordings');
    return window.studio.pulse();
  });
  await page.waitForTimeout(950);
  const settledRecording = await page.screenshot({ animations: 'disabled' });
  assert.ok(idleRecording.equals(settledRecording), 'Recording pulse did not restore the idle frame after 900 ms');
  console.log('Recording pulse changes ' + (pulseArea * 100).toFixed(1) + '% of canvas pixels and returns to idle.');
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
