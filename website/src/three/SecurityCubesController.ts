import * as THREE from 'three';
import { PointerOrbit, StageSurface, contactShadow } from './StageSurface';
import { disc, finish, part, rounded, TAU, unit, wire } from './geometry';
import { lightProduct } from './StudioEnv';
import type { SecurityCubesHandle } from './types';

export type { SecurityCubesHandle } from './types';

type Focus = 0 | 1 | 2;

const colors = ['#16834b', '#2d5de3', '#c98b2e'].map((color) => new THREE.Color(color));

// Continuous square passage through a clipped, chamfered billet. The separate inner
// wall can carry an anodized coating without a decal floating over its opening.
function squarePassage(outer: number, inner: number, depth: number, bevel: number) {
  function contour(path: THREE.Path, radius: number, clip: number, reverse: boolean) {
    const r = radius,
      c = r - clip;
    const points = [
      [-c, -r],
      [c, -r],
      [r, -c],
      [r, c],
      [c, r],
      [-c, r],
      [-r, c],
      [-r, -c],
    ];
    if (reverse) points.reverse();
    path.moveTo(points[0][0], points[0][1]);
    points.slice(1).forEach(([x, y]) => path.lineTo(x, y));
    path.closePath();
  }
  const shape = new THREE.Shape();
  contour(shape, outer, outer * 0.13, false);
  const hole = new THREE.Path();
  contour(hole, inner, inner * 0.23, true);
  shape.holes.push(hole);
  return new THREE.ExtrudeGeometry(shape, {
    depth,
    bevelEnabled: true,
    bevelThickness: bevel,
    bevelSize: bevel,
    bevelSegments: 3,
    curveSegments: 4,
  }).translate(0, 0, -depth / 2);
}

function makeCube(group: THREE.Group, index: number) {
  const cube = new THREE.Group();
  group.add(cube);
  const ceramic = new THREE.MeshPhysicalMaterial({
    color: '#e0e6e7',
    roughness: 0.24,
    metalness: 0.42,
    clearcoat: 1,
    clearcoatRoughness: 0.13,
    iridescence: 0.24,
    iridescenceThicknessRange: [140, 360],
  });
  // A fine brushed finish follows the milled stock, even as the cube turns.
  ceramic.onBeforeCompile = (shader) => {
    shader.vertexShader = 'varying vec3 millPosition;\n' + shader.vertexShader;
    shader.vertexShader = shader.vertexShader.replace(
      '#include <begin_vertex>',
      '#include <begin_vertex>\n millPosition = position;',
    );
    shader.fragmentShader = 'varying vec3 millPosition;\n' + shader.fragmentShader;
    shader.fragmentShader = shader.fragmentShader.replace(
      '#include <roughnessmap_fragment>',
      `
      #include <roughnessmap_fragment>
      float grain = sin(millPosition.y*460.+1.8*sin(millPosition.x*5.));
      roughnessFactor += .05 * grain / (1.+fwidth(millPosition.y)*240.);
    `,
    );
  };
  const glass = new THREE.MeshPhysicalMaterial({
    color: '#dceef3',
    metalness: 0.16,
    roughness: 0.15,
    clearcoat: 1,
    iridescence: 0.55,
    transparent: true,
    opacity: 0.62,
    depthWrite: false,
  });
  const inlay = new THREE.MeshStandardMaterial({ color: colors[index], roughness: 0.25, metalness: 0.66 });
  const pane = new THREE.MeshPhysicalMaterial({
    color: '#9db9c4',
    metalness: 0.22,
    roughness: 0.17,
    clearcoat: 1,
    transparent: true,
    opacity: 0.22,
    depthWrite: false,
    iridescence: 0.45,
  });
  const bolt = new THREE.MeshStandardMaterial({ color: '#737f86', metalness: 0.9, roughness: 0.2 });
  const pin = disc(0.022, 0.009, 12);
  const lens = rounded(0.99, 0.99, 0.032, 0.015);
  const plate = squarePassage(0.715, 0.51, 0.125, 0.039);
  const innerRing = squarePassage(0.542, 0.466, 0.088, 0.012);
  const facing = squarePassage(0.69, 0.552, 0.025, 0.012);
  // Six apertures, with glass faceplates slightly proud of the metal shoulders.
  for (let face = 0; face < 6; face++) {
    const mount = new THREE.Group();
    if (face < 4) mount.rotation.y = (face * Math.PI) / 2;
    else mount.rotation.x = face === 4 ? Math.PI / 2 : -Math.PI / 2;
    cube.add(mount);
    part(mount, plate, ceramic, 0, 0, 0.64);
    part(mount, innerRing, inlay, 0, 0, 0.58);
    const window = part(mount, facing, glass, 0, 0, 0.739);
    window.renderOrder = 1;
    if (face === 2 || face === 4) part(mount, lens, pane, 0, 0, 0.625);
    if (face === 0 || face === 1) {
      for (const x of [-0.61, 0.61]) for (const y of [-0.61, 0.61]) part(mount, pin, bolt, x, y, 0.765);
    }
  }
  return { cube, ceramic, inlay, glass, strength: 0 };
}

