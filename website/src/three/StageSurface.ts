import * as THREE from 'three';
import { createStudioEnvironment } from './StudioEnv';

export class StageSurface {
  readonly scene = new THREE.Scene();
  readonly renderer: THREE.WebGLRenderer;
  readonly camera = new THREE.OrthographicCamera(-3, 3, 3, -3, 0.05, 60);
  private readonly environment: THREE.WebGLRenderTarget;
  private readonly motion = matchMedia('(prefers-reduced-motion: reduce)');
  private readonly resize: ResizeObserver;
  private readonly intersection: IntersectionObserver;
  private readonly skipped = new Set<EventTarget>();
  private readonly ancestors: Element[] = [];
  private onScreen = true;
  private scheduled = 0;
  private previous = 0;
  private disposed = false;
  private frozen = false;
  private draw?: (dt: number, snap: boolean) => boolean;
  private w = 0;
  private h = 0;
  aspect = 1;

  constructor(
    readonly canvas: HTMLCanvasElement,
    private readonly continuous: boolean,
  ) {
    this.renderer = new THREE.WebGLRenderer({
      canvas,
      alpha: true,
      premultipliedAlpha: false,
      antialias: true,
      powerPreference: 'low-power',
    });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.15;
    this.renderer.setClearColor(0xf0f3fa, 0);
    this.renderer.transmissionResolutionScale = 0.75;
    this.environment = createStudioEnvironment(this.renderer);
    this.scene.environment = this.environment.texture;
    this.camera.position.z = 14;
    this.resize = new ResizeObserver(() => {
      const { clientWidth, clientHeight } = canvas;
      if (clientWidth === this.w && clientHeight === this.h) return;
      if (!clientWidth || !clientHeight) {
        this.w = clientWidth;
        this.h = clientHeight;
        this.stop();
        return;
      }
      if (!this.w || !this.h || !this.continuous || this.paused) this.renderOnce();
      this.request();
    });
    this.resize.observe(canvas);
    this.intersection = new IntersectionObserver((entries) => {
      this.onScreen = entries[entries.length - 1].isIntersecting;
      this.visibilityChanged();
    });
    this.intersection.observe(canvas);
    for (let el: Element | null = canvas; el; el = el.parentElement) {
      if (el !== canvas && getComputedStyle(el).contentVisibility !== 'auto') continue;
      el.addEventListener('contentvisibilityautostatechange', this.onSkip);
      this.ancestors.push(el);
    }
    this.motion.addEventListener('change', this.visibilityChanged);
    document.addEventListener('visibilitychange', this.visibilityChanged);
  }

  private onSkip = (event: Event) => {
    if (!event.target) return;
    if ((event as Event & { skipped: boolean }).skipped) this.skipped.add(event.target);
    else this.skipped.delete(event.target);
    this.visibilityChanged();
  };
  private stop() {
    cancelAnimationFrame(this.scheduled);
    this.scheduled = this.previous = 0;
  }
  private get paused() {
    return !this.onScreen || this.skipped.size > 0 || document.hidden || this.motion.matches || this.frozen;
  }
  private visibilityChanged = () => {
    this.stop();
    if (this.onScreen && !this.skipped.size && !document.hidden && this.motion.matches) this.renderOnce();
    this.request();
  };
  private size() {
    const w = this.canvas.clientWidth;
    const h = this.canvas.clientHeight;
    if (!w || !h) {
      this.w = w;
      this.h = h;
      return false;
    }
    if (w !== this.w || h !== this.h) {
      this.w = w;
      this.h = h;
      this.aspect = w / h;
      this.renderer.setSize(w, h, false);
    }
    return true;
  }
  renderOnce(snap = true) {
    if (this.disposed || !this.draw) return;
    if (!this.size()) return;
    this.draw(0, snap);
    this.renderer.render(this.scene, this.camera);
  }
  private frame = (now: number) => {
    this.scheduled = 0;
    if (!this.draw || this.disposed || this.paused || !this.size()) return;
    const dt = !this.previous ? 0 : Math.min((now - this.previous) / 1000, 0.064);
    this.previous = now;
    const moving = this.draw(dt, false);
    this.renderer.render(this.scene, this.camera);
    if (this.continuous || moving) this.request();
    else this.previous = 0;
  };
  install(draw: (dt: number, snap: boolean) => boolean) {
    this.draw = draw;
    this.renderOnce(true);
    this.request();
  }
  request = () => {
    if (this.disposed || !this.draw || this.paused || this.scheduled || !this.w || !this.h) return;
    this.scheduled = requestAnimationFrame(this.frame);
  };
  private renderIfHidden() {
    if (!this.paused) return false;
    this.renderOnce();
    return true;
  }
  invalidate = () => {
    if (!this.renderIfHidden()) this.request();
  };
  live() {
    this.frozen = false;
    this.invalidate();
  }
  seek() {
    if (this.disposed) return;
    this.frozen = true;
    this.stop();
    this.renderOnce();
  }
  frameObject(width: number, height: number) {
    const y = Math.max(width / this.aspect, height) * 0.5;
    const cam = this.camera,
      x = y * this.aspect;
    if (cam.top === y && cam.right === x) return;
    cam.left = -x;
    cam.right = x;
    cam.top = y;
    cam.bottom = -y;
    cam.updateProjectionMatrix();
  }
  dispose() {
    this.disposed = true;
    cancelAnimationFrame(this.scheduled);
    this.resize.disconnect();
    this.intersection.disconnect();
    this.motion.removeEventListener('change', this.visibilityChanged);
    document.removeEventListener('visibilitychange', this.visibilityChanged);
    for (const el of this.ancestors) el.removeEventListener('contentvisibilityautostatechange', this.onSkip);
    this.environment.dispose();
    this.renderer.dispose();
    this.renderer.forceContextLoss();
  }
}

