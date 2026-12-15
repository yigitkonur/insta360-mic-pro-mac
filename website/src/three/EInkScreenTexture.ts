import { CanvasTexture, SRGBColorSpace } from 'three';
import type { EInkPresetId } from './types';

const ink = ['#1E1E1E', '#F2F2EC', '#E5C81B', '#C62828', '#1D5EC2', '#2E7D52'] as const;
const [black, paper, gold, red, blue, green] = ink;
const rgb = ink.map((hex) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16)));
type Pen = CanvasRenderingContext2D;

function path(c: Pen, data: string, fill: string, outline = 0) {
  const p = new Path2D(data);
  c.fillStyle = fill;
  c.fill(p);
  if (outline) {
    c.strokeStyle = black;
    c.lineWidth = outline;
    c.stroke(p);
  }
}

function stroke(c: Pen, data: string, color: string, width: number) {
  c.lineWidth = width;
  c.strokeStyle = color;
  c.stroke(new Path2D(data));
}

function type(c: Pen, text: string, y: number, size: number, color: string, width = 190) {
  c.fillStyle = color;
  c.font = '900 ' + size + 'px Helvetica, Arial, sans-serif';
  c.textAlign = 'center';
  c.textBaseline = 'middle';
  c.fillText(text, 120, y, width);
}

function cat(c: Pen) {
  c.fillStyle = gold;
  c.beginPath();
  c.arc(120, 88, 69, 0, Math.PI * 2);
  c.fill();
  for (let i = 0; i < 17; i++) {
    const x = i * 15,
      y = 109 + ((i * 41) % 48);
    c.fillStyle = black;
    c.fillRect(x, y, 13, 230 - y);
    for (let j = 0; j < 4; j++) {
      c.fillStyle = j % 2 ? gold : green;
      c.fillRect(x + 4, y + j * 8 + 5, 5, 3);
    }
  }
  path(c, 'M53 240 L56 188 Q62 175 88 172 L119 183 L149 171 Q179 174 186 192 L202 240Z', black);
  path(c, 'M61 234 L68 188 L87 180 L112 207 L98 234Z M177 234 L171 186 L151 180 L129 207 L142 234Z', red);
  path(c, 'M85 160 L91 184 L113 192 L120 212 L129 192 L150 183 L153 157Z', paper, 3);
  stroke(c, 'M57 118 C45 29 183 13 184 115', black, 14);
  stroke(c, 'M57 116 C49 38 177 20 184 114', gold, 6);
  path(
    c,
    'M72 101 Q65 76 69 40 Q71 34 78 42 L105 64 Q121 59 141 64 L165 42 Q175 32 174 46 L171 95 Q183 122 166 148 L174 150 L160 155 L166 158 Q147 173 124 181 Q102 179 81 165 L73 161 L80 156 L65 151 L72 145 Q62 121 72 101Z',
    paper,
    5,
  );
  path(c, 'M73 51 L79 85 L94 69Z M165 52 L147 70 L164 83Z', red, 2.5);
  path(c, 'M68 99 Q108 110 174 94 L165 120 L135 129 L122 124 L111 132 L82 125Z', black, 3);
  path(c, 'M75 103 Q114 112 167 100 L151 120 L134 124 L124 117 L112 126 L88 120Z', red);
  path(c, 'M137 108 L150 106 L138 120 L131 121Z', paper);
  path(c, 'M114 136 Q122 133 129 136 L122 143Z', black);
  stroke(
    c,
    'M122 142 Q120 155 109 146 M122 142 Q127 153 135 144 M85 141 L107 145 M80 148 L106 149 M139 142 L159 135 M140 148 L161 144',
    black,
    2.4,
  );
  for (const x of [60, 180]) {
    c.save();
    c.translate(x, 122);
    c.rotate(x < 120 ? -0.1 : 0.1);
    path(
      c,
      'M-10 -22 Q-17 -22 -17 -9 L-17 11 Q-16 22 -8 24 L4 24 Q13 20 13 8 L13 -9 Q12 -21 5 -22Z',
      gold,
      4,
    );
    stroke(c, 'M-6 -14 L-6 15 M0 -10 L0 10', black, 2.5);
    c.restore();
  }
}

function retro(c: Pen) {
  c.fillStyle = gold;
  c.beginPath();
  c.arc(120, 95, 64, 0, Math.PI * 2);
  c.fill();
  path(c, 'M0 162 Q51 120 100 155 T240 135 V240 H0Z', green);
  path(c, 'M0 183 Q56 147 107 174 T240 161 V240 H0Z', black);
  for (const side of [-1, 1]) {
    c.save();
    c.translate(120, 0);
    c.scale(side, 1);
    stroke(c, 'M50 71 Q64 88 54 108 M64 59 Q87 88 71 119 M79 50 Q109 86 88 129', gold, 4);
    c.restore();
  }
  path(c, 'M112 139 H129 V176 L148 181 L152 189 H88 L92 181 L112 176Z', paper, 4);
  stroke(c, 'M82 96 V114 Q82 148 120 148 Q158 148 158 114 V96', black, 11);
  stroke(c, 'M82 98 V114 Q82 143 120 143 Q158 143 158 114 V98', paper, 4);
  path(c, 'M93 66 Q93 39 120 38 Q147 38 147 66 V106 Q147 132 120 133 Q93 132 93 106Z', paper, 5);
  for (let i = 0; i < 7; i++) {
    const y = 60 + i * 8;
    stroke(c, 'M98 ' + y + ' H114 M126 ' + y + ' H142', black, 4);
  }
  path(c, 'M117 49 H123 V120 H117Z', red);
}

