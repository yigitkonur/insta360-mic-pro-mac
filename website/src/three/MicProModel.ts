import * as THREE from 'three';
import { EInkScreenTexture } from './EInkScreenTexture';
import { disc, finish, lettering, part, rounded, TAU, turned, unit } from './geometry';
import type { AnatomyLayerId } from './types';

const metal = (color: string, metalness = 0.82, roughness = 0.26) =>
  new THREE.MeshStandardMaterial({ color, metalness, roughness });

function ring(parent: THREE.Group, r: number, tube: number, z: number, mat: THREE.Material, arc = TAU) {
  return part(parent, new THREE.TorusGeometry(r, tube, 10, 144, arc), mat, 0, 0, z);
}

function rimStation(group: THREE.Group, angle: number, radius: number, z: number) {
  const station = new THREE.Group();
  station.rotation.set(Math.PI / 2, 0, angle, 'ZYX');
  station.position.set(Math.sin(angle) * radius, -Math.cos(angle) * radius, z);
  group.add(station);
  return station;
}

/** Artwork is printed on solder mask. The cell, shielding, spiral, and solder pads stand proud. */
function circuitMask() {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 512;
  const c = canvas.getContext('2d')!;
  c.fillStyle = '#164b46';
  c.fillRect(0, 0, 512, 512);
  for (let i = 0; i < 66; i++) {
    const x = ((i * 179 + 34) % 420) + 42,
      y = ((i * 73 + 95) % 420) + 42;
    const dx = ((i % 3) + 1) * 8,
      dy = i % 2 ? dx : -dx;
    c.strokeStyle = i % 4 ? '#318273' : '#b6a569';
    c.lineWidth = i % 7 ? 2 : 4;
    c.beginPath();
    c.moveTo(x, y);
    c.lineTo(x + dx, y);
    c.lineTo(x + dx * 2, y + dy);
    c.lineTo(x + dx * 3, y + dy);
    c.stroke();
    c.fillStyle = '#d0b776';
    c.beginPath();
    c.arc(x, y, 3.2, 0, TAU);
    c.fill();
    c.fillStyle = '#102f2d';
    c.beginPath();
    c.arc(x, y, 1.6, 0, TAU);
    c.fill();
  }
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  return texture;
}

function paperGrain() {
  const data = new Uint8Array(128 * 128);
  let seed = 37;
  for (let i = 0; i < data.length; i++) {
    seed = (Math.imul(seed, 1664525) + 1013904223) | 0;
    data[i] = seed >>> 24;
  }
  const texture = new THREE.DataTexture(data, 128, 128, THREE.RedFormat);
  texture.wrapS = texture.wrapT = THREE.RepeatWrapping;
  texture.repeat.set(3, 3);
  texture.magFilter = THREE.LinearFilter;
  texture.needsUpdate = true;
  return texture;
}

/** Ten millimetres per world unit. All moving assemblies share the same local Z axis. */
export class MicProModel extends THREE.Group {
  readonly einkFaceGroup = new THREE.Group();
  readonly bezelGroup = new THREE.Group();
  readonly statusRingGroup = new THREE.Group();
  readonly micGrilleGroup = new THREE.Group();
  readonly controlsGroup = new THREE.Group();
  readonly radioCoreGroup = new THREE.Group();
  readonly backMountGroup = new THREE.Group();
  readonly magnetGroup = new THREE.Group();
  readonly screen: EInkScreenTexture;
  private readonly housing = new THREE.MeshPhysicalMaterial({
    color: '#30343d',
    metalness: 0.86,
    roughness: 0.29,
    clearcoat: 0.34,
    clearcoatRoughness: 0.19,
  });
  private readonly cutEdge = metal('#747e8d', 0.93, 0.19);
  private readonly black = metal('#15171d', 0.28, 0.4);
  private readonly steel = metal('#717781', 0.94, 0.22);
  private readonly gold = metal('#e8a749', 0.93, 0.19);
  private readonly led = new THREE.MeshStandardMaterial({ roughness: 0.35, metalness: 0.12 });
  private ledIntensity = 0.55;
  private readonly spectra = new THREE.MeshBasicMaterial({ vertexColors: true, toneMapped: false });
  private diode!: THREE.Mesh<THREE.TorusGeometry, THREE.Material>;
  private readonly white = new THREE.Color('#ffffff');
  private readonly layerMarks = new Map<AnatomyLayerId, THREE.Mesh>();
  private readonly grain = paperGrain();
  private readonly pcb = circuitMask();

