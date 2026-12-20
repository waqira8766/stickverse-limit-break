import FastNoiseLite from 'fastnoise-lite';
import {
  CanvasTexture,
  ClampToEdgeWrapping,
  DataTexture,
  LinearFilter,
  RepeatWrapping,
  SRGBColorSpace,
  RGBAFormat,
  NearestFilter,
} from 'three';

function ctx2d(size: number): CanvasRenderingContext2D {
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  return ctx;
}

function finish(canvas: HTMLCanvasElement, repeat = 1): CanvasTexture {
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.anisotropy = 8;
  texture.wrapS = RepeatWrapping;
  texture.wrapT = RepeatWrapping;
  texture.repeat.set(repeat, repeat);
  texture.needsUpdate = true;
  return texture;
}

/** Hand-painted shrine flagstone with moss in the seams and petals in the cracks. */
export function createFloorTexture(size = 1024): CanvasTexture {
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  const noise = new FastNoiseLite(0x51c7);
  noise.SetFrequency(0.006);
  const img = ctx.createImageData(size, size);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const n = noise.GetNoise(x, y);
      const m = noise.GetNoise(x * 2.2 + 400, y * 2.2 - 170);
      const shade = 0.34 + n * 0.06 + m * 0.025;
      const moss = Math.max(0, m - 0.32) * 0.5;
      const i = (y * size + x) * 4;
      img.data[i] = Math.round((58 + shade * 120) * (1 - moss) + 50 * moss);
      img.data[i + 1] = Math.round((54 + shade * 108) * (1 - moss) + 78 * moss);
      img.data[i + 2] = Math.round((67 + shade * 100) * (1 - moss) + 46 * moss);
      img.data[i + 3] = 255;
    }
  }
  ctx.putImageData(img, 0, 0);

  // Irregular flagstone seams.
  const tile = 128;
  ctx.lineCap = 'round';
  for (let row = -1; row < size / tile + 2; row++) {
    for (let col = -1; col < size / tile + 2; col++) {
      const ox = col * tile + ((row % 2) * tile) / 2 + (noise.GetNoise(col * 37, row * 59) * 14);
      const oy = row * tile + noise.GetNoise(col * 71, row * 31) * 9;
      ctx.strokeStyle = 'rgba(19,18,27,0.7)';
      ctx.lineWidth = 4.5;
      ctx.beginPath();
      ctx.roundRect(ox + 3, oy + 3, tile - 8, tile - 9, 11);
      ctx.stroke();
      ctx.strokeStyle = 'rgba(150,134,122,0.14)';
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.roundRect(ox + 7, oy + 7, tile - 16, tile - 18, 9);
      ctx.stroke();
      // Cracks.
      if (noise.GetNoise(col * 113, row * 97) > 0.25) {
        ctx.strokeStyle = 'rgba(25,22,33,0.5)';
        ctx.lineWidth = 1.4;
        ctx.beginPath();
        const cx = ox + 20 + ((col * 37) % 80);
        const cy = oy + 24 + ((row * 53) % 60);
        ctx.moveTo(cx, cy);
        ctx.lineTo(cx + 22, cy + 22);
        ctx.lineTo(cx + 14, cy + 48);
        ctx.stroke();
      }
      // Petals / leaf litter in seams.
      if (noise.GetNoise(col * 15 + 400, row * 29) > 0.38) {
        ctx.fillStyle = 'rgba(255,164,179,0.55)';
        ctx.beginPath();
        ctx.ellipse(ox + 30 + ((col * 17) % 60), oy + 99, 4.2, 2.1, 0.5, 0, Math.PI * 2);
        ctx.fill();
      }
    }
  }

  // Broad brush shading to keep the tiles from reading as a grid.
  ctx.globalCompositeOperation = 'multiply';
  for (let i = 0; i < 34; i++) {
    const x = (noise.GetNoise(i * 91, 12) * 0.5 + 0.5) * size;
    const y = (noise.GetNoise(i * 17, 84) * 0.5 + 0.5) * size;
    const r = 45 + (i % 7) * 22;
    const g = ctx.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, 'rgba(36,31,42,0.16)');
    g.addColorStop(1, 'rgba(36,31,42,0)');
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(x, y, r, 0, Math.PI * 2);
    ctx.fill();
  }
  ctx.globalCompositeOperation = 'source-over';
  return finish(canvas, 1);
}

