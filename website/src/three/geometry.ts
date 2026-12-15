import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

export const TAU = Math.PI * 2;
export const unit = (n: number) => THREE.MathUtils.clamp(n, 0, 1);
type Point3 = [number, number, number];

export function part<G extends THREE.BufferGeometry, M extends THREE.Material>(
  parent: THREE.Object3D,
  geometry: G,
  material: M,
  x = 0,
  y = 0,
  z = 0,
) {
  const mesh = new THREE.Mesh(geometry, material);
  mesh.position.set(x, y, z);
  parent.add(mesh);
  return mesh;
}

export function turned(profile: [number, number][], segments = 120) {
  return new THREE.LatheGeometry(
    profile.map(([r, z]) => new THREE.Vector2(r, z)),
    segments,
  ).rotateX(Math.PI / 2);
}

export function disc(radius: number, depth: number, segments = 96) {
  return new THREE.CylinderGeometry(radius, radius, depth, segments).rotateX(Math.PI / 2);
}

export function rounded(w: number, h: number, d: number, r: number) {
  return new RoundedBoxGeometry(w, h, d, 4, r);
}

export function wire(points: Point3[], radius: number, smooth = true, segments = 48) {
  const curve = smooth
    ? new THREE.CatmullRomCurve3(points.map((p) => new THREE.Vector3(...p)))
    : new THREE.CurvePath<THREE.Vector3>();
  if (curve instanceof THREE.CurvePath) {
    for (let i = 1; i < points.length; i++) {
      curve.add(new THREE.LineCurve3(new THREE.Vector3(...points[i - 1]), new THREE.Vector3(...points[i])));
    }
  }
  return new THREE.TubeGeometry(curve, segments, radius, 8, false);
}

export function finish(root: THREE.Object3D) {
  const meshes = new Set<THREE.BufferGeometry>();
  const materials = new Set<THREE.Material>();
  root.traverse((obj) => {
    if (obj instanceof THREE.Mesh) {
      meshes.add(obj.geometry);
      for (const mat of Array.isArray(obj.material) ? obj.material : [obj.material]) materials.add(mat);
    }
  });
  meshes.forEach((g) => g.dispose());
  materials.forEach((m) => m.dispose());
  root.removeFromParent();
}

export function lettering(text: string, w: number, h: number, color: string, weight = 600) {
  const canvas = document.createElement('canvas');
  canvas.width = 768;
  canvas.height = Math.max(48, Math.round((768 * h) / w));
  const ctx = canvas.getContext('2d')!;
  ctx.fillStyle = color;
  ctx.font = weight + ' ' + Math.round(canvas.height * 0.72) + 'px Helvetica, Arial, sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(text, canvas.width / 2, canvas.height * 0.52, canvas.width * 0.96);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  const mat = new THREE.MeshBasicMaterial({
    map: texture,
    transparent: true,
    depthWrite: false,
    toneMapped: false,
  });
  mat.addEventListener('dispose', () => texture.dispose());
  return new THREE.Mesh(new THREE.PlaneGeometry(w, h), mat);
}
