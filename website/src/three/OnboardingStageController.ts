import * as THREE from 'three';
import { MicProModel } from './MicProModel';
import {
  BluetoothPacketRings,
  ControlDockArtifact,
  LC3WaveBeam,
  animationBlend,
} from './StageArtifacts';
import { contactShadow, PointerOrbit, StageSurface } from './StageSurface';
import { lightProduct } from './StudioEnv';
import { finish, TAU, unit } from './geometry';
import type {
  AudioCompareMode,
  DspPresetId,
  EInkPresetId,
  OnboardingStageHandle,
  OnboardingStageOptions,
  OnboardingStepId,
} from './types';

interface Shot {
  x: number;
  y: number;
  size: number;
  yaw: number;
  pitch: number;
  roll: number;
  explode: number;
  led: string;
}

const shots: Record<OnboardingStepId, Shot> = {
  overview: { x: 0, y: 0.1, size: 1.1, yaw: -0.42, pitch: 0.26, roll: 0.12, explode: 0, led: '#27bb77' },
  audio: { x: -1.16, y: 0.15, size: 0.72, yaw: -0.56, pitch: 0.14, roll: 0.06, explode: 0, led: '#328af4' },
  controls: { x: -0.46, y: 0.62, size: 0.8, yaw: -0.42, pitch: 0.18, roll: 0.11, explode: 0, led: '#3de5a8' },
  eink: { x: 0, y: 0.1, size: 1.15, yaw: 0, pitch: 0, roll: 0, explode: 0, led: '#99d9e7' },
  recordings: {
    x: -0.38,
    y: 0.07,
    size: 0.82,
    yaw: 0.91,
    pitch: 0.28,
    roll: -0.16,
    explode: 0.35,
    led: '#e74454',
  },
};

