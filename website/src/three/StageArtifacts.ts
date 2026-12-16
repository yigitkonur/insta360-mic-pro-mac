import * as THREE from 'three';
import { crystal, opal } from './StudioEnv';
import { finish, lettering, part, rounded, TAU, unit, wire } from './geometry';
import type { AudioCompareMode, DspPresetId } from './types';

function stadium(length: number, width: number, depth: number, bevel: number) {
  const s = new THREE.Shape(),
    r = width / 2,
    dx = length / 2 - r;
  s.moveTo(-dx, -r);
  s.lineTo(dx, -r);
  s.absarc(dx, 0, r, -Math.PI / 2, Math.PI / 2, false);
  s.lineTo(-dx, r);
  s.absarc(-dx, 0, r, Math.PI / 2, Math.PI * 1.5, false);
  return new THREE.ExtrudeGeometry(s, {
    depth,
    bevelEnabled: true,
    bevelSegments: 5,
    bevelSize: bevel,
    bevelThickness: bevel,
    curveSegments: 36,
  }).rotateX(-Math.PI / 2);
}

function brushedSilver() {
  const texture = new Uint8Array(32 * 160 * 4);
  let seed = 29;
  for (let y = 0; y < 160; y++) {
    seed = Math.imul(seed, 16807) | 0;
    const intensity = 156 + (seed >>> 27);
    for (let i = y * 32 * 4; i < (y + 1) * 32 * 4; i += 4) {
      texture[i] = texture[i + 1] = texture[i + 2] = intensity;
      texture[i + 3] = 255;
    }
  }
  const roughnessMap = new THREE.DataTexture(texture, 32, 160);
  roughnessMap.wrapS = roughnessMap.wrapT = THREE.RepeatWrapping;
  roughnessMap.magFilter = THREE.LinearFilter;
  roughnessMap.needsUpdate = true;
  const m = new THREE.MeshPhysicalMaterial({
    color: '#aeb5c4',
    metalness: 0.96,
    roughness: 0.42,
    roughnessMap,
    anisotropy: 0.44,
    clearcoat: 0.4,
    clearcoatRoughness: 0.2,
  });
  m.addEventListener('dispose', () => roughnessMap.dispose());
  return m;
}

const channels = {
  studio: { heights: [0.44, 0.19, 0.62], colors: ['#52b4d8', '#64d0ad', '#ad87e2'] },
  noisy: { heights: [0.27, 0.71, 0.34], colors: ['#97caed', '#9df9be', '#b5b7fc'] },
  podcast: { heights: [0.59, 0.38, 0.71], colors: ['#b7bbfb', '#abe5dd', '#ffceac'] },
} as const;

const PRESET_ORDER: readonly DspPresetId[] = ['studio', 'noisy', 'podcast'];

export class ControlDockArtifact extends THREE.Group {
  private readonly caps: THREE.Group[] = [];
  private readonly hitZones: THREE.Object3D[] = [];
  private readonly lights: THREE.MeshPhysicalMaterial[] = [];
  private readonly tint = new THREE.Color();

