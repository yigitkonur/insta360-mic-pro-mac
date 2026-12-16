import { MicProModel } from './MicProModel';
import { animationBlend } from './StageArtifacts';
import { contactShadow, PointerOrbit, StageSurface } from './StageSurface';
import { finish, unit } from './geometry';
import { lightProduct } from './StudioEnv';
import type { ExplodedAnatomyHandle } from './types';

export function mountExplodedAnatomy(canvas: HTMLCanvasElement): ExplodedAnatomyHandle {
  const surface = new StageSurface(canvas, false);
  lightProduct(surface.scene);
  const mic = new MicProModel(surface.invalidate);
  const shadow = contactShadow(8.1, 0.75, 0.26);
  surface.scene.add(mic, shadow);
  const orbit = new PointerOrbit(canvas, () => surface.live());
  let customView = false;
  let progress = 0,
    target = 0;
  const galleryYaw = () => -0.53 - progress * 0.66;
  surface.install((dt, snap) => {
    const blend = snap ? 1 : animationBlend(dt, 10);
    progress += (target - progress) * blend;
    const turning = orbit.update(blend);
    const angle = (customView ? 0 : galleryYaw()) + orbit.yaw;
    // Angle the stack across the gallery, keeping the electronics visible in the gaps.
    mic.rotation.set((customView ? 0 : 0.23) + orbit.pitch, angle, 0.08, 'ZXY');
    mic.position.set(-0.34 * progress, 0, 0);
    mic.setExplode(progress);
    shadow.position.set(0, -2.13, -5);
    shadow.scale.x = 0.47 + 0.52 * progress;
    surface.frameObject(4.9 + 6.55 * progress, 4.96);
    return turning || Math.abs(target - progress) > 0.0001;
  });
  return {
    setProgress(t) {
      target = unit(t);
      surface.live();
    },
    setHighlightLayer(layer) {
      mic.setHighlightLayer(layer);
      surface.invalidate();
    },
    setViewAngle(yaw, pitch = 0.23) {
      if (!customView) orbit.reset(galleryYaw() + orbit.yaw, 0.23 + orbit.pitch);
      customView = true;
      orbit.aim(yaw, pitch);
      surface.live();
    },
    clearViewAngle() {
      customView = false;
      orbit.reset(0, 0);
      surface.live();
    },
    seekPose(t, yaw = 0) {
      customView = false;
      progress = target = unit(t);
      orbit.reset(yaw);
      surface.seek();
    },
    dispose() {
      orbit.dispose();
      mic.dispose();
      finish(shadow);
      surface.dispose();
    },
  };
}
