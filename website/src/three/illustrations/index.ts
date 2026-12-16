import * as T from 'three';
import { MicProModel } from '../MicProModel';
import {
  BluetoothPacketRings,
  ControlDockArtifact,
  CrystalCheckArtifact,
  LC3WaveBeam,
} from '../StageArtifacts';
import { createStudioEnvironment, lightProduct } from '../StudioEnv';
import { finish, part, TAU } from '../geometry';
import type { EInkPresetId } from '../types';
import {
  alloy,
  backupWafers,
  diskImage,
  enamel,
  encoder,
  glass,
  localShield,
  menuShard,
  pairingRing,
  pigmentFan,
  place,
  ring,
  terminalKey,
  type XYZ,
} from './props';

function ribbon(g: T.Group, scale: number, offset: number, social: boolean) {
  const positions: number[] = [],
    colors: number[] = [],
    indices: number[] = [];
  const color = new T.Color(),
    pearl = new T.Color('#e1eaf3');
  const steps = social ? 220 : 144,
    bands = social ? 32 : 8;
  for (let i = 0; i <= steps; i++) {
    const t = i / steps,
      a = t * TAU;
    for (let j = 0; j <= bands; j++) {
      const v = j / bands - 0.5;
      if (social) {
        const roll = 5.4 * t + offset * 0.42;
        const section = (j / bands) * TAU,
          width = 0.35 + 0.2 * Math.cos(a * 0.87 + offset * 0.55);
        const across = Math.cos(section) * width,
          thickness = Math.sin(section) * 0.066;
        positions.push(
          -7.9 + 15.8 * t,
          -1.4 +
            Math.sin(a * 0.88 + offset * 0.15) * 1.22 +
            offset * 0.39 +
            across * Math.cos(roll) -
            thickness * Math.sin(roll),
          -2.1 + Math.sin(a + offset * 0.23) * 0.82 + across * Math.sin(roll) + thickness * Math.cos(roll),
        );
      } else {
        const r = scale + v * 0.14;
        positions.push(r * Math.cos(a), r * Math.sin(a), 0.1 * Math.sin(2 * a + 0.6 * offset) + v * 0.085);
      }
      color.setHSL(
        (0.49 + 0.17 * Math.sin(a * 1.5 + offset * 0.39) + 0.16 * v + 0.08 * Math.cos(a * 3)) % 1,
        0.38,
        0.64 + v * 0.27,
        T.SRGBColorSpace,
      );
      if (social) color.lerp(pearl, 0.35);
      colors.push(color.r, color.g, color.b);
      if (i < steps && j < bands) {
        const p = i * (bands + 1) + j;
        indices.push(p, p + bands + 1, p + 1, p + 1, p + bands + 1, p + bands + 2);
      }
    }
  }
  const geo = new T.BufferGeometry();
  geo.setAttribute('position', new T.Float32BufferAttribute(positions, 3));
  geo.setAttribute('color', new T.Float32BufferAttribute(colors, 3));
  geo.setIndex(indices);
  geo.computeVertexNormals();
  const foil = alloy('#ffffff', 0.18);
  foil.vertexColors = true;
  foil.side = T.DoubleSide;
  foil.iridescence = 0.78;
  foil.metalness = 0.59;
  if (social) {
    foil.transmission = 0.46;
    foil.metalness = 0.19;
    foil.thickness = 0.32;
    foil.roughness = 0.11;
    foil.ior = 1.46;
  }
  part(g, geo, foil);
}