  constructor() {
    super();
    const silver = brushedSilver();
    const pearl = new THREE.MeshPhysicalMaterial({
      color: '#272b36',
      metalness: 0.93,
      roughness: 0.2,
      clearcoat: 1,
    });
    part(this, stadium(2.82, 0.99, 0.28, 0.095), silver);
    part(this, stadium(2.71, 0.88, 0.014, 0.016), pearl, 0, 0.375);
    part(this, stadium(2.5, 0.69, 0.006, 0.012), pearl, 0, 0.404);
    const glass = opal('#effaff', 0.9);
    glass.thickness = 0.24;
    const collar = new THREE.MeshStandardMaterial({ color: '#505968', metalness: 0.86, roughness: 0.28 });
    for (let i = 0; i < 3; i++) {
      const preset = PRESET_ORDER[i];
      const x = (i - 1) * 0.8;
      const baseRing = part(this, new THREE.CylinderGeometry(0.246, 0.27, 0.032, 64), collar, x, 0.43);
      baseRing.userData.dspPreset = preset;
      const peg = new THREE.Group();
      peg.position.set(x, 0.443, 0);
      peg.userData.dspPreset = preset;
      this.add(peg);
      const profile = [
        [0.001, 0],
        [0.156, 0],
        [0.17, 0.02],
        [0.17, 0.93],
        [0.164, 0.972],
        [0.143, 0.997],
        [0.001, 1],
      ];
      const geometry = new THREE.LatheGeometry(
        profile.map(([r, y]) => new THREE.Vector2(r, y)),
        64,
      );
      const shell = part(peg, geometry, glass);
      shell.userData.dspPreset = preset;
      const light = new THREE.MeshPhysicalMaterial({
        roughness: 0.3,
        metalness: 0.38,
        clearcoat: 0.7,
        emissiveIntensity: 0.12,
      });
      const innerCore = part(peg, new THREE.CylinderGeometry(0.141, 0.141, 0.93, 64), light, 0, 0.467);
      innerCore.userData.dspPreset = preset;
      const cap = new THREE.MeshPhysicalMaterial({
        color: '#fff1d9',
        metalness: 0.26,
        roughness: 0.28,
        iridescence: 1,
      });
      const capMesh = part(peg, new THREE.CylinderGeometry(0.142, 0.148, 0.024, 64), cap, 0, 0.965);
      capMesh.userData.dspPreset = preset;
      // Generous invisible hit cylinder so clicking short or tall bars feels effortless
      const hitMat = new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false });
      const hitMesh = part(this, new THREE.CylinderGeometry(0.32, 0.32, 1.15, 16), hitMat, x, 0.96);
      hitMesh.userData.dspPreset = preset;
      this.caps.push(peg);
      this.hitZones.push(hitMesh, shell, innerCore, capMesh, baseRing);
      this.lights.push(light);
    }
    this.setPreset('studio', 1);
  }

  get interactiveObjects(): THREE.Object3D[] {
    return this.hitZones;
  }

  setPreset(preset: DspPresetId, blend: number) {
    const { heights, colors } = channels[preset];
    this.caps.forEach((peg, i) => {
      peg.scale.y = THREE.MathUtils.lerp(peg.scale.y, heights[i], blend);
      const light = this.lights[i];
      light.color.lerp(this.tint.set(colors[i]), blend);
      light.emissive.copy(light.color);
    });
  }

  dispose() {
    finish(this);
  }
}

function frequencyLoop(jagged: boolean, index: number) {
  const pts: THREE.Vector3[] = [];
  const count = jagged ? 42 : 96;
  for (let i = 0; i < count; i++) {
    const a = (i / count) * TAU;
    const modulation = jagged
      ? 0.11 * (i % 2 ? 1 : -1) + 0.05 * Math.sin(a * 7 + index)
      : 0.04 * Math.sin(a * 3 + index * 0.3);
    const r = 1 + modulation;
    pts.push(new THREE.Vector3(0.055 * Math.sin(a * 2), Math.cos(a) * r, Math.sin(a) * r));
  }
  const curve = new THREE.CatmullRomCurve3(pts, true, 'centripetal', 0.5);
  return new THREE.TubeGeometry(curve, jagged ? 120 : 128, 0.032, 8, true);
}

export class LC3WaveBeam extends THREE.Group {
  private readonly hd = new THREE.Group();
  private readonly classic = new THREE.Group();
  constructor() {
    super();
    this.add(this.hd, this.classic);
    const silver = brushedSilver();
    const hdColors = ['#3c85cc', '#37b4c7', '#86c2f1', '#8e83cb', '#83b8ce', '#5b91c4'];
    for (const [group, low] of [
      [this.hd, false],
      [this.classic, true],
    ] as const) {
      for (let i = 0; i < 6; i++) {
        const color = low ? '#9e927e' : hdColors[i];
        const m = new THREE.MeshPhysicalMaterial({
          color,
          emissive: color,
          emissiveIntensity: low ? 0.04 : 0.13,
          metalness: 0.48,
          roughness: 0.18,
          clearcoat: 1,
          iridescence: low ? 0 : 0.85,
        });
        part(group, frequencyLoop(low, i), m);
      }
    }
    const receiver = new THREE.Group();
    receiver.position.set(2.25, 0, 0);
    this.add(receiver);
    const triangle = new THREE.Shape();
    triangle.moveTo(-0.47, -0.48);
    triangle.lineTo(0.45, -0.48);
    triangle.lineTo(0.09, 0.58);
    triangle.closePath();
    const backing = new THREE.MeshPhysicalMaterial({
      color: '#728dc8',
      metalness: 0.66,
      roughness: 0.2,
      iridescence: 0.85,
      clearcoat: 1,
    });
    const facet = part(
      receiver,
      new THREE.ExtrudeGeometry(triangle, {
        depth: 0.12,
        bevelSize: 0.012,
        bevelThickness: 0.012,
        bevelSegments: 3,
      }),
      backing,
      0,
      0.015,
      -0.215,
    );
    facet.scale.set(0.85, 0.85, 1);
    facet.rotation.y = -0.28;
    const prism = part(
      receiver,
      new THREE.ExtrudeGeometry(triangle, {
        depth: 0.39,
        bevelSegments: 4,
        bevelSize: 0.045,
        bevelThickness: 0.045,
      }),
      opal('#b5d8f2', 0.9),
      0,
      0.02,
      -0.22,
    );
    prism.rotation.y = -0.28;
    const core = new THREE.MeshPhysicalMaterial({
      color: '#80bfe2',
      metalness: 0.39,
      roughness: 0.19,
      iridescence: 1,
    });
    part(receiver, new THREE.OctahedronGeometry(0.215), core, 0, -0.07, 0);
    part(receiver, rounded(1, 0.095, 0.52, 0.045), silver, 0, -0.52, 0);
    const mark = lettering('VIRTUAL MIC', 0.79, 0.106, '#354e72', 700);
    mark.position.set(0, -0.39, 0.37);
    receiver.add(mark);
  }

