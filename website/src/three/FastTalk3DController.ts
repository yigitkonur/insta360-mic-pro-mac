import * as THREE from 'three';
import { MicProModel } from './MicProModel';
import { PointerOrbit, StageSurface } from './StageSurface';
import { finish, lettering, part, rounded, TAU, unit, wire } from './geometry';
import { lightProduct } from './StudioEnv';
import type { FastTalkModeId, FastTalkStageHandle } from './types';

export type { FastTalkModeId, FastTalkStageHandle } from './types';

const modes = {
  messages: {
    color: new THREE.Color('#4fd1a5'),
    harmonics: 1.15,
    lines: ['See you soon.', 'On my way.', 'Sent'],
  },
  mail: { color: new THREE.Color('#f59e4c'), harmonics: 1.6, lines: ['Re: Studio', 'Sounds good.', 'Best,'] },
  code: { color: new THREE.Color('#a78bfa'), harmonics: 2.25, lines: ['const mic', '= await', 'listen()'] },
  languages: { color: new THREE.Color('#60a5fa'), harmonics: 1.85, lines: ['Merhaba', 'Bonjour', 'Hello'] },
};

/** A flattened, tapered optical fiber with a twisting elliptical cross-section. */
function harmonicRibbon(layer: number) {
  const spans = 100,
    sides = 6;
  const geometry = new THREE.BufferGeometry();
  const positions = new THREE.BufferAttribute(new Float32Array((spans + 1) * sides * 3), 3);
  positions.setUsage(THREE.DynamicDrawUsage);
  const section = Array.from({ length: sides }, (_, i) => {
    const phi = (i * TAU) / sides;
    return { broad: Math.cos(phi), thin: Math.sin(phi) };
  });
  const indices = [];
  for (let i = 0; i < spans; i++) {
    for (let j = 0; j < sides; j++) {
      const a = i * sides + j,
        b = i * sides + ((j + 1) % sides);
      indices.push(a, b, a + sides, b, b + sides, a + sides);
    }
  }
  geometry.setAttribute('position', positions);
  geometry.setIndex(indices);
  function update(time: number, frequency: number) {
    for (let i = 0; i <= spans; i++) {
      const t = i / spans,
        envelope = Math.sin(Math.PI * t);
      const phase = t * TAU * frequency - time + layer * 1.23;
      const sin = Math.sin(phase),
        cos = Math.cos(phase);
      const x = -2.35 + 3.21 * t;
      const y = 1.13 * (1 - t) + 0.25 * t + envelope * (0.23 + 0.6 * sin);
      const z = 0.12 + envelope * 0.48 * cos;
      for (let j = 0; j < sides; j++) {
        const broad = (0.008 + 0.076 * envelope) * section[j].broad;
        const thin = (0.005 + 0.014 * envelope) * section[j].thin;
        positions.setXYZ(i * sides + j, x, y + broad * cos - thin * sin, z + broad * sin + thin * cos);
      }
    }
    positions.needsUpdate = true;
    geometry.computeVertexNormals();
  }
  return { geometry, update };
}

// Alternating rings cut kite and triangular facets into the crown and pavilion.
function prismGeometry() {
  const rings = [
    [0.018, -1.19, 0],
    [0.4, -0.68, 0.5],
    [0.85, -0.04, 0],
    [0.86, 0.02, 0],
    [0.61, 0.49, 0.5],
    [0.28, 0.81, 0],
    [0.012, 0.82, 0],
  ];
  const vertices = rings.map(([r, y, offset]) =>
    Array.from({ length: 8 }, (_, i) => {
      const angle = ((i + offset) * TAU) / 8;
      return [r * Math.sin(angle), y, r * Math.cos(angle)];
    }),
  );
  const points: number[] = [],
    corners: number[] = [];
  for (let i = 1; i < vertices.length; i++) {
    const lower = vertices[i - 1],
      upper = vertices[i];
    for (let j = 0; j < 8; j++) {
      const k = (j + 1) % 8;
      points.push(...lower[j], ...lower[k], ...upper[j], ...lower[k], ...upper[k], ...upper[j]);
      corners.push(1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 0, 0, 0, 1, 0, 0, 0, 1);
    }
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(points, 3));
  geometry.setAttribute('corner', new THREE.Float32BufferAttribute(corners, 3));
  geometry.computeVertexNormals();
  return geometry;
}