function composition(id: string) {
  const root = new T.Group();
  let microphone: MicProModel | undefined;
  function mic(pos: XYZ, rot: XYZ, s: number, screen: EInkPresetId = 'retro-mic') {
    microphone = new MicProModel();
    microphone.screen.setPreset(screen);
    microphone.screen.settle();
    place(root, microphone, pos, rot, s);
  }
  switch (id) {
    case 'step-pair': {
      mic([-0.67, -0.05, 0.18], [0.19, -0.43, -0.17], 0.76, 'cyberpunk-cat');
      place(root, pairingRing(), [1.11, 0.39, -0.07], [-0.21, 0.59, -0.16], 0.93);
      break;
    }
    case 'step-48k': {
      mic([-1.13, -0.22, 0.08], [0.15, -0.71, -0.28], 0.67);
      const beam = new LC3WaveBeam();
      beam.pose(0.36, 'lc3-48k');
      place(root, beam, [-0.19, 0.03, -0.1], [-0.22, -0.21, 0.28], 0.98);
      break;
    }
    case 'step-studio': {
      mic([-0.48, 0.25, -0.1], [-0.16, -0.37, -0.16], 0.76, 'on-air');
      const dock = new ControlDockArtifact();
      dock.setPreset('podcast', 1);
      place(root, dock, [0.9, -0.96, 0.68], [0.49, -0.15, -0.14], 0.8);
      const key = new T.DirectionalLight('#ffac64', 2.9);
      key.position.set(4, 2, 2);
      root.add(key);
      break;
    }
    case 'feat-lc3': {
      mic([0, -0.56, 0.0], [1.0, -0.19, -0.3], 0.88);
      for (let i = 0; i < 4; i++) {
        const wave = new T.Group();
        ribbon(wave, 0.43 + i * 0.135, i, false);
        ring(wave, 0.43 + i * 0.135, 0.02, glass('#c1dff3'));
        place(root, wave, [0.19 + i * 0.11, 0.48 + 0.29 * i, 0.26 - i * 0.02], [-1.06, 0.2, -0.3]);
      }
      break;
    }
    case 'feat-dsp': {
      mic([-0.68, 0.51, -0.46], [0.65, -0.61, -0.34], 0.62, 'retro-mic');
      const dock = new ControlDockArtifact();
      dock.setPreset('noisy', 1);
      place(root, dock, [0.2, -0.35, 0.51], [0.53, -0.29, -0.25], 0.95);
      place(root, encoder(), [1.3, -0.69, 1.3], [-0.46, -0.18, -0.28], 0.77);
      for (let i = 0; i < 3; i++)
        part(
          dock,
          new T.SphereGeometry(0.042, 20, 12),
          enamel(i === 2 ? '#ffc66a' : '#35dc9c'),
          -0.3 + i * 0.14,
          0.21,
          0.56,
        );
      break;
    }
    case 'feat-eink': {
      mic([-0.17, -0.42, 0.18], [0.04, -0.35, -0.13], 0.72, 'cyberpunk-cat');
      place(root, pigmentFan(), [0.26, 0.19, -0.23], [0, -0.03, -0.27]);
      break;
    }
    case 'feat-ble': {
      mic([-0.22, 0.05, 0.05], [0.12, Math.PI - 0.36, -0.18], 0.78);
      const p = new BluetoothPacketRings();
      p.pose(0.453, 0.64);
      place(root, p, [0.11, -0.22, 0.0], [-0.6, -0.17, 0.32], 1.16);
      break;
    }
    case 'feat-menubar':
      mic([-0.43, -0.4, -0.23], [0.54, -0.37, -0.2], 0.74, 'on-air');
      place(root, menuShard(), [0.57, 0.94, 0.98], [-0.2, -0.32, -0.15], 0.91);
      break;
    case 'feat-cli':
      place(root, terminalKey(), [0, 0, 0], [0.35, -0.47, -0.13]);
      break;
    case 'trust-notarized':
      place(root, new CrystalCheckArtifact(), [0, 0, 0], [0.06, -0.27, -0.12]);
      break;
    case 'trust-local':
      place(root, localShield(), [0, 0, 0], [0.12, -0.29, -0.12]);
      break;
    case 'trust-backup':
      place(root, backupWafers(), [0, 0, 0], [-0.75, 0.38, -0.21]);
      break;
    case 'closing-dmg-mic':
      place(root, diskImage(), [1.0, 0.24, -0.18], [-0.11, 0.53, -0.05], 1.05);
      mic([-0.78, -0.13, 0.38], [0.17, -0.43, -0.16], 0.79, 'retro-mic');
      break;
    case 'share-card':
      mic([1.58, 0.03, 0.62], [0.27, -0.35, -0.17], 1.13, 'cyberpunk-cat');
      for (let i = 0; i < 4; i++) ribbon(root, 1, i, true);
      break;
    case 'brand-logo':
      mic([0, 0, 0], [0.22, -0.44, -0.14], 1.0, 'retro-mic');
      break;
    default:
      throw Error('Unknown illustration ' + id);
  }
  return {
    root,
    dispose() {
      microphone?.dispose();
      finish(root);
    },
  };
}

function projectedBounds(root: T.Group) {
  // Orthographic view looks down -Z. Measure actual mesh vertices rather than
  // rotated bounding boxes, which overestimate the diameter of a tilted puck.
  root.updateMatrixWorld(true);
  const box = new T.Box2(),
    p = new T.Vector3(),
    xy = new T.Vector2();
  root.traverseVisible((o) => {
    if (!(o instanceof T.Mesh) || o instanceof T.InstancedMesh) return;
    const attr = o.geometry.attributes.position;
    for (let i = 0; i < attr.count; i++) {
      p.fromBufferAttribute(attr, i).applyMatrix4(o.matrixWorld);
      box.expandByPoint(xy.set(p.x, p.y));
    }
  });
  return box;
}