  pose(t: number, mode: AudioCompareMode) {
    this.hd.visible = mode === 'lc3-48k';
    this.classic.visible = !this.hd.visible;
    const group = this.hd.visible ? this.hd : this.classic;
    group.children.forEach((ring, i) => {
      const wave = 0.5 + 0.5 * Math.sin(t * TAU - i * 0.74);
      const r =
        (0.43 + Math.sin(((i + 0.5) / 6) * Math.PI) * 0.29 + wave * 0.055) * (this.hd.visible ? 1 : 0.57);
      ring.position.set(i * 0.32 - 0.05, 0.035 * Math.sin(i * 0.8), 0);
      ring.scale.setScalar(r);
      ring.rotation.set(t * 0.32 + i * 0.22, -0.43, 0.11);
    });
  }
  dispose() {
    finish(this);
  }
}

export class BluetoothPacketRings extends THREE.Group {
  private readonly packets: THREE.Group[] = [];
  private readonly shells: THREE.MeshPhysicalMaterial[] = [];
  private readonly surges: THREE.Mesh<THREE.TubeGeometry, THREE.MeshBasicMaterial>[] = [];
  private orbit(u: number, lane: number) {
    return new THREE.Vector3(
      1.62 * Math.cos(u),
      (0.56 + lane * 0.12) * Math.sin(u) + 0.25 * Math.cos(u),
      0.94 * Math.sin(u) - 0.3 * Math.cos(u),
    );
  }
  constructor() {
    super();
    for (let lane = 0; lane < 2; lane++) {
      const points = Array.from({ length: 72 }, (_, i) => this.orbit((i / 72) * TAU, lane));
      const material = new THREE.MeshPhysicalMaterial({
        color: lane ? '#78b8ce' : '#878cc2',
        metalness: 0.55,
        roughness: 0.23,
        transparent: true,
        opacity: 0.72,
        depthWrite: false,
      });
      const track = new THREE.CatmullRomCurve3(points, true);
      part(this, new THREE.TubeGeometry(track, 120, 0.011, 6, true), material);
      // Two laps let a moving highlight cross the seam in one draw range.
      const doubleLap = new THREE.CurvePath<THREE.Vector3>();
      doubleLap.add(track);
      doubleLap.add(track);
      const surge = part(
        this,
        new THREE.TubeGeometry(doubleLap, 240, 0.032, 6, false),
        new THREE.MeshBasicMaterial({
          color: lane ? '#568aff' : '#42f6af',
          transparent: true,
          depthWrite: false,
          toneMapped: false,
        }),
      );
      surge.visible = false;
      this.surges.push(surge);
    }
    for (let i = 0; i < 4; i++) {
      const packet = new THREE.Group();
      const mat = new THREE.MeshPhysicalMaterial({
        color: i % 2 ? '#aaceed' : '#c4e5d4',
        roughness: 0.23,
        clearcoat: 1,
        metalness: 0.3,
        iridescence: 0.52,
        emissive: i % 2 ? '#246bff' : '#11d68a',
        emissiveIntensity: 0,
      });
      part(packet, rounded(0.51, 0.25, 0.13, 0.06), mat);
      const id = lettering(i % 2 ? 'WAV' : 'OGG', 0.35, 0.135, '#1c3850', 700);
      id.position.z = 0.069;
      packet.add(id);
      this.add(packet);
      this.packets.push(packet);
      this.shells.push(mat);
    }
  }
  pose(t: number, filePulse = 1) {
    const energy = 1 - THREE.MathUtils.smoothstep(filePulse, 0.42, 1);
    this.surges.forEach((surge, lane) => {
      surge.visible = filePulse < 1;
      if (!surge.visible) return;
      const start = (t + filePulse * 1.4 + lane * 0.5) % 1;
      const { tubularSegments, radialSegments } = surge.geometry.parameters;
      const indicesPerStep = radialSegments * 6;
      const firstStep = Math.floor(start * tubularSegments / 2);
      surge.geometry.setDrawRange(firstStep * indicesPerStep, Math.ceil(8 + energy * 27) * indicesPerStep);
      surge.material.opacity = energy;
    });
    this.packets.forEach((packet, i) => {
      const a = TAU * (t + i / 4 + (filePulse < 1 ? filePulse : 0));
      packet.position.copy(this.orbit(a, i % 2));
      packet.rotation.set(-0.16, 0.25 * Math.sin(a), 0.11 * Math.cos(a));
      packet.scale.setScalar(1 + energy * 0.12);
      this.shells[i].emissiveIntensity = energy * (0.64 + 0.35 * Math.cos(a));
    });
  }
  dispose() {
    finish(this);
  }
}

