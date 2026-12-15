import { MicProModel } from './MicProModel';
import { animationBlend } from './StageArtifacts';
import { contactShadow, PointerOrbit, StageSurface } from './StageSurface';
import { finish, unit } from './geometry';
import { lightProduct } from './StudioEnv';
import type { ExplodedAnatomyHandle } from './types';

export function mountExplodedAnatomy(canvas: HTMLCanvasElement): ExplodedAnatomyHandle {
  const surface = new StageSurface(canvas, false);
  lightProduct(surface.scene);
  const mic = new MicProModel(surface.request);
  const shadow = contactShadow(8.1, 0.75, 0.26);
  surface.scene.add(mic, shadow);
  const orbit = new PointerOrbit(canvas, () => surface.live());
  let progress = 0,
    target = 0;
  surface.install((dt, snap) => {
    const blend = snap ? 1 : animationBlend(dt, 10);
    progress += (target - progress) * blend;
    const turning = orbit.update(blend);
    const angle = -0.53 - progress * 0.66 + orbit.yaw;
    // Angle the stack across the gallery, keeping the electronics visible in the gaps.
    mic.rotation.set(0.23 + orbit.pitch, angle, 0.08, 'ZXY');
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
      surface.request();
    },
    seekPose(t, yaw = 0) {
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
