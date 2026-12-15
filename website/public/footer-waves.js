// Bayer-dithered 48 kHz acoustic horizon inspired by Browser Talk's footer-clouds.js.
// Renders five layered harmonic ridges + a transmitter mast beacon in 8x8 ordered dither.
// Paints Frame 0 immediately (even in background tabs), pauses off-screen/hidden, and holds still under reduced motion.

const CELL = 3;
const BAYER = [
  0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26,
  12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
  3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
  15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21,
].map((v) => (v + 0.5) / 64);

const TONES = [
  [206, 212, 222],
  [162, 170, 184],
  [118, 126, 142],
  [80, 87, 101],
  [36, 40, 48],
];
const MAST = [52, 58, 70];
const BEACON = '#16834b';
const READOUTS = [
  '48.0 kHz · LC3 96 kbps',
  'RFCOMM Port 12 · 24 kHz Nyquist',
  'RFCOMM Port 10 · 18 live DSP fields',
  'Spectra E6 · 6 pigments · 0 mW hold',
  'Core Audio Tap · zero drivers',
];

const clamp01 = (v) => Math.min(1, Math.max(0, v));
const hash = (a, b) => {
  let h = Math.imul(a ^ 0x9e3779b9, 0x85ebca6b) ^ Math.imul(b + 0x632be5ab, 0xc2b2ae35);
  h ^= h >>> 15;
  h = Math.imul(h, 0x2c1b3c6d);
  return ((h ^ (h >>> 12)) >>> 0) / 4294967296;
};
function noise(x, y) {
  const xi = Math.floor(x), yi = Math.floor(y), xf = x - xi, yf = y - yi;
  const u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf);
  const a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1);
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
}

