import * as T from 'three';
import { disc, lettering, part, rounded, TAU, wire } from '../geometry';
import { opal } from '../StudioEnv';

export type XYZ = [number, number, number];
export const alloy = (color: string, roughness = 0.25) =>
  new T.MeshPhysicalMaterial({
    color,
    metalness: 0.82,
    roughness,
    clearcoat: 0.48,
    clearcoatRoughness: 0.17,
  });
export const enamel = (color: string) =>
  new T.MeshPhysicalMaterial({
    color,
    metalness: 0.23,
    roughness: 0.18,
    clearcoat: 1,
    clearcoatRoughness: 0.09,
  });
export function glass(color: string, thickness = 0.27) {
  const m = opal(color, 0.88);
  m.transmission = 0.78;
  m.thickness = thickness;
  m.attenuationColor.set(color);
  m.attenuationDistance = 1.35;
  return m;
}
export function place(parent: T.Object3D, obj: T.Object3D, pos: XYZ, rot: XYZ = [0, 0, 0], scale = 1) {
  obj.position.set(...pos);
  obj.rotation.set(...rot);
  obj.scale.setScalar(scale);
  parent.add(obj);
  return obj;
}
export function ring(parent: T.Object3D, radius: number, tube: number, mat: T.Material, z = 0) {
  return part(parent, new T.TorusGeometry(radius, tube, 24, 144), mat, 0, 0, z);
}
export function tag(parent: T.Object3D, text: string, w: number, h: number, pos: XYZ, color = '#2d424d') {
  const face = lettering(text, w, h, color, 700);
  face.position.set(...pos);
  parent.add(face);
}
function profile(points: number[][], depth: number, bevel: number) {
  const shape = new T.Shape();
  shape.moveTo(points[0][0], points[0][1]);
  for (const [x, y] of points.slice(1)) shape.lineTo(x, y);
  shape.closePath();
  return new T.ExtrudeGeometry(shape, {
    depth,
    bevelEnabled: true,
    bevelSegments: 5,
    bevelThickness: bevel,
    bevelSize: bevel,
  });
}
export function pairingRing() {
  const g = new T.Group();
  ring(g, 0.84, 0.175, glass('#b1ddff', 0.46));
  ring(g, 0.84, 0.064, enamel('#88c8d4'), -0.046);
  ring(g, 1.025, 0.016, alloy('#bdcbea'));
  ring(g, 0.665, 0.025, enamel('#27dc9d'), 0.018);
  const mark: XYZ[] = [
    [-0.24, -0.28, 0.05],
    [0.23, 0.19, 0.05],
    [0, 0.43, 0.05],
    [0, -0.43, 0.05],
    [0.23, -0.19, 0.05],
    [-0.24, 0.28, 0.05],
  ];
  part(g, wire(mark, 0.049, false, 60), enamel('#268f86'));
  for (let i = 0; i < 3; i++) {
    const a = -0.85 + i * 0.19;
    part(
      g,
      new T.SphereGeometry(0.046, 20, 12),
      enamel('#75efb6'),
      Math.cos(a) * 1.12,
      Math.sin(a) * 1.12,
      0.02,
    );
  }
  return g;
}
export function pigmentFan() {
  const g = new T.Group();
  const colors = ['#242b37', '#fff7ea', '#ffcc18', '#e93a48', '#144ec3', '#13a261'];
  colors.forEach((color, i) => {
    const tile = new T.Group(),
      a = ((141 - i * 20) * Math.PI) / 180;
    place(g, tile, [1.59 * Math.cos(a), 1.33 * Math.sin(a), -0.1 + i * 0.07], [-0.3, 0.12, -0.56 + 0.17 * i]);
    part(tile, rounded(0.62, 0.88, 0.14, 0.065), glass('#dbe9fc'));
    part(tile, rounded(0.51, 0.72, 0.08, 0.04), enamel(color), 0, 0.025, 0.062);
    part(tile, rounded(0.13, 0.025, 0.012, 0.006), alloy('#a9b2c2'), 0, -0.376, 0.075);
  });
  return g;
}
export function encoder() {
  const g = new T.Group(),
    silver = alloy('#9aa7b8');
  part(g, disc(0.475, 0.15), alloy('#485360'));
  part(g, disc(0.4, 0.21), silver, 0, 0, 0.1);
  for (let i = 0; i < 48; i++) {
    const a = (i * TAU) / 48;
    const tooth = part(
      g,
      rounded(0.033, 0.038, 0.17, 0.012),
      silver,
      0.4 * Math.cos(a),
      0.4 * Math.sin(a),
      0.096,
    );
    tooth.rotation.z = a;
  }
  ring(g, 0.35, 0.012, alloy('#e0e4ff'), 0.213);
  part(g, rounded(0.04, 0.16, 0.019, 0.009), enamel('#0f695c'), 0, 0.24, 0.213);
  return g;
}
export function menuShard() {
  const g = new T.Group();
  part(g, rounded(3.2, 0.96, 0.26, 0.128), glass('#d5e5ef'));
  part(g, rounded(3.04, 0.84, 0.045, 0.022), alloy('#bdc8d6', 0.35), 0, 0, -0.085);
  part(g, rounded(1.23, 0.59, 0.075, 0.037), alloy('#303a44'), -0.69, 0, 0.122);
  for (let i = 0; i < 8; i++) {
    const h = 0.1 + 0.3 * Math.sin(((i + 0.4) / 8) * Math.PI);
    part(
      g,
      rounded(0.086, h, 0.041, 0.02),
      enamel(i === 7 ? '#dba74b' : '#27c98a'),
      -1.15 + i * 0.13,
      -0.16 + h / 2,
      0.174,
    );
  }
  const dark = alloy('#34414e');
  for (let i = 0; i < 3; i++) {
    const arc = part(
      g,
      new T.TorusGeometry(0.09 + i * 0.095, 0.027, 8, 64, Math.PI * 0.56),
      dark,
      0.29,
      -0.13,
      0.165,
    );
    arc.rotation.z = Math.PI * 0.22;
  }
  part(g, new T.SphereGeometry(0.04, 16, 12), dark, 0.29, -0.13, 0.165);
  part(g, rounded(0.49, 0.26, 0.08, 0.04), dark, 0.94, 0, 0.13);
  part(g, rounded(0.38, 0.16, 0.025, 0.012), enamel('#5bce9a'), 0.92, 0, 0.18);
  part(g, rounded(0.05, 0.12, 0.035, 0.017), dark, 1.22, 0, 0.155);
  return g;
}
export function terminalKey() {
  const g = new T.Group();
  part(g, rounded(2.07, 1.78, 0.28, 0.13), alloy('#326ad7'), 0, 0, -0.16);
  const body = part(g, rounded(2.0, 1.71, 0.48, 0.18), alloy('#29323c', 0.36));
  part(body, rounded(1.73, 1.43, 0.11, 0.055), alloy('#3d4652', 0.4), 0, 0, 0.216);
  part(
    body,
    profile(
      [
        [-0.42, 0.32],
        [-0.3, 0.43],
        [0.2, 0.04],
        [0.2, -0.07],
        [-0.32, -0.44],
        [-0.43, -0.31],
        [0.0, -0.015],
      ],
      0.033,
      0.022,
    ),
    alloy('#e2edfb'),
    -0.13,
    0,
    0.285,
  );
  part(body, rounded(0.39, 0.093, 0.06, 0.029), enamel('#89b5ff'), 0.43, -0.34, 0.298);
  const rails = new T.Group();
  place(g, rails, [0.6, 0.84, -0.5], [0.25, -0.2, 0.03]);
  for (let i = 0; i < 3; i++) {
    const rail = new T.Group(),
      w = 1.5 + i * 0.25;
    place(rails, rail, [0.15 + i * 0.2, 0.16 + i * 0.25, -i * 0.12]);
    part(rail, rounded(w, 0.112, 0.12, 0.05), glass('#b5d3f8'));
    part(rail, rounded(w * 0.78, 0.028, 0.046, 0.015), alloy('#a7b5c9'), 0, 0, -0.022);
    part(
      rail,
      rounded(0.22, 0.115, 0.14, 0.04),
      enamel(i === 1 ? '#7992c3' : '#4688da'),
      -w * 0.27 + i * 0.21,
      0,
      0.012,
    );
  }
  return g;
}
export function localShield() {
  const g = new T.Group();
  const outline = [
    [-0.83, 0.58],
    [0, 0.84],
    [0.83, 0.58],
    [0.79, -0.15],
    [0.52, -0.58],
    [0, -0.96],
    [-0.52, -0.58],
    [-0.79, -0.15],
  ];
  const shell = part(g, profile(outline, 0.21, 0.095), alloy('#afbdcb', 0.31));
  const inset = part(shell, profile(outline, 0.035, 0.06), enamel('#233d62'), 0, 0, 0.239);
  inset.scale.set(0.83, 0.83, 1);
  const lens = ring(g, 0.374, 0.13, glass('#8ed0ff', 0.33), 0.398);
  ring(g, 0.374, 0.068, enamel('#3375de'), 0.344);
  lens.rotation.x = 0.12;
  part(g, new T.SphereGeometry(0.135, 40, 32), alloy('#a8d5ff'), 0, 0, 0.4);
  return g;
}
export function backupWafers() {
  const g = new T.Group();
  for (let i = 0; i < 3; i++) {
    const wafer = new T.Group();
    place(g, wafer, [(i - 1) * 0.037, (i - 1) * 0.055, i * 0.26], [0, 0, (i - 1) * 0.055]);
    part(wafer, rounded(1.77, 1.55, 0.17, 0.084), glass(i === 1 ? '#b9caed' : '#cadddf'));
    part(wafer, rounded(1.64, 1.42, 0.047, 0.023), alloy(i === 1 ? '#b9b5c4' : '#b4c7cc', 0.35), 0, 0, -0.04);
    for (let j = 0; j < 3; j++)
      part(
        wafer,
        rounded(0.5 - 0.08 * j, 0.027, 0.015, 0.007),
        alloy('#889db1'),
        -0.38,
        0.33 - j * 0.1,
        0.09,
      );
  }
  const pin = alloy('#ce8c3a');
  part(g, disc(0.156, 0.91), pin, 0.4, -0.3, 0.32);
  part(g, disc(0.255, 0.13), pin, 0.4, -0.3, 0.75);
  ring(g, 0.198, 0.014, enamel('#fbe4a6'), 0.827).position.set(0.4, -0.3, 0.827);
  return g;
}
export function diskImage() {
  const g = new T.Group();
  // Annular geometry keeps the disk's spindle bore open through every layer.
  function annulus(r: number, bore: number, depth: number, mat: T.Material, z: number) {
    const s = new T.Shape();
    s.absarc(0, 0, r, 0, TAU, false);
    const hole = new T.Path();
    hole.absarc(0, 0, bore, 0, TAU, true);
    s.holes.push(hole);
    const geom = new T.ExtrudeGeometry(s, {
      depth,
      bevelThickness: 0.025,
      bevelSize: 0.025,
      bevelSegments: 4,
      curveSegments: 84,
    });
    return part(g, geom, mat, 0, 0, z);
  }
  annulus(1.29, 0.265, 0.13, glass('#c4e8ec', 0.6), -0.11);
  const foil = alloy('#aecbd3', 0.24);
  foil.iridescence = 1;
  foil.iridescenceThicknessRange = [140, 550];
  // Thin-film interference changes with azimuth across the reflective disk.
  const spectrum = new T.RingGeometry(0.4, 1.204, 192, 12);
  const vertices = spectrum.attributes.position,
    colors: number[] = [];
  const tint = new T.Color();
  for (let i = 0; i < vertices.count; i++) {
    const x = vertices.getX(i),
      y = vertices.getY(i),
      a = Math.atan2(y, x),
      r = Math.hypot(x, y);
    tint.setHSL(
      0.57 + 0.27 * Math.sin(a * 2.4 + r * 0.65),
      0.38,
      0.71 + 0.1 * Math.cos(a * 4.2),
      T.SRGBColorSpace,
    );
    colors.push(tint.r, tint.g, tint.b);
  }
  spectrum.setAttribute('color', new T.Float32BufferAttribute(colors, 3));
  foil.vertexColors = true;
  foil.color.set('#ffffff');
  foil.metalness = 0.62;
  part(g, spectrum, foil, 0, 0, 0.033);
  annulus(0.465, 0.4, 0.02, alloy('#b3bdc7'), 0.018);
  annulus(0.43, 0.257, 0.1, alloy('#a1afbc'), 0.035);
  ring(g, 1.245, 0.016, alloy('#d8e7ed'), 0.052);
  for (let i = 0; i < 9; i++) ring(g, 0.48 + i * 0.083, 0.005, alloy(i % 2 ? '#afc4d1' : '#9eb9bd'), 0.04);
  tag(g, '.dmg', 0.66, 0.23, [0, -0.67, 0.09], '#3b5662');
  return g;
}