  constructor(onScreenReady?: () => void) {
    super();
    this.name = 'Insta360 Mic Pro TX';
    this.screen = new EInkScreenTexture(onScreenReady);
    for (const name of [
      'einkFaceGroup',
      'bezelGroup',
      'statusRingGroup',
      'micGrilleGroup',
      'controlsGroup',
      'radioCoreGroup',
      'backMountGroup',
      'magnetGroup',
    ] as const) {
      this[name].name = name;
      this.add(this[name]);
    }
    this.buildFront();
    this.buildRim();
    this.buildCore();
    this.buildBack();
    this.setLedColor('#4ee59c', 0.55);
    this.setExplode(0);
  }

  private buildFront() {
    const face = this.einkFaceGroup;
    part(
      face,
      turned([
        [0, 0.395],
        [1.56, 0.395],
        [1.68, 0.435],
        [1.69, 0.53],
        [1.64, 0.58],
        [1.55, 0.585],
        [0, 0.585],
      ]),
      this.black,
    );
    const paper = new THREE.MeshPhysicalMaterial({
      map: this.screen.texture,
      color: '#f4f0e9',
      roughness: 0.62,
      metalness: 0.02,
      clearcoat: 0.23,
      clearcoatRoughness: 0.25,
      envMapIntensity: 0.27,
      bumpMap: this.grain,
      bumpScale: 0.0011,
    });
    part(face, new THREE.CircleGeometry(1.55, 144), paper, 0, 0, 0.589);
    // Only the rolled edge of the cover glass catches a bright strip. The flat
    // face retains its diffuse printed pigments at normal viewing angles.
    part(
      face,
      turned([[1.6, 0.563], [1.588, 0.579], [1.568, 0.587], [1.55, 0.588]]),
      new THREE.MeshPhysicalMaterial({
        color: '#48525f', roughness: 0.09, metalness: 0.15,
        ior: 1.52, clearcoat: 1, clearcoatRoughness: 0.055,
      }),
    );
    ring(face, 1.643, 0.015, 0.563, this.steel);

    const chin = new THREE.Shape();
    const r = 1.56,
      y = -0.82,
      a = Math.asin(y / r);
    chin.moveTo(-Math.sqrt(r * r - y * y), y);
    chin.quadraticCurveTo(0, y + 0.065, Math.sqrt(r * r - y * y), y);
    chin.absarc(0, 0, r, a, -Math.PI - a, true);
    const chinMaterial = metal('#23262a', 0.4, 0.39);
    part(
      face,
      new THREE.ExtrudeGeometry(chin, { depth: 0.009, bevelEnabled: false, curveSegments: 64 }),
      chinMaterial,
      0,
      0,
      0.593,
    );
    const ink = metal('#cacecc', 0.28, 0.38);
    const power = ring(face, 0.121, 0.018, 0.607, ink, Math.PI * 1.65);
    power.position.set(-0.51, -1.1, 0.603);
    power.rotation.z = Math.PI * 0.68;
    power.scale.z = 0.3;
    part(face, rounded(0.033, 0.135, 0.012, 0.005), ink, -0.51, -1.0, 0.603);
    const rec = ring(face, 0.123, 0.017, 0.604, ink);
    rec.position.set(0.51, -1.1, 0.604);
    rec.scale.z = 0.3;
    part(face, disc(0.061, 0.009, 32), ink, 0.51, -1.1, 0.605);

    const underside = lettering('E6   ·   DISPLAY MODULE', 1.05, 0.105, '#b9c3c5');
    underside.position.set(0, 0.84, 0.392);
    underside.rotation.y = Math.PI;
    face.add(underside);
    this.layerMark('eink-face', face, 1.683, 0.546);
  }