function suspendedShield(group: THREE.Group) {
  const shield = new THREE.Group();
  group.add(shield);
  const shape = new THREE.Shape();
  shape.moveTo(0, 0.54);
  shape.bezierCurveTo(0.13, 0.45, 0.39, 0.41, 0.46, 0.41);
  shape.lineTo(0.45, 0.06);
  shape.bezierCurveTo(0.44, -0.19, 0.29, -0.38, 0, -0.54);
  shape.bezierCurveTo(-0.29, -0.38, -0.44, -0.19, -0.45, 0.06);
  shape.lineTo(-0.46, 0.41);
  shape.bezierCurveTo(-0.39, 0.41, -0.13, 0.45, 0, 0.54);
  const shape3d = new THREE.ExtrudeGeometry(shape, {
    depth: 0.1,
    bevelThickness: 0.052,
    bevelSize: 0.046,
    bevelSegments: 4,
  });
  const steel = new THREE.MeshPhysicalMaterial({
    color: '#b7cbd0',
    metalness: 0.93,
    roughness: 0.19,
    clearcoat: 1,
  });
  const emerald = new THREE.MeshPhysicalMaterial({
    color: '#08604c',
    metalness: 0.49,
    roughness: 0.18,
    emissive: '#00a860',
    emissiveIntensity: 0.17,
    clearcoat: 1,
    iridescence: 0.6,
    iridescenceThicknessRange: [120, 360],
  });
  emerald.onBeforeCompile = (shader) => {
    shader.vertexShader = 'varying vec2 enamelUV;\n' + shader.vertexShader;
    shader.vertexShader = shader.vertexShader.replace(
      '#include <begin_vertex>',
      '#include <begin_vertex>\n enamelUV = position.xy;',
    );
    shader.fragmentShader = 'varying vec2 enamelUV;\n' + shader.fragmentShader;
    shader.fragmentShader = shader.fragmentShader.replace(
      '#include <color_fragment>',
      `
      #include <color_fragment>
      float stripe = enamelUV.y - enamelUV.x*.75;
      diffuseColor.rgb *= .68 + .61*smoothstep(-.07,.34,stripe);
      diffuseColor.rgb += vec3(.004,.038,.11) * (1.-smoothstep(-.3,.23,stripe));
    `,
    );
  };
  part(shield, shape3d, steel);
  const chip = part(shield, shape3d, emerald, 0, 0, 0.1);
  chip.scale.set(0.83, 0.84, 0.65);
  part(
    shield,
    wire(
      [
        [-0.19, 0.03, 0.22],
        [-0.062, -0.11, 0.22],
        [0.21, 0.18, 0.22],
      ],
      0.032,
      false,
      10,
    ),
    new THREE.MeshStandardMaterial({
      color: '#e7fff9',
      emissive: '#95edd3',
      emissiveIntensity: 0.42,
      metalness: 0.5,
      roughness: 0.19,
    }),
  );
  return shield;
}

export function mountSecurityCubes(canvas: HTMLCanvasElement): SecurityCubesHandle {
  const stage = new StageSurface(canvas, true);
  lightProduct(stage.scene);
  stage.renderer.toneMappingExposure = 0.96;
  const sculpture = new THREE.Group();
  const shadow = contactShadow(6.7, 0.79, 0.59);
  shadow.position.set(0, -1.76, -3);
  stage.scene.add(sculpture, shadow);
  const shield = suspendedShield(sculpture);
  const cubes = [0, 1, 2].map((i) => makeCube(sculpture, i));
  const positions = [
    [-1.5, -0.3, 0.03],
    [0.03, 0.93, -0.48],
    [1.51, -0.3, -0.06],
  ];
  const angles = [
    [0.37, -0.59, -0.13],
    [0.34, -0.58, 0.04],
    [0.39, -0.59, 0.2],
  ];
  const steel = new THREE.Color('#a9b5b8'),
    neutral = new THREE.Color('#819294');
  const orbit = new PointerOrbit(canvas, () => stage.live());
  let focus: Focus = 0,
    time = 0;
  stage.install((dt, snap) => {
    time += dt * 0.43;
    const blend = snap ? 1 : 1 - Math.exp(-dt * 6);
    cubes.forEach(({ cube, ceramic, inlay, glass }, i) => {
      const target = Number(i === focus);
      const strength = (cubes[i].strength = snap
        ? target
        : THREE.MathUtils.lerp(cubes[i].strength, target, blend));
      const [x, y, z] = positions[i],
        [pitch, yaw, roll] = angles[i];
      cube.position.set(x, y + 0.17 * strength + 0.045 * Math.sin(time + i * 2), z);
      cube.rotation.set(
        pitch + 0.07 * Math.cos(time + i),
        yaw + 0.21 * Math.sin(time * 0.7 + i),
        roll + 0.075 * Math.sin(time * 0.86 + i * 2),
        'YXZ',
      );
      ceramic.color.copy(steel).lerp(colors[i], 0.04 + 0.23 * strength);
      inlay.color.copy(neutral).lerp(colors[i], 0.47 + 0.53 * strength);
      glass.color.copy(steel).lerp(colors[i], 0.15 + 0.51 * strength);
    });
    shield.position.set(0.03, -0.5 + 0.055 * Math.sin(time + 0.4), 0.59);
    shield.rotation.set(0.05, -0.38 + 0.1 * Math.sin(time * 0.85), -0.045);
    const turning = orbit.update(blend);
    sculpture.rotation.set(orbit.pitch, orbit.yaw, 0, 'YXZ');
    stage.frameObject(6.65, 4.8);
    return turning;
  });
  return {
    setFocus(index) {
      focus = index;
      stage.live();
    },
    seekPose(index, t, yaw = 0, pitch = 0) {
      focus = index;
      time = unit(t) * TAU;
      orbit.reset(yaw, pitch);
      stage.seek();
    },
    dispose() {
      orbit.dispose();
      finish(sculpture);
      finish(shadow);
      stage.dispose();
    },
  };
}