export class CrystalCheckArtifact extends THREE.Group {
  constructor() {
    super();
    const shell = opal('#f7faff', 1);
    shell.thickness = 0.43;
    shell.roughness = 0.033;
    shell.transmission = 0.96;
    const lens = part(this, new THREE.SphereGeometry(1.17, 96, 64), shell);
    lens.scale.z = 0.62;
    // The opaque check is inside the lens and is present in the transmission pass.
    const backing = new THREE.SphereGeometry(1.065, 96, 48);
    const positions = backing.getAttribute('position'),
      colors: number[] = [];
    const film = new THREE.Color(),
      edge = new THREE.Color('#8899ba');
    for (let i = 0; i < positions.count; i++) {
      const x = positions.getX(i) / 1.065,
        y = positions.getY(i) / 1.065,
        r = Math.min(1, Math.hypot(x, y));
      const phase = 0.5 + 0.16 * x - 0.22 * y + r * r * 0.32 + 0.07 * Math.sin(4 * y);
      film.setHSL(phase % 1, 0.47, 0.85 - 0.056 * r, THREE.SRGBColorSpace);
      film.lerp(edge, 0.55 * r ** 7);
      colors.push(film.r, film.g, film.b);
    }
    backing.setAttribute('color', new THREE.Float32BufferAttribute(colors, 3));
    const nacre = new THREE.MeshPhysicalMaterial({
      vertexColors: true,
      metalness: 0.26,
      roughness: 0.25,
      clearcoat: 0.9,
      clearcoatRoughness: 0.11,
      iridescence: 0.65,
      envMapIntensity: 0.54,
    });
    const foil = part(this, backing, nacre, 0, 0, -0.24);
    foil.scale.z = 0.095;
    const enamel = new THREE.MeshPhysicalMaterial({
      color: '#07864b',
      emissive: '#05432d',
      emissiveIntensity: 0.09,
      metalness: 0.46,
      roughness: 0.19,
      clearcoat: 1,
      clearcoatRoughness: 0.1,
    });
    const profile: [number, number, number][] = [
      [-0.58, -0.01, 0.02],
      [-0.48, -0.13, 0.06],
      [-0.27, -0.34, 0.08],
      [-0.17, -0.38, 0.09],
      [-0.05, -0.28, 0.11],
      [0.3, 0.16, 0.12],
      [0.61, 0.55, 0.12],
    ];
    part(this, wire(profile, 0.112, true, 74), enamel);
    for (const end of [profile[0], profile[profile.length - 1]])
      part(this, new THREE.SphereGeometry(0.112, 24, 16), enamel, ...end);
    const rim = part(this, new THREE.TorusGeometry(1.094, 0.022, 12, 144), crystal('#cad5fc'), 0, 0, -0.035);
    rim.scale.z = 0.8;
    const edgeMetal = new THREE.MeshPhysicalMaterial({
      color: '#abc2d6',
      metalness: 0.89,
      roughness: 0.17,
      clearcoat: 1,
      iridescence: 1,
      iridescenceIOR: 1.32,
      iridescenceThicknessRange: [180, 530],
    });
    part(this, new THREE.TorusGeometry(1.139, 0.018, 16, 160), edgeMetal, 0, 0, 0.075);
  }
  dispose() {
    finish(this);
  }
}

export const animationBlend = (seconds: number, rate = 8) => unit(1 - Math.exp(-seconds * rate));