export function mountOnboardingStage(
  canvas: HTMLCanvasElement,
  options: OnboardingStageOptions = {},
): OnboardingStageHandle {
  const surface = new StageSurface(canvas, true);
  lightProduct(surface.scene);
  const mic = new MicProModel(surface.invalidate);
  const beam = new LC3WaveBeam(),
    dock = new ControlDockArtifact(),
    packets = new BluetoothPacketRings();
  const shadow = contactShadow(4.2, 0.52, 0.3);
  const artifacts = { audio: beam, controls: dock, recordings: packets };
  for (const shape of Object.values(artifacts)) shape.visible = false;
  surface.scene.add(shadow, mic, ...Object.values(artifacts));

  let userHasDragged = false;
  const orbit = new PointerOrbit(canvas, () => surface.live(), () => {
    userHasDragged = true;
    options.onUserOrbit?.();
  });

  // 3D click & hover raycasting for interactive Equalizer Bars in the Controls step
  const raycaster = new THREE.Raycaster();
  const pointerNdc = new THREE.Vector2();
  let downX = 0;
  let downY = 0;
  let downActive = false;
  const pickPreset = (clientX: number, clientY: number): DspPresetId | null => {
    if (step !== 'controls' || !dock.visible) return null;
    const rect = canvas.getBoundingClientRect();
    if (!rect.width || !rect.height) return null;
    pointerNdc.x = ((clientX - rect.left) / rect.width) * 2 - 1;
    pointerNdc.y = -((clientY - rect.top) / rect.height) * 2 + 1;
    raycaster.setFromCamera(pointerNdc, surface.camera);
    const hits = raycaster.intersectObjects(dock.interactiveObjects, false);
    const hit = hits[0]?.object;
    return (hit?.userData?.dspPreset as DspPresetId | undefined) ?? null;
  };
  const onPointerDown = (e: PointerEvent) => {
    downX = e.clientX;
    downY = e.clientY;
    downActive = true;
  };
  const onPointerUp = (e: PointerEvent) => {
    if (!downActive) return;
    downActive = false;
    if (Math.hypot(e.clientX - downX, e.clientY - downY) >= 6) return;
    const hitPreset = pickPreset(e.clientX, e.clientY);
    if (hitPreset) {
      dsp = hitPreset;
      options.onSelectDspPreset?.(hitPreset);
      surface.live();
    }
  };
  const onPointerMove = (e: PointerEvent) => {
    const hovered = pickPreset(e.clientX, e.clientY);
    canvas.style.cursor = hovered ? 'pointer' : '';
  };
  canvas.addEventListener('pointerdown', onPointerDown);
  canvas.addEventListener('pointerup', onPointerUp);
  canvas.addEventListener('pointermove', onPointerMove);

  mic.rotation.order = 'YXZ';
  const motionQuery = matchMedia('(prefers-reduced-motion: reduce)');
  let step: OnboardingStepId = options.initialStep ?? 'overview',
    time = 0,
    strobe = 1,
    frameSeek = false;
  let pulseStarted = -Infinity;
  let pulseTimer: number | undefined;
  const pulseDuration = 900;
  const cancelPulse = () => {
    window.clearTimeout(pulseTimer);
    pulseStarted = -Infinity;
  };
  let dsp: DspPresetId = 'studio',
    audio: AudioCompareMode = 'lc3-48k',
    preset: EInkPresetId = 'cyberpunk-cat',
    label = '';
  const state = { ...shots[step] },
    led = new THREE.Color(state.led),
    targetLed = new THREE.Color(),
    packetAccent = new THREE.Color('#4fffc1');
  const keys = ['x', 'y', 'size', 'yaw', 'pitch', 'roll', 'explode'] as const;
  const screenForStep = () =>
    mic.screen.setPreset(
      step === 'eink' ? preset : 'cyberpunk-cat',
      step === 'eink' ? label : '',
    );
  const live = () => {
    frameSeek = false;
    surface.live();
  };

  surface.install((dt, snap) => {
    const shot = shots[step],
      blend = snap ? 1 : animationBlend(dt, 7.6);
    for (const key of keys) state[key] = THREE.MathUtils.lerp(state[key], shot[key], blend);
    led.lerp(targetLed.set(shot.led), blend);
    const canAnimate = !snap && !motionQuery.matches;
    const breathe = step === 'eink' || !canAnimate ? 0 : Math.sin(time * TAU);
    // Subtle idle turn so users immediately see the mic's machined body depth on Overview & Controls
    const swayGate = canAnimate && !userHasDragged && (step === 'overview' || step === 'controls') ? 1 : 0;
    const swayYaw = swayGate * Math.sin(time * TAU) * (step === 'overview' ? 0.24 : 0.18);
    const swayPitch = swayGate * Math.cos(time * TAU) * 0.04;
    time = (time + dt / 8) % 1;
    orbit.update(snap ? 1 : animationBlend(dt, 12));
    surface.frameObject(step === 'audio' ? 5.87 : 5.05, 4.96);
    mic.position.set(state.x, state.y + breathe * 0.055, 0);
    mic.scale.setScalar(state.size);
    mic.rotation.set(
      THREE.MathUtils.clamp(state.pitch + swayPitch + orbit.pitch, -1.3, 1.3),
      state.yaw + swayYaw + orbit.yaw,
      state.roll + breathe * 0.019,
      'YXZ',
    );
    mic.setExplode(state.explode);
    const filePulse = unit((performance.now() - pulseStarted) / pulseDuration);
    const packetLight = (1 - THREE.MathUtils.smoothstep(filePulse, 0.22, 1)) * 0.7;
    mic.setLedColor(targetLed.copy(led).lerp(packetAccent, packetLight), 0.4 + packetLight);
    strobe = Math.min(1, strobe + dt / 0.86);
    if (snap) strobe = 1;
    mic.setSpectraRing(step === 'eink' && strobe === 1);
    mic.setStrobePhase(strobe);
    if (snap && !frameSeek) mic.screen.settle();
    else mic.screen.update(dt);
    shadow.position.set(state.x * 0.65, -2.12, -3.4);
    for (const [id, node] of Object.entries(artifacts)) node.visible = step === id;
    if (beam.visible) {
      beam.position.set(-0.05, -0.12, 0.05);
      beam.rotation.z = -0.045;
      beam.pose(time, audio);
    }
    if (dock.visible) {
      dock.setPreset(dsp, blend);
      dock.position.set(0.67, -1.45, 0.98);
      dock.rotation.set(0.45, -0.53, 0.14, 'YXZ');
    }
    if (packets.visible) {
      packets.position.set(1.05, 0.05, 1.05);
      packets.scale.setScalar(0.9);
      packets.rotation.z = 0.21;
      packets.pose(time, filePulse);
    }
    return false;
  });

  return {
    setStep(next) {
      if (step !== next) {
        cancelPulse();
        step = next;
        time = 0;
        userHasDragged = false;
        canvas.style.cursor = '';
        orbit.reset();
        screenForStep();
        if (next === 'recordings') {
          pulseStarted = performance.now();
          pulseTimer = window.setTimeout(() => {
            pulseStarted = -Infinity;
            surface.invalidate();
          }, pulseDuration);
        }
      }
      live();
    },
    setEInkPreset(next, customLabel = '') {
      preset = next;
      label = customLabel;
      screenForStep();
      live();
    },
    setDspPreset(next) {
      dsp = next;
      live();
    },
    setAudioMode(next) {
      audio = next;
      live();
    },
    triggerLedStrobe() {
      strobe = 0;
      live();
    },
    triggerFilePulse() {
      if (step !== 'recordings') return;
      cancelPulse();
      pulseStarted = performance.now();
      pulseTimer = window.setTimeout(() => {
        pulseStarted = -Infinity;
        surface.invalidate();
      }, pulseDuration);
      live();
    },
    seekPose(next, localT, yaw = 0, pitch = 0) {
      cancelPulse();
      step = next;
      time = unit(localT);
      strobe = 1;
      frameSeek = true;
      screenForStep();
      mic.screen.settle();
      orbit.reset(yaw, pitch);
      surface.seek();
    },
    dispose() {
      cancelPulse();
      canvas.removeEventListener('pointerdown', onPointerDown);
      canvas.removeEventListener('pointerup', onPointerUp);
      canvas.removeEventListener('pointermove', onPointerMove);
      orbit.dispose();
      mic.dispose();
      for (const node of Object.values(artifacts)) node.dispose();
      finish(shadow);
      surface.dispose();
    },
  };
}
