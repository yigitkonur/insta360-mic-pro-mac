import * as THREE from 'three';
import { finish, part, TAU, unit } from './geometry';
import { opal } from './StudioEnv';
import { StageSurface } from './StageSurface';
import type { BackdropHandle, OnboardingStepId } from './types';

const accents: Record<OnboardingStepId, string> = {
  overview: '#c9d9ff',
  audio: '#b5e9ff',
  controls: '#e3cafb',
  eink: '#f2d5e7',
  recordings: '#c5e9de',
  ready: '#d4f0e5',
};
type Knot = [number, number, number];

/** Elliptical sections sweep along a twisted spline, with actual back and edge surfaces for refraction. */
function ribbon(knots: Knot[], width: number, turn: number, offset: number) {
  const path = new THREE.CatmullRomCurve3(knots.map((p) => new THREE.Vector3(...p)));
  const vertices: number[] = [],
    indices: number[] = [],
    section: number[] = [];
  const sections = 128,
    sides = 32;
  for (let i = 0; i <= sections; i++) {
    const t = i / sections,
      p = path.getPointAt(t),
      tangent = path.getTangentAt(t);
    const across = new THREE.Vector3(-tangent.y, tangent.x, 0)
      .normalize()
      .applyAxisAngle(tangent, offset + turn * t + 0.4 * Math.sin(t * TAU));
    const up = new THREE.Vector3().crossVectors(tangent, across).normalize();
    const w = width * (0.82 + 0.18 * Math.sin(t * Math.PI));
    for (let j = 0; j < sides; j++) {
      const a = (TAU * j) / sides;
      const v = p
        .clone()
        .addScaledVector(across, w * Math.cos(a))
        .addScaledVector(up, w * (0.2 * Math.sin(a) + 0.18 * Math.cos(a) ** 2));
      vertices.push(v.x, v.y, v.z);
      section.push(t, Math.cos(a));
      if (i < sections) {
        const b = i * sides + j,
          c = i * sides + ((j + 1) % sides);
        indices.push(b, c, b + sides, c, c + sides, b + sides);
      }
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(vertices, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(section, 2));
  g.setIndex(indices);
  g.computeVertexNormals();
  return g;
}

function cyclorama() {
  return new THREE.ShaderMaterial({
    depthTest: false,
    depthWrite: false,
    uniforms: { accent: { value: new THREE.Color(accents.overview) } },
    vertexShader: 'varying vec2 st; void main(){st=uv;gl_Position=vec4(position.xy,0.9999,1.0);}',
    fragmentShader: `varying vec2 st; uniform vec3 accent;
    void main(){
      vec3 color=mix(vec3(.72,.80,.98),vec3(.68,.61,.96),smoothstep(0.,1.,st.x+.18*st.y));
      color=mix(color,vec3(.33,.67,.98),.78*exp(-4.*distance(st,vec2(.02,.57))));
      color=mix(color,vec3(1.,.78,.64),.82*exp(-3.9*distance(st,vec2(.73,.06))));
      color=mix(color,vec3(1.,.99,1.),.7*exp(-2.8*distance(st,vec2(.42,.57))));
      color=mix(color,accent,.13); gl_FragColor=vec4(color,1.);
      #include <colorspace_fragment>
    }`,
  });
}

export function mountLiquidGlassBackdrop(canvas: HTMLCanvasElement): BackdropHandle {
  const surface = new StageSurface(canvas, true);
  const root = new THREE.Group();
  surface.scene.add(root);
  const ground = cyclorama();
  const wall = part(surface.scene, new THREE.PlaneGeometry(2, 2), ground);
  wall.frustumCulled = false;
  wall.renderOrder = -10;
  const pieces = [
    {
      p: [
        [-8, -5, -0.5],
        [-4.03, -2.8, 0],
        [-4.28, 0.32, 0.55],
        [-5.11, 2.2, 0.5],
        [-7.4, 2.85, -0.1],
      ],
      w: 1.05,
      t: 2.4,
      a: 0.3,
      c: '#b9e6fa',
    },
    {
      p: [
        [-7.8, 3.1, -0.4],
        [-5.8, 3.3, -0.1],
        [-4.52, 4.14, 0.24],
        [-4.91, 5.85, 0],
      ],
      w: 0.83,
      t: 1.2,
      a: -0.6,
      c: '#c8dafa',
    },
    {
      p: [
        [5.1, 5.8, -0.3],
        [4.12, 3.21, 0.22],
        [5.09, 1.5, 0.37],
        [5.56, -0.96, 0.2],
        [4.76, -2.58, 0.65],
        [3.9, -4.9, 0.3],
      ],
      w: 1.18,
      t: 3.5,
      a: -0.5,
      c: '#d4c2fa',
    },
    {
      p: [
        [-2, -5.6, -0.8],
        [0.65, -4.85, -0.4],
        [3.9, -3.85, 0.1],
        [6.34, -2.91, 0.34],
        [7.82, -1.02, 0],
      ],
      w: 0.78,
      t: 2.55,
      a: 0.25,
      c: '#f1d3df',
    },
  ];
  pieces.forEach((d) => {
    const m = opal(d.c, 1.25);
    const compile = m.onBeforeCompile.bind(m);
    m.onBeforeCompile = (shader, renderer) => {
      compile(shader, renderer);
      shader.vertexShader =
        'varying vec2 ribbonSection;\n' +
        shader.vertexShader.replace('#include <uv_vertex>', '#include <uv_vertex>\nribbonSection=uv;');
      shader.fragmentShader =
        'varying vec2 ribbonSection;\n' +
        shader.fragmentShader.replace(
          '#include <opaque_fragment>',
          `
        float edge = abs(ribbonSection.y);
        float fillet = exp(-pow(abs(edge-.949)/.029,2.));
        float glint = exp(-pow(abs(edge-.981)/.010,2.));
        float innerLine = exp(-pow(abs(edge-.908)/.012,2.));
        float reflectivity = .67+.33*cos(7.*ribbonSection.x+2.*ribbonSection.y);
        float sweep = ribbonSection.y - .57*sin(5.5*ribbonSection.x-.8);
        float softbox = exp(-18.*sweep*sweep);
        float strip = (sweep-.33)/.042;
        float shoulder = (sweep+.36)/.28;
        outgoingLight = outgoingLight*(1.-.13*exp(-shoulder*shoulder)) +
          .34*softbox*vec3(.74,.90,1.) + .24*exp(-strip*strip)*vec3(1.,.96,.91);
        outgoingLight *= 1.-reflectivity*(.38*fillet+.14*innerLine);
        outgoingLight += reflectivity*glint*vec3(.83,.93,1.);
        #include <opaque_fragment>`,
        );
    };
    m.roughness = 0.078;
    m.thickness = 0.66;
    m.transmission = 0.88;
    m.side = THREE.FrontSide;
    part(root, ribbon(d.p as Knot[], d.w, d.t, d.a), m);
  });
  let step: OnboardingStepId = 'overview',
    t = 0;
  const tint = new THREE.Color();
  surface.install((dt, snap) => {
    t += dt * 0.045;
    const blend = snap ? 1 : 1 - Math.exp(-dt * 3.5);
    ground.uniforms.accent.value.lerp(tint.set(accents[step]), blend);
    const aspect = surface.aspect;
    surface.frameObject(12, 12 / aspect);
    root.scale.set(1, 1.5 / aspect, 1);
    root.rotation.z = 0.018 * Math.sin(t * TAU);
    root.position.set(0.14 * Math.sin(t * TAU), 0.1 * Math.cos(t * TAU), 0);
    return false;
  });
  return {
    setStep(next) {
      step = next;
      surface.live();
    },
    seekPose(next, localT) {
      step = next;
      t = unit(localT);
      surface.seek();
    },
    dispose() {
      finish(root);
      wall.geometry.dispose();
      ground.dispose();
      surface.dispose();
    },
  };
}