function badge(c: Pen, fast: boolean, label?: string) {
  const accent = fast ? gold : red;
  c.fillStyle = fast ? blue : black;
  c.fillRect(0, 0, 240, 240);
  stroke(c, 'M27 83 H213 M27 159 H213', accent, 3);
  if (fast) {
    stroke(c, 'M66 61 H80 L86 49 L94 69 L106 36 L116 72 L127 43 L136 65 L144 52 L151 61 H173', gold, 4);
    type(c, 'FAST TALK', 122, 32, paper);
  } else {
    c.fillStyle = red;
    c.fillRect(28, 90, 184, 61);
    type(c, label || 'ON AIR', 122, 42, paper, 173);
    type(c, '●   STUDIO', 61, 13, paper);
  }
  type(c, '48 kHz', 169, fast ? 13 : 15, fast ? gold : paper);
}

function makeCanvas() {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 512;
  return canvas;
}

/** Canvas antialiasing generates intermediate colors. Snap coverage back to the six pigments. */
function separatePigments(c: Pen) {
  const frame = c.getImageData(0, 0, 512, 512);
  const data = frame.data;
  const cache = new Map<number, number>();
  for (let i = 0; i < data.length; i += 4) {
    const key = data[i] * 65536 + data[i + 1] * 256 + data[i + 2];
    let nearest = cache.get(key);
    if (nearest === undefined) {
      let best = Infinity;
      rgb.forEach(([r, g, b], j) => {
        const d = (r - data[i]) ** 2 + (g - data[i + 1]) ** 2 + (b - data[i + 2]) ** 2;
        if (d < best) {
          best = d;
          nearest = j;
        }
      });
      cache.set(key, nearest!);
    }
    const [r, g, b] = rgb[nearest!];
    data[i] = r;
    data[i + 1] = g;
    data[i + 2] = b;
  }
  c.putImageData(frame, 0, 0);
}

export class EInkScreenTexture {
  private readonly screen = makeCanvas();
  private readonly target = makeCanvas();
  private readonly previous = makeCanvas();
  readonly texture = new CanvasTexture(this.screen);
  private preset: EInkPresetId = 'cyberpunk-cat';
  private label = '';
  private elapsed = 1;
  private zeo?: HTMLImageElement;
  private disposed = false;

  constructor(onImageReady?: () => void) {
    this.texture.colorSpace = SRGBColorSpace;
    this.paint();
    this.settle();
    const image = new Image();
    image.onload = () => {
      if (this.disposed) return;
      this.zeo = image;
      if (this.preset === 'zeo-shield') {
        this.paint();
        this.settle();
        onImageReady?.();
      }
    };
    image.src = '/media/eink-zeo-hardware.png';
  }

  private paint() {
    const c = this.target.getContext('2d')!;
    c.save();
    c.scale(512 / 240, 512 / 240);
    c.fillStyle = this.preset === 'zeo-shield' ? gold : blue;
    c.fillRect(0, 0, 240, 240);
    c.lineJoin = c.lineCap = 'round';
    switch (this.preset) {
      case 'cyberpunk-cat':
        cat(c);
        break;
      case 'retro-mic':
        retro(c);
        break;
      case 'zeo-shield':
        if (this.zeo) c.drawImage(this.zeo, 0, 0, 240, 202, 0, 18, 240, 202);
        else {
          stroke(c, 'M68 53 H172 Q187 53 178 72 L130 161 Q121 179 110 161 L61 72 Q50 54 68 53Z', black, 8);
          path(c, 'M77 69 H164 L111 119 L143 106 L120 150 L97 116 L139 80 L91 95Z', black);
        }
        break;
      case 'on-air':
        badge(c, false, this.label);
        break;
      case 'fasttalk':
        badge(c, true);
        break;
    }
    c.restore();
    separatePigments(c);
  }

  setPreset(preset: EInkPresetId, customLabel = '') {
    if (preset === this.preset && customLabel === this.label) return;
    this.previous.getContext('2d')!.drawImage(this.screen, 0, 0);
    this.preset = preset;
    this.label = customLabel;
    this.paint();
    this.elapsed = 0;
    this.update(0);
  }

  update(seconds: number) {
    if (this.elapsed >= 0.45) return;
    this.elapsed += seconds;
    if (this.elapsed >= 0.45) {
      this.settle();
      return;
    }
    const c = this.screen.getContext('2d')!;
    const head = Math.floor((this.elapsed / 0.45) * 632);
    c.drawImage(this.previous, 0, 0);
    c.fillStyle = black;
    c.fillRect(0, head - 120, 512, 116);
    c.fillStyle = paper;
    c.fillRect(0, head - 16, 512, 16);
    if (head > 120) c.drawImage(this.target, 0, 0, 512, head - 120, 0, 0, 512, head - 120);
    this.texture.needsUpdate = true;
  }

  settle() {
    this.elapsed = 1;
    this.screen.getContext('2d')!.drawImage(this.target, 0, 0);
    this.texture.needsUpdate = true;
  }

  dispose() {
    this.disposed = true;
    this.texture.dispose();
  }
}