  private buildRim() {
    const g = this.bezelGroup;
    const wall = turned(
      [
        [1.635, -0.37],
        [1.78, -0.37],
        [1.86, -0.322],
        [1.9, -0.24],
        [1.9, -0.14],
        [1.9, 0.14],
        [1.9, 0.32],
        [1.894, 0.402],
        [1.86, 0.495],
        [1.8, 0.555],
        [1.73, 0.565],
        [1.676, 0.539],
        [1.637, 0.47],
        [1.635, 0.34],
        [1.635, -0.37],
      ],
      160,
    );
    // Remove the lower shell faces at the actual connector opening.
    const pos = wall.getAttribute('position'),
      index = wall.index!,
      body: number[] = [],
      chamfer: number[] = [];
    for (let i = 0; i < index.count; i += 3) {
      const ids = [index.getX(i), index.getX(i + 1), index.getX(i + 2)];
      const x = ids.reduce((s, j) => s + pos.getX(j), 0) / 3;
      const y = ids.reduce((s, j) => s + pos.getY(j), 0) / 3;
      const z = ids.reduce((s, j) => s + pos.getZ(j), 0) / 3;
      if (y < -1.84 && Math.abs(x) < 0.38 && Math.abs(z) < 0.14) continue;
      // The short, lathe-cut lips reflect the light strips more sharply than
      // the anodized sidewall. Both surfaces share the same watertight mesh.
      const radius = Math.hypot(x, y);
      const cut = (z > 0.495 && z < 0.555 && radius > 1.8) || (z < -0.322 && radius > 1.78);
      (cut ? chamfer : body).push(...ids);
    }
    wall.setIndex(body.concat(chamfer));
    wall.addGroup(0, body.length, 0);
    wall.addGroup(body.length, chamfer.length, 1);
    g.add(new THREE.Mesh(wall, [this.housing, this.cutEdge]));
    ring(g, 1.873, 0.011, 0.431, this.steel);
    ring(g, 1.866, 0.012, -0.3, this.black);
    ring(g, 1.77, 0.032, 0.557, this.black);
    this.diode = ring(this.statusRingGroup, 1.773, 0.024, 0.574, this.led);
    const points = this.diode.geometry.getAttribute('position');
    const colors: number[] = [];
    const base = new THREE.Color();
    for (let i = 0; i < points.count; i++) {
      const h = Math.atan2(points.getY(i), points.getX(i)) / TAU + 0.5;
      base.setHSL(h, 0.76, 0.67, THREE.SRGBColorSpace);
      colors.push(base.r, base.g, base.b);
    }
    this.diode.geometry.setAttribute('color', new THREE.Float32BufferAttribute(colors, 3));
    this.layerMark('bezel-array', g, 1.884, 0.407);

    const pore = new THREE.CircleGeometry(0.013, 10);
    const pores = new THREE.InstancedMesh(pore, metal('#0b1018', 0.08, 0.8), 3 * 30);
    const grille = metal('#606978', 0.77, 0.38);
    let n = 0;
    const point = new THREE.Object3D();
    for (const angle of [Math.PI - 0.72, Math.PI, Math.PI + 0.72]) {
      const s = rimStation(this.micGrilleGroup, angle, 1.884, 0.1);
      part(s, rounded(0.56, 0.165, 0.052, 0.026), this.cutEdge);
      part(s, rounded(0.516, 0.125, 0.044, 0.022), grille, 0, 0, 0.016);
      s.updateMatrix();
      for (let row = 0; row < 3; row++)
        for (let col = 0; col < 10; col++) {
          point.position.set((col - 4.5) * 0.046 + (row % 2) * 0.012, (row - 1) * 0.032, 0.04);
          point.updateMatrix();
          pores.setMatrixAt(n++, new THREE.Matrix4().multiplyMatrices(s.matrix, point.matrix));
        }
    }
    this.micGrilleGroup.add(pores);

    for (const [angle, w] of [
      [1.25, 0.5],
      [1.7, 0.35],
    ]) {
      const s = rimStation(this.controlsGroup, angle, 1.881, 0.06);
      part(s, rounded(w + 0.06, 0.24, 0.045, 0.022), this.black);
      part(s, rounded(w, 0.17, 0.082, 0.04), this.steel, 0, 0, 0.028);
    }
    const usb = rimStation(this.controlsGroup, 0, 1.81, 0);
    part(usb, rounded(0.8, 0.3, 0.14, 0.066), this.steel);
    part(usb, rounded(0.735, 0.236, 0.097, 0.048), this.black, 0, 0, 0.037);
    part(usb, rounded(0.51, 0.055, 0.045, 0.018), metal('#af896a', 0.68), 0, -0.006, 0.073);
    for (let i = 0; i < 9; i++)
      part(usb, new THREE.BoxGeometry(0.02, 0.019, 0.009), this.gold, (i - 4) * 0.045, 0.009, 0.095);
  }

