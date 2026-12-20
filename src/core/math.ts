/** Pure math shared by simulation, AI and tests. Kept free of render state. */

export interface Vec3 {
  x: number;
  y: number;
  z: number;
}

export const clamp = (v: number, min: number, max: number): number => (v < min ? min : v > max ? max : v);
export const clamp01 = (v: number): number => clamp(v, 0, 1);
export const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;
export const invLerp = (a: number, b: number, v: number): number => (a === b ? 0 : clamp01((v - a) / (b - a)));
export const remap = (v: number, a: number, b: number, c: number, d: number): number => lerp(c, d, invLerp(a, b, v));
export const smoothstep = (t: number): number => {
  const x = clamp01(t);
  return x * x * (3 - 2 * x);
};
export const smootherstep = (t: number): number => {
  const x = clamp01(t);
  return x * x * x * (x * (x * 6 - 15) + 10);
};
export const easeOutCubic = (t: number): number => 1 - Math.pow(1 - clamp01(t), 3);
export const easeInCubic = (t: number): number => Math.pow(clamp01(t), 3);
export const easeInOutCubic = (t: number): number => {
  const x = clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
};
export const easeOutBack = (t: number): number => {
  const x = clamp01(t);
  const c1 = 1.70158;
  const c3 = c1 + 1;
  return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2);
};
export const easeOutElastic = (t: number): number => {
  const x = clamp01(t);
  if (x === 0 || x === 1) return x;
  return Math.pow(2, -10 * x) * Math.sin((x * 10 - 0.75) * ((2 * Math.PI) / 3)) + 1;
};

export const sign = (v: number): number => (v < 0 ? -1 : v > 0 ? 1 : 0);
export const approach = (value: number, target: number, delta: number): number => {
  if (value < target) return Math.min(value + delta, target);
  return Math.max(value - delta, target);
};
export const damp = (value: number, target: number, lambda: number, dt: number): number =>
  lerp(value, target, 1 - Math.exp(-lambda * dt));

export const distanceXZ = (ax: number, az: number, bx: number, bz: number): number => Math.hypot(ax - bx, az - bz);
export const directionTo = (from: number, to: number): 1 | -1 => (to >= from ? 1 : -1);

/** Deterministic sphere vs vertical capsule. Used by hitbox/hurtbox tests. */
export function sphereCapsuleHit(
  sphereX: number,
  sphereY: number,
  sphereZ: number,
  sphereR: number,
  capsuleX: number,
  capsuleY: number,
  capsuleZ: number,
  capsuleHalfHeight: number,
  capsuleR: number,
): boolean {
  const closestY = clamp(sphereY, capsuleY - capsuleHalfHeight, capsuleY + capsuleHalfHeight);
  const dx = sphereX - capsuleX;
  const dy = sphereY - closestY;
  const dz = sphereZ - capsuleZ;
  const rr = sphereR + capsuleR;
  return dx * dx + dy * dy + dz * dz <= rr * rr;
}

/** Segment vs segment closest points, used for blade/trail style attacks if needed. */
export function segmentDistance2D(
  ax: number,
  ay: number,
  bx: number,
  by: number,
  cx: number,
  cy: number,
  dx: number,
  dy: number,
): number {
  const ux = bx - ax;
  const uy = by - ay;
  const vx = dx - cx;
  const vy = dy - cy;
  const wx = ax - cx;
  const wy = ay - cy;
  const a = ux * ux + uy * uy;
  const b = ux * vx + uy * vy;
  const c = vx * vx + vy * vy;
  const d = ux * wx + uy * wy;
  const e = vx * wx + vy * wy;
  const D = a * c - b * b;
  let sc: number;
  let tc: number;
  if (D < 1e-8) {
    sc = 0;
    tc = c > 1e-8 ? e / c : 0;
  } else {
    sc = (b * e - c * d) / D;
    tc = (a * e - b * d) / D;
  }
  sc = clamp01(sc);
  tc = clamp01(tc);
  const px = ax + ux * sc;
  const py = ay + uy * sc;
  const qx = cx + vx * tc;
  const qy = cy + vy * tc;
  return Math.hypot(px - qx, py - qy);
}

export const angleDiff = (a: number, b: number): number => {
  let d = (a - b) % (Math.PI * 2);
  if (d > Math.PI) d -= Math.PI * 2;
  if (d < -Math.PI) d += Math.PI * 2;
  return d;
};

export const roundTo = (v: number, step: number): number => Math.round(v / step) * step;