export function createStoneTexture(): CanvasTexture {
  const size = 512;
  const ctx = ctx2d(size);
  const noise = new FastNoiseLite(0x5701);
  noise.SetFrequency(0.014);
  const img = ctx.createImageData(size, size);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const n = noise.GetNoise(x, y);
      const band = Math.sin(y * 0.09 + n * 5) * 0.03;
      const v = 0.3 + n * 0.08 + band;
      const i = (y * size + x) * 4;
      img.data[i] = 88 + v * 140;
      img.data[i + 1] = 82 + v * 122;
      img.data[i + 2] = 94 + v * 122;
      img.data[i + 3] = 255;
    }
  }
  ctx.putImageData(img, 0, 0);
  ctx.strokeStyle = 'rgba(28,23,34,0.45)';
  for (let i = 0; i < 44; i++) {
    const x = ((i * 97) % size) + noise.GetNoise(i, 3) * 20;
    const y = ((i * 41) % size) + noise.GetNoise(i, 8) * 20;
    ctx.lineWidth = 1 + (i % 3);
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + 18 + (i % 5) * 9, y + 5 + (i % 4) * 6);
    ctx.stroke();
  }
  return finish(ctx.canvas, 2);
}

export function createWoodTexture(): CanvasTexture {
  const size = 512;
  const ctx = ctx2d(size);
  const noise = new FastNoiseLite(0x8f31);
  noise.SetFrequency(0.02);
  const img = ctx.createImageData(size, size);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const grain = Math.sin((x + noise.GetNoise(y * 0.3, 2) * 40) * 0.12) * 0.04;
      const n = noise.GetNoise(x, y) * 0.04;
      const i = (y * size + x) * 4;
      img.data[i] = 122 + (grain + n) * 420;
      img.data[i + 1] = 62 + (grain + n) * 250;
      img.data[i + 2] = 42 + (grain + n) * 160;
      img.data[i + 3] = 255;
    }
  }
  ctx.putImageData(img, 0, 0);
  return finish(ctx.canvas, 2);
}

export function createBannerTexture(sigil: 'sun' | 'void'): CanvasTexture {
  const w = 256;
  const h = 768;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  ctx.fillStyle = sigil === 'sun' ? '#b53b22' : '#191a33';
  ctx.fillRect(0, 0, w, h);
  ctx.strokeStyle = sigil === 'sun' ? '#f3b23b' : '#8b7dff';
  ctx.lineWidth = 8;
  ctx.strokeRect(14, 14, w - 28, h - 28);
  ctx.fillStyle = sigil === 'sun' ? '#f6d77a' : '#cfc7ff';
  ctx.save();
  ctx.translate(w / 2, 190);
  if (sigil === 'sun') {
    ctx.beginPath();
    for (let i = 0; i < 12; i++) {
      const a = (i / 12) * Math.PI * 2;
      ctx.lineTo(Math.cos(a) * 64, Math.sin(a) * 64);
      ctx.arc(0, 0, 38, a + 0.08, a + 0.42);
    }
    ctx.closePath();
    ctx.fill();
  } else {
    ctx.beginPath();
    ctx.arc(0, 0, 58, 0, Math.PI * 2);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(0, 0, 30, 0, Math.PI * 2);
    ctx.fill();
    for (let i = 0; i < 6; i++) {
      ctx.rotate(Math.PI / 3);
      ctx.beginPath();
      ctx.moveTo(66, 0);
      ctx.lineTo(140, -10);
      ctx.lineTo(120, 12);
      ctx.closePath();
      ctx.fill();
    }
  }
  ctx.restore();
  // Vertical brush strokes and a weathered fade.
  const noise = new FastNoiseLite(0xb00b);
  noise.SetFrequency(0.03);
  for (let y = 0; y < h; y += 8) {
    const alpha = 0.03 + Math.max(0, noise.GetNoise(0, y)) * 0.09;
    ctx.fillStyle = `rgba(0,0,0,${alpha})`;
    ctx.fillRect(0, y, w, 3);
  }
  ctx.fillStyle = 'rgba(10,8,14,0.28)';
  for (let i = 0; i < 16; i++) {
    const x = (i * 83) % w;
    const y = 260 + ((i * 197) % (h - 320));
    ctx.beginPath();
    ctx.ellipse(x, y, 12 + (i % 4) * 6, 4, 0.5, 0, Math.PI * 2);
    ctx.fill();
  }
  const tex = new CanvasTexture(canvas);
  tex.colorSpace = SRGBColorSpace;
  tex.anisotropy = 4;
  tex.wrapS = ClampToEdgeWrapping;
  tex.wrapT = ClampToEdgeWrapping;
  return tex;
}

