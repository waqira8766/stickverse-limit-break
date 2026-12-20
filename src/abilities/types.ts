import type { HitLevel } from '../combat/MoveTypes';

export type ProjectileKind = 'solar_lance' | 'void_pulse' | 'void_shard' | 'generic';

export interface Projectile {
  id: number;
  owner: 0 | 1;
  kind: ProjectileKind;
  x: number;
  y: number;
  z: number;
  vx: number;
  vy: number;
  vz: number;
  radius: number;
  damage: number;
  hitstun: number;
  blockstun: number;
  hitstop: number;
  knockback: readonly [number, number, number];
  launch: boolean;
  hitLevel: HitLevel;
  life: number;
  maxLife: number;
  color: string;
  element?: string;
  accent?: string;
  trail: Array<{ x: number; y: number; z: number }>;
  pierce: boolean;
  consumed: boolean;
}

export interface SpaceZone {
  id: number;
  owner: 0 | 1;
  kind: 'collapse';
  x: number;
  y: number;
  z: number;
  radius: number;
  age: number;
  delay: number;
  life: number;
  color: string;
  damage?: number;
  hitstun?: number;
  launch?: boolean;
  exploded: boolean;
  /**
   * Ticks left on the burst afterglow. The burst's own hitstop freezes `age`
   * (hitstop pauses zone ticks), so retirement cannot be derived from age or
   * the zone would leak whenever the explosion lands a hit.
   */
  burstTicks?: number;
}

export interface ExternalHitSpec {
  damage: number;
  hitstun: number;
  blockstun: number;
  hitstop: number;
  knockback: readonly [number, number, number];
  launch: boolean;
  hitLevel: HitLevel;
  impact: string;
  guardDamage?: number;
  chip?: number;
  unblockable?: boolean;
}

let projectileCounter = 1;
export function nextProjectileId(): number {
  return projectileCounter++;
}

export function makeProjectile(partial: Omit<Projectile, 'id' | 'trail' | 'consumed'>): Projectile {
  return {
    ...partial,
    id: nextProjectileId(),
    trail: [],
    consumed: false,
  };
}

let zoneCounter = 1;
export function makeZone(partial: Omit<SpaceZone, 'id' | 'exploded'>): SpaceZone {
  return { ...partial, id: zoneCounter++, exploded: false };
}