export function mountFastTalkStage(canvas: HTMLCanvasElement): FastTalkStageHandle {
  const stage = new StageSurface(canvas, true);
  lightProduct(stage.scene);
  for (const [color, x, y, z] of [
    ['#f59e4c', -4, 3, 1],
    ['#6fa4ff', 3, 1, -2],
  ] as const) {
    const light = new THREE.DirectionalLight(color, 3.1);
    light.position.set(x, y, z);
    stage.scene.add(light);
  }
  const sculpture = new THREE.Group();
  stage.scene.add(sculpture);
  const mic = new MicProModel();
  mic.screen.setPreset('fasttalk');
  mic.screen.settle();
  mic.scale.setScalar(0.68);
  mic.position.set(-2.5, -0.04, 0);
  mic.rotation.set(0.33, -0.5, -0.19, 'ZXY');
  sculpture.add(mic);

  let mode: FastTalkModeId = 'messages';
  const accent = modes.messages.color.clone();
  const optical = new THREE.MeshPhysicalMaterial({
    color: accent,
    metalness: 0.28,
    roughness: 0.12,
    clearcoat: 1,
    iridescence: 0.55,
    iridescenceThicknessRange: [190, 420],
    side: THREE.DoubleSide,
    emissive: accent,
    emissiveIntensity: 0.13,
  });
  const silver = new THREE.MeshPhysicalMaterial({
    color: '#b5d4ea',
    metalness: 0.83,
    roughness: 0.13,
    iridescence: 0.65,
    clearcoat: 1,
    side: THREE.DoubleSide,
  });
  const ribbons = Array.from({ length: 4 }, (_, i) => {
    const ribbon = harmonicRibbon(i);
    const mesh = part(sculpture, ribbon.geometry, i === 2 ? silver : optical);
    mesh.frustumCulled = false;
    return ribbon;
  });
  const jewel = new THREE.Group();
  jewel.position.set(0.86, 0.23, 0.1);
  sculpture.add(jewel);
  const cut = prismGeometry();

  // Simulate reflected and internally folded studio strips on each cut. The
  // renderer has an alpha backdrop, so a screen-space transmission pass would
  // sample empty pixels at exactly the angle where the pavilion should glow.
  const gemMaterial = new THREE.ShaderMaterial({
    uniforms: { tint: { value: accent.clone() } },
    transparent: true,
    depthWrite: false,
    vertexShader: `
      attribute vec3 corner;
      varying vec3 bary;
      varying vec3 facet;
      varying vec3 local;
      void main(){
        facet = normalize(normalMatrix * normal);
        local = position;
        bary = corner;
        gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.);
      }`,
    fragmentShader: `
      varying vec3 bary;
      varying vec3 facet;
      varying vec3 local;
      uniform vec3 tint;
      void main(){
        vec3 n = normalize(facet);
        vec3 bands = smoothstep(vec3(0.),max(fwidth(bary)*.85,vec3(.0001)),bary);
        float edge = 1.-min(bands.x,min(bands.y,bands.z));
        float folded = fract(local.x*.81 + local.y*1.26 + n.x*.43 + n.y*.38);
        float stripe = exp(-pow(abs(folded-.49)*31.,2.));
        float prism = exp(-pow(abs(folded-.57)*13.,2.));
        float facing = dot(n,normalize(vec3(-.54,.58,.64)));
        float highlight = smoothstep(.38,.94,facing);
        vec3 dark = tint * (.045+.11*max(facing,0.));
        vec3 color = dark + tint*(.06+.36*highlight+.37*prism);
        color += vec3(.64,.94,1.)*stripe*(.19+.72*highlight);
        color += vec3(.44,.22,.58)*prism*max(-n.x,.0)*.64;
        color += (.18+.82*highlight)*edge*mix(tint,vec3(1.),.55);
        gl_FragColor=vec4(color,.56+.24*highlight+.16*edge);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }`,
  });
  const heart = part(jewel, cut, gemMaterial);
  heart.renderOrder = 3;
  // A second offset crystal inside the first makes the far facets and caustic
  // strips visible through its crown, including while it is orbiting.
  const inner = part(jewel, cut, gemMaterial);
  inner.scale.set(0.67, 0.75, 0.67);
  inner.rotation.y = Math.PI / 8;
  inner.renderOrder = 2;
  for (let i = 0; i < 3; i++) {
    const endY = 0.48 - i * 0.38;
    part(
      sculpture,
      wire(
        [
          [1.08, 0.23, 0.05],
          [1.45, 0.22 + 0.05 * (1 - i), 0.05],
          [1.68, endY, 0.04],
          [1.97, endY, 0.02],
        ],
        0.009,
        true,
        32,
      ),
      i === 1 ? silver : optical,
    );
  }
  const bars = new THREE.Group();
  bars.position.set(1.88, 0.41, -0.03);
  bars.rotation.set(-0.06, -0.24, 0.065);
  sculpture.add(bars);
  const frost = new THREE.MeshPhysicalMaterial({
    color: '#aec3cf',
    emissive: accent,
    emissiveIntensity: 0.11,
    metalness: 0.32,
    roughness: 0.24,
    clearcoat: 1,
    transparent: true,
    opacity: 0.36,
    depthWrite: false,
  });
  const edgeGlint = new THREE.MeshBasicMaterial({ color: '#dbfff8', transparent: true, opacity: 0.54 });
  const widths = [1.8, 1.52, 1.13];
  widths.forEach((w, i) => {
    const y = -0.39 * i;
    part(bars, rounded(w, 0.3, 0.095, 0.065), frost, w / 2, y, 0);
    part(bars, rounded(w * 0.79, 0.009, 0.009, 0.004), edgeGlint, w * 0.48, y + 0.138, 0.034);
    part(bars, rounded(0.033, 0.115, 0.02, 0.009), optical, 0.14, y, 0.057);
  });
  const labels = Object.entries(modes).map(([id, data]) => {
    const group = new THREE.Group();
    data.lines.forEach((text, i) => {
      const width = Math.min(widths[i] - 0.46, text.length * 0.095);
      const label = lettering(text, width, 0.19, '#ecf6ff', 600);
      label.position.set(0.28 + width / 2, -0.39 * i, 0.064);
      group.add(label);
    });
    bars.add(group);
    return { id, group };
  });

  let time = 0,
    frequency = modes.messages.harmonics;
  const orbit = new PointerOrbit(canvas, () => stage.live());
  stage.install((dt, snap) => {
    time += dt * 0.66;
    const blend = snap ? 1 : 1 - Math.exp(-dt * 6);
    const target = modes[mode];
    if (snap) {
      accent.copy(target.color);
      frequency = target.harmonics;
    } else {
      accent.lerp(target.color, blend);
      frequency += (target.harmonics - frequency) * blend;
    }
    optical.color.copy(accent);
    optical.emissive.copy(accent);
    gemMaterial.uniforms.tint.value.copy(accent);
    frost.color.copy(accent).lerp(silver.color, 0.55);
    frost.emissive.copy(accent);
    mic.setLedColor(accent, 0.85);
    for (const { id, group } of labels) group.visible = id === mode;
    ribbons.forEach((r) => r.update(time, frequency));
    jewel.rotation.set(0.07 + 0.1 * Math.cos(time), 0.22 + time * 0.16, -0.12);
    const turning = orbit.update(blend);
    sculpture.rotation.set(orbit.pitch, orbit.yaw, 0, 'YXZ');
    stage.frameObject(8.55, 3.85);
    return turning;
  });
  return {
    setMode(id) {
      mode = id;
      stage.live();
    },
    seekPose(id, t, yaw = 0, pitch = 0) {
      mode = id;
      time = unit(t) * TAU;
      orbit.reset(yaw, pitch);
      stage.seek();
    },
    dispose() {
      orbit.dispose();
      mic.dispose();
      finish(sculpture);
      stage.dispose();
    },
  };
}