export function createGlowTexture(color = '#ffd9a0'): CanvasTexture {
  const size = 128;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  const g = ctx.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2);
  g.addColorStop(0, color);
  g.addColorStop(0.25, color);
  g.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
  return new CanvasTexture(canvas);
}

export function createPetalTexture(): CanvasTexture {
  const size = 64;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  const grad = ctx.createLinearGradient(0, 8, size, 56);
  grad.addColorStop(0, '#ffe4ee');
  grad.addColorStop(1, '#ff9db5');
  ctx.fillStyle = grad;
  ctx.beginPath();
  ctx.moveTo(32, 6);
  ctx.bezierCurveTo(54, 20, 58, 44, 32, 58);
  ctx.bezierCurveTo(6, 44, 10, 20, 32, 6);
  ctx.fill();
  ctx.strokeStyle = 'rgba(138,60,85,0.4)';
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.moveTo(32, 10);
  ctx.lineTo(32, 52);
  ctx.stroke();
  const tex = new CanvasTexture(canvas);
  tex.colorSpace = SRGBColorSpace;
  return tex;
}

export function createRadialShadowTexture(): CanvasTexture {
  const size = 128;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  const g = ctx.createRadialGradient(size / 2, size / 2, 2, size / 2, size / 2, size / 2);
  g.addColorStop(0, 'rgba(8,6,16,0.62)');
  g.addColorStop(0.55, 'rgba(8,6,16,0.28)');
  g.addColorStop(1, 'rgba(8,6,16,0)');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
  const tex = new CanvasTexture(canvas);
  tex.colorSpace = SRGBColorSpace;
  return tex;
}

export function createToonGradient(): DataTexture {
  const data = new Uint8Array([68, 68, 68, 255, 144, 144, 144, 255, 220, 220, 220, 255, 255, 255, 255, 255]);
  const tex = new DataTexture(data, 4, 1, RGBAFormat);
  tex.minFilter = NearestFilter;
  tex.magFilter = NearestFilter;
  tex.generateMipmaps = false;
  tex.needsUpdate = true;
  return tex;
}

export function createSigilTexture(kind: 'sun' | 'void', color: string): CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D unavailable');
  ctx.clearRect(0, 0, size, size);
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = 5;
  ctx.translate(size / 2, size / 2);
  if (kind === 'sun') {
    ctx.beginPath();
    for (let i = 0; i < 16; i++) {
      const a = (i / 16) * Math.PI * 2;
      const r = i % 2 === 0 ? 96 : 56;
      ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r);
    }
    ctx.closePath();
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(0, 0, 24, 0, Math.PI * 2);
    ctx.fill();
  } else {
    ctx.beginPath();
    ctx.arc(0, 0, 84, 0, Math.PI * 2);
    ctx.stroke();
    for (let i = 0; i < 4; i++) {
      ctx.rotate(Math.PI / 2);
      ctx.beginPath();
      ctx.moveTo(30, 0);
      ctx.quadraticCurveTo(70, -22, 104, 0);
      ctx.quadraticCurveTo(70, 22, 30, 0);
      ctx.fill();
    }
    ctx.fillStyle = '#090812';
    ctx.beginPath();
    ctx.arc(0, 0, 18, 0, Math.PI * 2);
    ctx.fill();
  }
  const tex = new CanvasTexture(canvas);
  tex.colorSpace = SRGBColorSpace;
  tex.minFilter = LinearFilter;
  tex.magFilter = LinearFilter;
  return tex;
}