function mountAcousticHorizon(box) {
  const canvas = box.querySelector('canvas');
  const tip = box.querySelector('.footer-tip');
  if (!canvas || !tip) return;
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');

  let cols = 0, rows = 0, dpr = 1;
  let owner = new Int8Array(0);
  let base = new Float32Array(0);
  let mastCol = 0, mastTop = 0;
  let img = null, off = null, octx = null;
  const pointer = { x: -1, y: -1, inside: false };
  let part = 0, start = 0, visible = false, raf = 0, last = 0;

  function build() {
    const w = box.clientWidth, h = box.clientHeight;
    if (!w || !h) return;
    dpr = Math.min(2, devicePixelRatio || 1);
    cols = Math.ceil(w / CELL);
    rows = Math.ceil(h / CELL);
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
    off = document.createElement('canvas');
    off.width = cols * CELL;
    off.height = rows * CELL;
    octx = off.getContext('2d');
    img = octx.createImageData(off.width, off.height);

    // Five sculpted harmonic acoustic ridges (smooth multi-octave waveforms).
    const ridges = [];
    for (let i = 0; i < 5; i++) {
      const line = new Float32Array(cols);
      const baseY = rows * (0.34 + i * 0.13);
      const amp = rows * (0.14 - i * 0.012);
      const freq1 = (0.018 + i * 0.005);
      const freq2 = (0.047 + i * 0.011);
      const phase = i * 1.9 + 0.7;
      for (let x = 0; x < cols; x++) {
        const env = 0.45 + 0.55 * Math.sin((x / cols) * Math.PI);
        const harmonic =
          Math.sin(x * freq1 + phase) * 0.55 +
          Math.sin(x * freq2 - phase * 1.4) * 0.28 +
          Math.cos(x * freq1 * 2.7 + i) * 0.17;
        line[x] = baseY - harmonic * amp * env;
      }
      ridges.push(line);
    }

    mastCol = Math.round(cols * 0.72);
    mastTop = Math.round(rows * 0.14);
    const mastRadius = Math.max(4, Math.round(cols * 0.012));

    owner = new Int8Array(cols * rows).fill(-1);
    base = new Float32Array(cols * rows);
    const order = [4, 3, 2, 5, 1, 0];

    for (let y = 0; y < rows; y++) {
      for (let x = 0; x < cols; x++) {
        const k = y * cols + x;
        for (const el of order) {
          if (el === 5) {
            // Subtle chamfered transmitter beacon pillar rising from the acoustic ridge
            const dx = x - mastCol;
            if (y >= mastTop && Math.abs(dx) <= mastRadius) {
              owner[k] = 5;
              const face = dx < 0 ? 0.34 : 0.84;
              const grille = y > mastTop + 4 && y < mastTop + 18 && (y % 3 === 0) ? 0.22 : 0;
              base[k] = clamp01(face + grille);
              break;
            }
            if (x === mastCol && y >= mastTop - Math.round(rows * 0.06) && y < mastTop) {
              owner[k] = 5;
              base[k] = 0.88;
              break;
            }
            continue;
          }
          const depth = y - ridges[el][x];
          if (depth >= 0) {
            owner[k] = el;
            const tex = (noise(x * 0.11 + el * 7, y * 0.14) - 0.5) * 0.15;
            const slope = clamp01(0.28 + (depth / (rows * 0.35)) * 0.65);
            let v = slope * (0.52 + el * 0.09) + tex;
            if (depth < 1.6) v = Math.max(v, 0.58 + el * 0.06);
            base[k] = clamp01(v);
            break;
          }
        }
      }
    }
  }

  function draw(time) {
    if (!img || !octx) return;
    const data = img.data;
    data.fill(0);
    const drift = reduce.matches ? 0 : time * 0.55;
    const px = pointer.x / CELL, py = pointer.y / CELL;
    const radius = 44;
    const W = off.width;

    for (let y = 0; y < rows; y++) {
      for (let x = 0; x < cols; x++) {
        const k = y * cols + x;
        const el = owner[k];
        if (el < 0) continue;
        let v = base[k];
        let mist = noise(x * 0.028 + drift, y * 0.06) * (0.22 + (y / rows) * 0.42);
        if (part > 0.01) {
          const dist = Math.hypot(x - px, y - py);
          if (dist < radius) mist *= 1 - part * (1 - dist / radius) ** 1.5;
        }
        v = clamp01(v - mist * (el === 5 ? 0.35 : 0.38));
        if (el <= 1) v *= clamp01((y - rows * 0.1) / (rows * 0.36));
        if (v <= BAYER[(y & 7) * 8 + (x & 7)]) continue;
        const [R, G, B] = el === 5 ? MAST : TONES[el];
        const o0 = ((y * CELL) * W + x * CELL) * 4;
        for (const o of [o0, o0 + 4, o0 + W * 4, o0 + W * 4 + 4]) {
          data[o] = R; data[o + 1] = G; data[o + 2] = B; data[o + 3] = 255;
        }
      }
    }
    octx.putImageData(img, 0, 0);
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.imageSmoothingEnabled = false;
    ctx.drawImage(off, 0, 0, off.width * dpr, off.height * dpr);

    // Emerald live transmitter LED beacon on top of the mast
    ctx.fillStyle = BEACON;
    const s = Math.max(3, Math.round(3.5 * dpr));
    ctx.fillRect(
      Math.round((mastCol * CELL - 0.5) * dpr),
      Math.round((mastTop - rows * 0.06) * CELL * dpr) - s,
      s,
      s,
    );
  }

  function updateTip() {
    if (!pointer.inside) {
      tip.hidden = true;
      return;
    }
    const x = Math.floor(pointer.x / CELL), y = Math.floor(pointer.y / CELL);
    const el = x >= 0 && x < cols && y >= 0 && y < rows ? owner[y * cols + x] : -1;
    if (el < 0) {
      tip.hidden = true;
      return;
    }
    if (el === 5) {
      tip.textContent = 'TX B3P67G · 48 kHz LC3 locked';
    } else {
      const idx = Math.abs(Math.floor(x / 22) + el) % READOUTS.length;
      tip.textContent = READOUTS[idx];
    }
    tip.hidden = false;
    const room = box.clientWidth - pointer.x - 16;
    const flip = room < tip.offsetWidth + 12;
    tip.classList.toggle('flip', flip);
    const tx = flip ? pointer.x - tip.offsetWidth - 22 : pointer.x;
    tip.style.transform = `translate(${Math.round(tx)}px, ${Math.round(pointer.y)}px)`;
  }

  const now = () => (start ? (performance.now() - start) / 1000 : 0);
  function frame(t) {
    raf = 0;
    part += ((pointer.inside ? 1 : 0) - part) * 0.12;
    if (t - last > 33) {
      draw(now());
      last = t;
    }
    schedule();
  }
  function schedule() {
    if (raf || !visible || document.hidden || reduce.matches) return;
    raf = requestAnimationFrame(frame);
  }
  function rebuild() {
    build();
    draw(reduce.matches ? 0 : now());
    schedule();
  }

  box.addEventListener('pointermove', (e) => {
    const rect = box.getBoundingClientRect();
    pointer.x = e.clientX - rect.left;
    pointer.y = e.clientY - rect.top;
    pointer.inside = true;
    updateTip();
    if (reduce.matches) {
      part = 1;
      draw(0);
    }
  });
  box.addEventListener('pointerleave', () => {
    pointer.inside = false;
    updateTip();
    if (reduce.matches) {
      part = 0;
      draw(0);
    }
  });
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible && !start) start = performance.now();
    if (visible) schedule();
    else {
      cancelAnimationFrame(raf);
      raf = 0;
    }
  }).observe(box);
  new ResizeObserver(rebuild).observe(box);
  document.addEventListener('visibilitychange', schedule);
  reduce.addEventListener('change', rebuild);
  rebuild();
}

document.querySelectorAll('[data-footer-waves]').forEach(mountAcousticHorizon);
