export type OnboardingStepId =
  | 'overview'
  | 'audio'
  | 'controls'
  | 'eink'
  | 'recordings'
  | 'ready';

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
}

export interface OnboardingStageHandle {
  setStep(step: OnboardingStepId): void;
  setEInkPreset(preset: EInkPresetId, customLabel?: string): void;
  setDspPreset(preset: DspPresetId): void;
  setAudioMode(mode: AudioCompareMode): void;
  triggerLedStrobe(): void;
  /** Deterministic pose setter (0..1) for video-maker style frame seek verification */
  seekPose(step: OnboardingStepId, localT: number, orbitYaw?: number, orbitPitch?: number): void;
  dispose(): void;
}

export interface ExplodedAnatomyHandle {
  setProgress(t: number): void;
  setHighlightLayer(layer: AnatomyLayerId): void;
  seekPose(progress: number, yaw?: number): void;
  dispose(): void;
}

export interface BackdropHandle {
  setStep(step: OnboardingStepId): void;
  seekPose(step: OnboardingStepId, localT: number): void;
  dispose(): void;
}
