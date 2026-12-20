import { sphereCapsuleHit } from '../core/math';
import type { AttackWindow, HurtState, HurtboxShape, HitTestResult } from './MoveTypes';

export const STANDING_HURTBOXES: readonly HurtboxShape[] = [
  { x: 0, y: 1.49, z: 0, radius: 0.25, halfHeight: 0.15 },
  { x: 0, y: 1.14, z: 0, radius: 0.29, halfHeight: 0.28 },
  { x: 0, y: 0.55, z: 0, radius: 0.24, halfHeight: 0.36 },
];

export const CROUCHING_HURTBOXES: readonly HurtboxShape[] = [
  { x: 0, y: 1.12, z: 0, radius: 0.24, halfHeight: 0.14 },
  { x: 0, y: 0.76, z: 0, radius: 0.3, halfHeight: 0.28 },
  { x: 0, y: 0.34, z: 0, radius: 0.27, halfHeight: 0.24 },
];

export const KNOCKDOWN_HURTBOXES: readonly HurtboxShape[] = [
  { x: 0, y: 0.32, z: 0, radius: 0.29, halfHeight: 0.22 },
  { x: 0.45, y: 0.26, z: 0, radius: 0.22, halfHeight: 0.18 },
];

export function hurtboxesFor(state: HurtState): readonly HurtboxShape[] {
  const base = state.knockdown
    ? KNOCKDOWN_HURTBOXES
    : state.crouching
      ? CROUCHING_HURTBOXES
      : STANDING_HURTBOXES;
  return base.map((box) => ({
    x: state.x + box.x,
    y: state.y + box.y,
    z: state.z + box.z,
    radius: box.radius,
    halfHeight: box.halfHeight,
  }));
}

export function attackSphere(
  hit: AttackWindow,
  fighterX: number,
  fighterY: number,
  fighterZ: number,
  facing: 1 | -1,
): { x: number; y: number; z: number; radius: number } {
  return {
    x: fighterX + hit.offset[0] * facing,
    y: fighterY + hit.offset[1],
    z: fighterZ + hit.offset[2],
    radius: hit.radius,
  };
}

export interface ActiveHurtbox extends HurtboxShape {
  kind: 'hurt';
}

export function testAttack(
  hit: AttackWindow,
  attacker: { x: number; y: number; z: number; facing: 1 | -1 },
  defender: HurtState,
): HitTestResult | null {
  const sphere = attackSphere(hit, attacker.x, attacker.y, attacker.z, attacker.facing);
  let closest: HitTestResult | null = null;
  let closestDist = Infinity;
  for (const box of hurtboxesFor(defender)) {
    if (sphereCapsuleHit(sphere.x, sphere.y, sphere.z, sphere.radius, box.x, box.y, box.z, box.halfHeight, box.radius)) {
      const dy = sphere.y - box.y;
      const dx = sphere.x - box.x;
      const dz = sphere.z - box.z;
      const len = Math.hypot(dx, dy, dz) || 1;
      const overlap = sphere.radius + box.radius - len;
      if (overlap < closestDist) {
        closestDist = overlap;
        closest = {
          pointX: sphere.x - (dx / len) * sphere.radius * 0.6,
          pointY: sphere.y - (dy / len) * sphere.radius * 0.6,
          pointZ: sphere.z - (dz / len) * sphere.radius * 0.6,
        };
      }
    }
  }
  return closest;
}

/** Block height rules. Standing guard loses to lows; crouch guard loses to overheads. */
export function isBlocked(level: AttackWindow['hitLevel'], crouching: boolean): boolean {
  if (level === 'unblockable') return false;
  if (level === 'low') return crouching;
  if (level === 'overhead') return !crouching;
  return true;
}

/** Effective damage after scaling and transformation; kept pure for tests. */
export function scaledDamage(
  base: number,
  comboHits: number,
  scalingTable: readonly number[],
  attackerMultiplier = 1,
): number {
  const idx = Math.min(Math.max(0, comboHits), scalingTable.length - 1);
  return Math.max(1, Math.round(base * (scalingTable[idx] ?? 0.3) * attackerMultiplier));
}

export function pushOut(
  ax: number,
  az: number,
  bx: number,
  bz: number,
  radius: number,
): { ax: number; az: number; bx: number; bz: number } {
  const dx = bx - ax;
  const dz = bz - az;
  const dist = Math.hypot(dx, dz);
  if (dist >= radius * 2 || dist < 0.0001) return { ax, az, bx, bz };
  const overlap = radius * 2 - dist;
  const nx = dx / dist;
  const nz = dz / dist;
  return {
    ax: ax - nx * overlap * 0.5,
    az: az - nz * overlap * 0.5,
    bx: bx + nx * overlap * 0.5,
    bz: bz + nz * overlap * 0.5,
  };
}