  private buildCore() {
    const g = this.radioCoreGroup;
    const board = metal('#284c40', 0.36, 0.51);
    part(g, disc(1.54, 0.084), board, 0, 0, -0.03);
    const mask = new THREE.MeshStandardMaterial({ map: this.pcb, metalness: 0.32, roughness: 0.51 });
    part(g, new THREE.CircleGeometry(1.53, 120), mask, 0, 0, 0.014);
    const back = part(g, new THREE.CircleGeometry(1.53, 120), mask, 0, 0, -0.075);
    back.rotation.y = Math.PI;
    const cell = part(g, rounded(1.28, 1.38, 0.285, 0.12), metal('#a6aab4', 0.88, 0.36), -0.42, -0.17, 0.166);
    part(cell, rounded(1.12, 0.98, 0.018, 0.008), metal('#575e68', 0.73, 0.45), 0, -0.06, 0.145);
    const batteryLabel = lettering('Li-ion', 0.7, 0.21, '#f6f4ef');
    batteryLabel.position.set(0, -0.06, 0.158);
    cell.add(batteryLabel);
    const shield = part(g, rounded(0.78, 0.69, 0.19, 0.055), this.steel, 0.54, 0.52, 0.113);
    const chipLabel = lettering('BT 5.4', 0.57, 0.14, '#242a32');
    chipLabel.position.z = 0.097;
    shield.add(chipLabel);
    const spiral: THREE.Vector3[] = [];
    for (let i = 0; i <= 200; i++) {
      const a = (i / 200) * TAU * 5,
        r = 0.378 - (i / 200) * 0.25;
      spiral.push(new THREE.Vector3(0.65 + Math.cos(a) * r, -0.39 + Math.sin(a) * r, 0.069));
    }
    part(g, new THREE.TubeGeometry(new THREE.CatmullRomCurve3(spiral), 220, 0.022, 7, false), this.gold);
    for (let i = 0; i < 22; i++) {
      const a = (i * TAU) / 22;
      const chip = part(
        g,
        rounded(0.092, 0.15, 0.045, 0.012),
        i % 4 ? this.black : this.gold,
        Math.cos(a) * 1.33,
        Math.sin(a) * 1.33,
        0.04,
      );
      chip.rotation.z = a;
    }
    for (const a of [0.26, 2.3, 4.6]) {
      part(g, disc(0.115, 0.034, 32), this.gold, 1.22 * Math.cos(a), 1.22 * Math.sin(a), 0.033);
      part(g, disc(0.067, 0.035, 32), this.black, 1.22 * Math.cos(a), 1.22 * Math.sin(a), 0.036);
    }
    this.layerMark('radio-core', g, 1.538, 0.016);
  }