export class PointerOrbit {
  yaw = 0;
  pitch = 0;
  private targetYaw = 0;
  private targetPitch = 0;
  private hoverX = 0;
  private hoverY = 0;
  private id: number | null = null;
  private x = 0;
  private y = 0;
  private notified = false;
  private readonly events = new AbortController();
  constructor(canvas: HTMLCanvasElement, live: () => void, onOrbit?: () => void) {
    const options = { signal: this.events.signal };
    canvas.addEventListener(
      'pointerdown',
      (e) => {
        if (!e.isPrimary || e.button !== 0) return;
        this.id = e.pointerId;
        this.x = e.clientX;
        this.y = e.clientY;
        this.hoverX = this.hoverY = 0;
        canvas.setPointerCapture(e.pointerId);
        live();
      },
      options,
    );
    canvas.addEventListener(
      'pointermove',
      (e) => {
        if (!e.isPrimary) return;
        if (e.pointerId === this.id) {
          const dx = e.clientX - this.x,
            dy = e.clientY - this.y;
          this.targetYaw += dx * 0.009;
          this.targetPitch = THREE.MathUtils.clamp(this.targetPitch + dy * 0.007, -1.04, 1.04);
          if (!this.notified && Math.abs(dx) + Math.abs(dy) > 0) {
            onOrbit?.();
            this.notified = true;
          }
        } else if (e.pointerType === 'mouse') {
          const r = canvas.getBoundingClientRect();
          this.hoverX = ((e.clientX - r.left) / r.width - 0.5) * 0.11;
          this.hoverY = ((e.clientY - r.top) / r.height - 0.5) * 0.07;
        }
        this.x = e.clientX;
        this.y = e.clientY;
        live();
      },
      options,
    );
    const end = (e: PointerEvent) => {
      if (this.id !== e.pointerId) return;
      this.id = null;
      if (canvas.hasPointerCapture(e.pointerId)) canvas.releasePointerCapture(e.pointerId);
    };
    canvas.addEventListener('pointerup', end, options);
    canvas.addEventListener('pointercancel', end, options);
    canvas.addEventListener('lostpointercapture', end, options);
    canvas.addEventListener(
      'pointerleave',
      () => {
        this.hoverX = this.hoverY = 0;
        live();
      },
      options,
    );
  }
  reset(yaw = 0, pitch = 0) {
    this.yaw = this.targetYaw = yaw;
    this.pitch = this.targetPitch = THREE.MathUtils.clamp(pitch, -1.04, 1.04);
    this.hoverX = this.hoverY = 0;
  }
  aim(yaw: number, pitch: number) {
    const delta = yaw - this.yaw;
    this.targetYaw = this.yaw + Math.atan2(Math.sin(delta), Math.cos(delta));
    this.targetPitch = THREE.MathUtils.clamp(pitch, -1.04, 1.04);
    this.hoverX = this.hoverY = 0;
  }
  update(blend: number) {
    const x = this.targetYaw + this.hoverX,
      y = this.targetPitch + this.hoverY;
    this.yaw += (x - this.yaw) * blend;
    this.pitch += (y - this.pitch) * blend;
    return Math.abs(x - this.yaw) + Math.abs(y - this.pitch) > 0.0001;
  }
  dispose() {
    this.events.abort();
  }
}

/** A soft photographic contact shadow that composites onto the page's own background. */
export function contactShadow(width: number, height: number, opacity: number) {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 128;
  const c = canvas.getContext('2d')!,
    gradient = c.createRadialGradient(64, 64, 0, 64, 64, 64);
  gradient.addColorStop(0, 'rgba(38,44,64,.72)');
  gradient.addColorStop(0.4, 'rgba(45,50,68,.39)');
  gradient.addColorStop(1, 'rgba(60,65,89,0)');
  c.fillStyle = gradient;
  c.fillRect(0, 0, 128, 128);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  const m = new THREE.MeshBasicMaterial({
    map: texture,
    transparent: true,
    opacity,
    depthWrite: false,
    toneMapped: false,
  });
  m.addEventListener('dispose', () => texture.dispose());
  return new THREE.Mesh(new THREE.PlaneGeometry(width, height), m);
}
