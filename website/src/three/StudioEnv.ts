import * as THREE from 'three';

/** A continuous cyclorama and photographic strip lights, baked once per WebGL context. */
export function createStudioEnvironment(renderer: THREE.WebGLRenderer) {
  const room = new THREE.Scene();
  room.background = new THREE.Color('#8c909f');
  const panel = (
    width: number,
    height: number,
    x: number,
    y: number,
    z: number,
    tint: string,
    power: number,
    roll = 0,
  ) => {
    const mesh = new THREE.Mesh(
      new THREE.PlaneGeometry(width, height),
      new THREE.MeshBasicMaterial({
        color: new THREE.Color(tint).multiplyScalar(power),
        side: THREE.DoubleSide,
      }),
    );
    mesh.position.set(x, y, z);
    mesh.lookAt(0, 0, 0);
    mesh.rotateZ(roll);
    room.add(mesh);
  };
  panel(8, 15, -6, 5, 5, '#edfaff', 4.8, -0.38);
  panel(1.25, 15, -4, 3, 7, '#ffffff', 6, -0.38);
  panel(6, 14, 7, 4, -5, '#e5ddff', 4, -0.55);
  panel(15, 3, 1, 7, 1, '#fff5e8', 3);
  panel(9, 5, 3, -6, 0, '#bbd9fa', 1);
  // Black flags give machined edges definition even in the high-key set.
  panel(4, 13, 6, -1, 6, '#242936', 0.32, -0.55);
  panel(9, 4, -1, -4, -5, '#40455c', 0.37);

  panel(2.5, 12, -4.5, -1, -7, '#272c39', 0.46, -0.42);
  panel(1.0, 13, 4.5, -1, 7, '#e4efff', 2.4, -0.52);
  // Narrow grazing strips separate the rear collar and the three grille lips.
  panel(0.72, 9, -7, 2, -3, '#ffd3a4', 4.4, 0.18);
  panel(0.58, 8, 6, -2, 3, '#bddaff', 4.1, -0.24);
  const generator = new THREE.PMREMGenerator(renderer);
  const target = generator.fromScene(room, 0.035, 0.1, 40, { size: 128 });
  for (const child of room.children) {
    if (child instanceof THREE.Mesh) {
      child.geometry.dispose();
      child.material.dispose();
    }
  }
  generator.dispose();
  return target;
}

export function lightProduct(scene: THREE.Scene) {
  scene.add(new THREE.HemisphereLight('#e9f4ff', '#b8a8aa', 0.78));
  const key = new THREE.DirectionalLight('#fffbef', 2.25);
  key.position.set(-3, 6, 5);
  const rim = new THREE.DirectionalLight('#c6dcff', 1.85);
  rim.position.set(4, 2, -4);
  scene.add(key, rim);
}

export function crystal(color: THREE.ColorRepresentation = '#fcfbff') {
  return new THREE.MeshPhysicalMaterial({
    color,
    metalness: 0.04,
    roughness: 0.095,
    transmission: 0.92,
    thickness: 0.5,
    ior: 1.45,
    iridescence: 1,
    iridescenceIOR: 1.32,
    iridescenceThicknessRange: [190, 495],
    clearcoat: 1,
    clearcoatRoughness: 0.055,
    dispersion: 0.13,
    envMapIntensity: 1.25,
  });
}

/** Thin-film edge glints supplement the PMREM where a transparent canvas has no scenery to refract. */
export function opal(color: THREE.ColorRepresentation, strength = 0.4) {
  const material = crystal(color);
  material.onBeforeCompile = (shader) => {
    shader.uniforms.filmStrength = { value: strength };
    shader.fragmentShader = 'uniform float filmStrength;\n' + shader.fragmentShader;
    shader.fragmentShader = shader.fragmentShader.replace(
      '#include <opaque_fragment>',
      `
      float grazing = 1.0 - clamp(dot(normal, normalize(vViewPosition)), 0.0, 1.0);
      float band = pow(grazing, 1.55);
      vec3 film = 0.55 + 0.45*cos(6.28318*(vec3(0.08,0.71,0.43) + normal.y*.40 + normal.x*.22 + grazing*1.35));
      outgoingLight = mix(outgoingLight, outgoingLight*(.22+1.45*film)+.18*film, band*filmStrength);
      #include <opaque_fragment>`,
    );
  };
  return material;
}
