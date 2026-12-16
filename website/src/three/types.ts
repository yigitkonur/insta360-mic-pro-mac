export type OnboardingStepId =
  | 'overview'
  | 'audio'
  | 'controls'
  | 'eink'
  | 'recordings';

export type EInkPresetId =
  | 'cyberpunk-cat'
  | 'retro-mic'
  | 'zeo-shield'
  | 'on-air'
  | 'fasttalk';

export type DspPresetId = 'studio' | 'noisy' | 'podcast';

export type AudioCompareMode = 'lc3-48k' | 'hfp-16k';

export type AnatomyLayerId =
  | 'all'
  | 'eink-face'
  | 'bezel-array'
  | 'radio-core'
  | 'back-mount';

export interface OnboardingStageOptions {
  initialStep?: OnboardingStepId;
  onUserOrbit?: () => void;
  onSelectDspPreset?: (preset: DspPresetId) => void;
}

export interface OnboardingStageHandle {
  setStep(step: OnboardingStepId): void;
  setEInkPreset(preset: EInkPresetId, customLabel?: string): void;
  setDspPreset(preset: DspPresetId): void;
  setAudioMode(mode: AudioCompareMode): void;
  triggerLedStrobe(): void;
  /** Replay the 900 ms packet highlight on the recordings step. */
  triggerFilePulse(): void;
  /** Deterministic pose setter (0..1) for video-maker style frame seek verification */
  seekPose(step: OnboardingStepId, localT: number, orbitYaw?: number, orbitPitch?: number): void;
  dispose(): void;
}

export interface ExplodedAnatomyHandle {
  setProgress(t: number): void;
  setHighlightLayer(layer: AnatomyLayerId): void;
  /** Absolute angles in radians. Use 0 for front, about -1.1 for the separated stack, and π for rear. */
  setViewAngle(yaw: number, pitch?: number): void;
  /** Reset back to scroll/progress-driven gallery angle seamlessly. */
  clearViewAngle?(): void;
  seekPose(progress: number, yaw?: number): void;
  dispose(): void;
}

export interface BackdropHandle {
  setStep(step: OnboardingStepId): void;
  seekPose(step: OnboardingStepId, localT: number): void;
  dispose(): void;
}

export type FastTalkModeId = 'messages' | 'mail' | 'code' | 'languages';

export interface FastTalkStageHandle {
  setMode(mode: FastTalkModeId): void;
  seekPose(mode: FastTalkModeId, localT: number, orbitYaw?: number, orbitPitch?: number): void;
  dispose(): void;
}

export interface SecurityCubesHandle {
  setFocus(index: 0 | 1 | 2): void;
  seekPose(focus: 0 | 1 | 2, localT: number, orbitYaw?: number, orbitPitch?: number): void;
  dispose(): void;
}
