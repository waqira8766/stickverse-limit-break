import {
  Color,
  DynamicDrawUsage,
  InstancedBufferAttribute,
  InstancedBufferGeometry,
  PlaneGeometry,
} from 'three';

const HEX_COLOR = /^#(?:[0-9a-f]{3}|[0-9a-f]{6})$/i;
const colorCache = new Map<string, Color>();

/**
 * Event payloads often carry colours from fighter data. Validate before
 * handing them to `Color` so a malformed mod string cannot spam the console.
 */
export function vfxColor(value: string | undefined, fallback = '#ffffff'): Color {
  const safeFallback = HEX_COLOR.test(fallback) ? fallback : '#ffffff';
  const key = value && HEX_COLOR.test(value) ? value : safeFallback;
  let color = colorCache.get(key);
  if (!color) {
    color = new Color(key);
    colorCache.set(key, color);
  }
  return color;
}

/**
 * Very dark event colours (a black hole form, for example) read as missing
 * particles. Substitute the fighter's energy colour for visual clarity.
 */
export function effectColor(value: string | undefined, fallback: string): Color {
  const color = vfxColor(value, fallback);
  const luma = color.r * 0.299 + color.g * 0.587 + color.b * 0.114;
  if (value && HEX_COLOR.test(value) && luma < 0.04) return vfxColor(fallback, '#ffffff');
  return color;
}

export function createQuadGeometry(): InstancedBufferGeometry {
  const plane = new PlaneGeometry(1, 1);
  const geometry = new InstancedBufferGeometry();
  geometry.index = plane.index;
  geometry.setAttribute('position', plane.attributes.position);
  geometry.setAttribute('uv', plane.attributes.uv);
  geometry.instanceCount = 0;
  plane.dispose();
  return geometry;
}

export function instancedAttribute(capacity: number, itemSize: number): InstancedBufferAttribute {
  const attribute = new InstancedBufferAttribute(new Float32Array(capacity * itemSize), itemSize);
  attribute.setUsage(DynamicDrawUsage);
  return attribute;
}

export function easeOutCubicLocal(t: number): number {
  const x = t < 0 ? 0 : t > 1 ? 1 : t;
  return 1 - Math.pow(1 - x, 3);
}

export function clampNumber(value: number, min: number, max: number): number {
  return value < min ? min : value > max ? max : value;
}
