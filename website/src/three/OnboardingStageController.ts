import * as THREE from 'three';
import { MicProModel } from './MicProModel';
import {
  BluetoothPacketRings,
  ControlDockArtifact,
  CrystalCheckArtifact,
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
  overview: { x: 0, y: 0.12, size: 1.09, yaw: -0.52, pitch: 0.3, roll: 0.15, explode: 0, led: '#27bb77' },
  audio: { x: -1.16, y: 0.15, size: 0.72, yaw: -0.56, pitch: 0.14, roll: 0.06, explode: 0, led: '#328af4' },
  controls: { x: -0.51, y: 0.6, size: 0.8, yaw: -0.48, pitch: 0.17, roll: 0.12, explode: 0, led: '#3de5a8' },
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
  ready: { x: -0.91, y: 0.4, size: 0.77, yaw: -0.48, pitch: 0.17, roll: 0.08, explode: 0, led: '#43c98c' },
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
    packets = new BluetoothPacketRings(),
    check = new CrystalCheckArtifact();
  const shadow = contactShadow(4.2, 0.52, 0.3);
  const artifacts = { audio: beam, controls: dock, recordings: packets, ready: check };
  for (const shape of Object.values(artifacts)) shape.visible = false;
  surface.scene.add(shadow, mic, ...Object.values(artifacts));
  const orbit = new PointerOrbit(canvas, () => surface.live(), options.onUserOrbit);
  mic.rotation.order = 'YXZ';
  let step = options.initialStep ?? 'overview',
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
    mic.screen.setPreset(step === 'overview' ? 'cyberpunk-cat' : preset, step === 'overview' ? '' : label);
  const live = () => {
    frameSeek = false;
    surface.live();
  };

  surface.install((dt, snap) => {
    const shot = shots[step],
      blend = snap ? 1 : animationBlend(dt, 7.6);
    for (const key of keys) state[key] = THREE.MathUtils.lerp(state[key], shot[key], blend);
    led.lerp(targetLed.set(shot.led), blend);
    const breathe = step === 'eink' ? 0 : Math.sin(time * TAU);
    time = (time + dt / 8) % 1;
    orbit.update(snap ? 1 : animationBlend(dt, 12));
    surface.frameObject(step === 'audio' ? 5.87 : 5.05, 4.96);
    mic.position.set(state.x, state.y + breathe * 0.055, 0);
    mic.scale.setScalar(state.size);
    mic.rotation.set(
      THREE.MathUtils.clamp(state.pitch + orbit.pitch, -1.3, 1.3),
      state.yaw + orbit.yaw,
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
    if (check.visible) {
      check.position.set(1.0, -0.53, 1.45);
      check.scale.setScalar(1.08);
      check.rotation.set(0.06, -0.13, 0.05 + 0.025 * breathe);
    }
    return false;
  });

  return {
    setStep(next) {
      if (step !== next) {
        cancelPulse();
        step = next;
        time = 0;
        orbit.reset();
        screenForStep();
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
      orbit.dispose();
      mic.dispose();
      for (const node of Object.values(artifacts)) node.dispose();
      finish(shadow);
      surface.dispose();
    },
  };
}