function backdrop() {
  const c = document.createElement('canvas');
  c.width = 1200;
  c.height = 630;
  const ctx = c.getContext('2d')!;
  ctx.fillStyle = '#e6e8ee';
  ctx.fillRect(0, 0, c.width, c.height);
  for (const [x, y, r, color] of [
    [290, 100, 590, '#fffdfa'],
    [1090, 170, 525, '#c9d7ec'],
    [620, 580, 410, '#e5dff0'],
    [270, 630, 350, '#d5ece9'],
  ] as const) {
    const l = ctx.createRadialGradient(x, y, 0, x, y, r);
    l.addColorStop(0, color);
    l.addColorStop(1, color + '00');
    ctx.fillStyle = l;
    ctx.fillRect(0, 0, c.width, c.height);
  }
  const t = new T.CanvasTexture(c);
  t.colorSpace = T.SRGBColorSpace;
  return t;
}

export function renderIllustration(id: string, w: number, h: number) {
  const canvas = document.createElement('canvas');
  const renderer = new T.WebGLRenderer({ canvas, antialias: true, alpha: true, preserveDrawingBuffer: true });
  renderer.setPixelRatio(window.devicePixelRatio);
  renderer.setSize(w, h, false);
  renderer.outputColorSpace = T.SRGBColorSpace;
  renderer.toneMapping = T.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 0.99;
  const scene = new T.Scene(),
    env = createStudioEnvironment(renderer);
  scene.environment = env.texture;
  lightProduct(scene);
  const product = composition(id);
  scene.add(product.root);
  const box = projectedBounds(product.root),
    size = box.getSize(new T.Vector2()),
    center = box.getCenter(new T.Vector2());
  const share = id === 'share-card';
  const logo = id === 'brand-logo';
  const span = share ? 5.4 : Math.max((size.x * h) / w, size.y) / (logo ? 0.9 : 0.735);
  const halfW = (span * w) / h / 2,
    halfH = span / 2;
  const cam = new T.OrthographicCamera(-halfW, halfW, halfH, -halfH, 0.1, 100);
  cam.position.set(share ? 0 : center.x, share ? 0 : center.y, 14);
  const bg = share ? backdrop() : null;
  const out = document.createElement('canvas');
  out.width = canvas.width;
  out.height = canvas.height;
  const ctx = out.getContext('2d', { willReadFrequently: true })!;
  try {
    if (share) {
      scene.background = bg;
      renderer.render(scene, cam);
      ctx.drawImage(canvas, 0, 0);
    } else {
      // The first exposure provides coverage; the second provides a bright
      // studio for the physical transmission pass to refract behind the glass.
      renderer.setClearColor('#fbfcfe', 0);
      renderer.render(scene, cam);
      ctx.drawImage(canvas, 0, 0);
      ctx.globalCompositeOperation = 'source-in';
      scene.background = new T.Color('#f8fafe');
      renderer.render(scene, cam);
      ctx.drawImage(canvas, 0, 0);
      if (!logo) {
        ctx.globalCompositeOperation = 'destination-over';
        ctx.save();
        ctx.translate(out.width * 0.5, out.height * (0.5 + (size.y / span) * 0.5 + 0.032));
        ctx.scale(out.width * (size.x / (halfW * 2)) * 0.4, out.height * 0.031);
        const shadow = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
        shadow.addColorStop(0, 'rgba(53,67,88,.15)');
        shadow.addColorStop(0.48, 'rgba(62,75,91,.085)');
        shadow.addColorStop(1, 'rgba(74,85,98,0)');
        ctx.fillStyle = shadow;
        ctx.fillRect(-1, -1, 2, 2);
        ctx.restore();
      }
    }
    const final = document.createElement('canvas');
    final.width = w;
    final.height = h;
    const f = final.getContext('2d')!;
    f.imageSmoothingQuality = 'high';
    f.drawImage(out, 0, 0, w, h);
    const px = f.getImageData(0, 0, w, h).data;
    let x0 = w,
      y0 = h,
      x1 = -1,
      y1 = -1;
    for (let y = 0; y < h; y++)
      for (let x = 0; x < w; x++) {
        if (px[4 * (y * w + x) + 3] < 128) continue;
        x0 = Math.min(x, x0);
        x1 = Math.max(x1, x);
        y0 = Math.min(y, y0);
        y1 = Math.max(y, y1);
      }
    const gl = renderer.getContext(),
      debug = gl.getExtension('WEBGL_debug_renderer_info');
    return {
      png: share ? final.toDataURL() : out.toDataURL(),
      bounds: [x0, y0, x1, y1],
      backend: debug ? gl.getParameter(debug.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER),
      source: [canvas.width, canvas.height],
    };
  } finally {
    product.dispose();
    env.dispose();
    bg?.dispose();
    renderer.dispose();
    renderer.forceContextLoss();
  }
}