  private buildBack() {
    const g = this.backMountGroup;
    part(
      g,
      turned([
        [0, -0.432],
        [1.62, -0.432],
        [1.76, -0.411],
        [1.84, -0.344],
        [1.86, -0.29],
        [1.83, -0.258],
        [1.71, -0.258],
        [1.57, -0.32],
        [0, -0.32],
      ]),
      this.housing,
    );
    ring(g, 1.599, 0.015, -0.433, this.black);
    // Inboard gasket, reinforcing ribs and threaded bosses face the electronics.
    ring(g, 1.58, 0.03, -0.31, this.black);
    ring(g, 0.88, 0.02, -0.309, this.housing);
    for (const a of [0.25, 2.34, 4.43]) {
      const x = Math.cos(a),
        y = Math.sin(a);
      const rib = part(g, rounded(0.66, 0.064, 0.055, 0.026), this.housing, x * 1.07, y * 1.07, -0.302);
      rib.rotation.z = a;
      part(g, disc(0.092, 0.09, 32), this.steel, x * 1.39, y * 1.39, -0.278);
      part(g, disc(0.047, 0.012, 24), this.black, x * 1.39, y * 1.39, -0.229);
    }
    for (const x of [-0.91, 0.91]) {
      part(g, rounded(0.165, 1.25, 0.041, 0.019), this.black, x, 0.15, -0.436);
      part(g, rounded(0.051, 0.96, 0.055, 0.024), this.steel, x + Math.sign(x) * 0.048, 0.16, -0.452);
    }
    for (const x of [-0.3, 0, 0.3]) {
      part(g, disc(0.111, 0.033, 40), this.black, x, -1.17, -0.438);
      const crown = turned([[0, -0.486], [0.046, -0.484], [0.072, -0.477],
        [0.08, -0.465], [0.08, -0.441], [0, -0.441]], 48);
      part(g, crown, this.gold, x, -1.17);
    }
    const name = lettering('Insta360', 1.08, 0.23, '#e4e6e9');
    name.rotation.y = Math.PI;
    name.position.set(0, 1.18, -0.435);
    g.add(name);
    const puck = this.magnetGroup;
    part(
      puck,
      turned([
        [0, -0.61],
        [0.6, -0.61],
        [0.72, -0.598],
        [0.784, -0.562],
        [0.796, -0.508],
        [0.77, -0.464],
        [0.72, -0.44],
        [0, -0.44],
      ]),
      this.housing,
    );
    ring(puck, 0.722, 0.012, -0.587, this.steel);
    ring(puck, 0.622, 0.008, -0.607, this.black);
    for (const radius of [0.645, 0.666, 0.687]) {
      const groove = ring(puck, radius, 0.003, -0.607 + (radius - 0.645) * 0.1, this.cutEdge);
      groove.scale.z = 0.55;
    }
    const label = lettering('MIC PRO', 0.88, 0.19, '#d9dfe6');
    label.rotation.y = Math.PI;
    label.position.z = -0.6102;
    puck.add(label);
    this.layerMark('back-mount', g, 1.7, -0.427);
  }

  private layerMark(id: AnatomyLayerId, group: THREE.Group, r: number, z: number) {
    const edge = ring(
      group,
      r,
      0.019,
      z,
      new THREE.MeshBasicMaterial({ color: '#38a8ba', toneMapped: false }),
    );
    edge.visible = false;
    this.layerMarks.set(id, edge);
  }

  setHighlightLayer(layer: AnatomyLayerId) {
    for (const [id, mark] of this.layerMarks) mark.visible = id === layer;
  }

  setExplode(value: number) {
    const t = unit(value);
    this.einkFaceGroup.position.z = 3.85 * t;
    this.bezelGroup.position.z =
      this.micGrilleGroup.position.z =
      this.statusRingGroup.position.z =
      this.controlsGroup.position.z =
        1.26 * t;
    this.radioCoreGroup.position.z = -1.3 * t;
    this.radioCoreGroup.visible = t > 0.012;
    this.backMountGroup.position.z = -3.56 * t;
    this.magnetGroup.position.z = -5.06 * t;
  }

  setLedColor(hex: THREE.ColorRepresentation, intensity = 0.55) {
    this.led.color.set(hex);
    this.led.emissive.set(hex);
    this.ledIntensity = this.led.emissiveIntensity = intensity;
  }

  setSpectraRing(enabled: boolean) {
    this.diode.material = enabled ? this.spectra : this.led;
  }

  /** Four pulses over a normalized locate cycle. A phase of one restores the idle LED. */
  setStrobePhase(t: number) {
    const pulse = t < 1 && t >= 0 ? Math.max(0, Math.sin(unit(t) * TAU * 4)) : 0;
    this.led.emissiveIntensity = this.ledIntensity + pulse * 4;
    this.led.emissive.copy(this.led.color).lerp(this.white, pulse * 0.9);
  }

  dispose() {
    this.screen.dispose();
    this.pcb.dispose();
    this.grain.dispose();
    this.spectra.dispose();
    this.led.dispose();
    this.traverse((obj) => {
      if (obj instanceof THREE.InstancedMesh) obj.dispose();
    });
    finish(this);
  }
}
