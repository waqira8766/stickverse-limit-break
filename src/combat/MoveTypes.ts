export type HitLevel = 'mid' | 'low' | 'overhead' | 'unblockable';
export type MoveKind = 'normal' | 'special' | 'ultimate';
export type MoveButton = 'light' | 'heavy' | 'special1' | 'special2' | 'special3' | 'special4' | 'ultimate';

/** Attack offsets are [forward, height, side] in fighter-local space. */
export type HitOffset = readonly [number, number, number];

export interface AttackWindow {
  id: string;
  /** Inclusive tick range measured from move start. */
  start: number;
  end: number;
  offset: HitOffset;
  radius: number;
  damage: number;
  hitLevel: HitLevel;
  hitstun: number;
  blockstun: number;
  hitstop: number;
  knockback: readonly [number, number, number];
  launch: boolean;
  /** Rebound off the floor once when launched. */
  groundBounce?: boolean;
  /** Shiro's spatial moves chip more guard. */
  guardDamage?: number;
  /** Visual/sound profile key, resolved by VFX/audio. */
  impact: 'fist' | 'kick' | 'heavy' | 'energy' | 'void' | 'slash' | 'ultimate' | 'slam';
  /** Extra hitstop on counter-hit / punish. */
  punishBonus?: number;
}

export interface AbilityData {
  kind: string;
  element?: string;
  damage?: number;
  speed?: number;
  radius?: number;
  projectileLife?: number;
  zoneRadius?: number;
  zoneDelay?: number;
  teleportDistance?: number;
  color?: string;
  accent?: string;
  hits?: number;
  variant?: string;
}

export interface Lunge {
  tick: number;
  speed: number;
  ticks: number;
  /** Air moves may drive vertical velocity. */
  vertical?: number;
}

export interface MoveDef {
  id: string;
  name: string;
  kind: MoveKind;
  button: MoveButton;
  /** Human-readable command for the move list. */
  input: string;
  /** Total ticks including startup, active and recovery. */
  duration: number;
  hits: readonly AttackWindow[];
  cost: number;
  cooldown: number;
  /** Normals that may cancel into this list during the chain window. */
  chain?: readonly string[];
  chainWindow?: readonly [number, number];
  /** Movement impulse applied at a specific tick. */
  lunge?: Lunge;
  groundOk: boolean;
  airOk: boolean;
  /** Requires the down direction at activation. */
  requiresDown?: boolean;
  /** Requires a forward direction at activation. */
  requiresForward?: boolean;
  /** Air-only move. */
  airAttack?: boolean;
  /** Invulnerability tick range. */
  invuln?: readonly [number, number];
  /** Window where incoming strikes are reflected/countered. */
  counterWindow?: readonly [number, number];
  /** Special behaviour key resolved by AbilitySystem. */
  ability?: string;
  /** Per-fighter tuning for the generic ability layer. */
  abilityData?: AbilityData;
  animation: string;
  description: string;
  /** Camera emphasis for the first active frame. */
  cameraPunch?: number;
  /** Cooldown is not shown on the HUD for normals. */
  hiddenCooldown?: boolean;
}

export interface NormalSet {
  /** Light chain in order; 3 hits = three of the eight normals. */
  lightChain: readonly string[];
  heavy: string;
  forwardHeavy: string;
  downHeavy: string;
  airLight: string;
  airHeavy: string;
}

export interface HurtboxShape {
  x: number;
  y: number;
  z: number;
  radius: number;
  halfHeight: number;
}

export interface HurtState {
  x: number;
  y: number;
  z: number;
  crouching: boolean;
  airborne: boolean;
  knockdown: boolean;
  /** Presentation-only lean doesn't affect hurtboxes. */
  spin?: number;
}

export interface HitTestResult {
  pointX: number;
  pointY: number;
  pointZ: number;
}

export const MOVE_TICKS = {
  /** A normal can only start hitting after this many ticks; used by validation. */
  minStartup: 3,
  maxActive: 10,
  /** Held-direction deadzone for directional chain variants (FORWARD/DOWN + button). */
  directionTolerance: 0.2,
} as const;

export function moveStartup(move: MoveDef): number {
  return Math.min(...move.hits.map((h) => h.start));
}

export function moveActive(move: MoveDef): number {
  const start = Math.min(...move.hits.map((h) => h.start));
  const end = Math.max(...move.hits.map((h) => h.end));
  return end - start + 1;
}

export function moveRecovery(move: MoveDef): number {
  const end = Math.max(...move.hits.map((h) => h.end));
  return Math.max(0, move.duration - end);
}

export function validateMove(move: MoveDef): string[] {
  const errors: string[] = [];
  if (move.hits.length === 0) errors.push(`${move.id}: no hits`);
  if (move.duration <= 0) errors.push(`${move.id}: duration must be positive`);
  for (const hit of move.hits) {
    if (hit.start < 0 || hit.end < hit.start || hit.end >= move.duration) {
      errors.push(`${move.id}/${hit.id}: invalid hit window ${hit.start}-${hit.end} for duration ${move.duration}`);
    }
    if (hit.radius <= 0) errors.push(`${move.id}/${hit.id}: radius must be > 0`);
    if (hit.damage <= 0) errors.push(`${move.id}/${hit.id}: damage must be > 0`);
    if (hit.hitstun <= 0) errors.push(`${move.id}/${hit.id}: hitstun must be > 0`);
  }
  if (move.chainWindow) {
    const [a, b] = move.chainWindow;
    if (a < 0 || b < a || b > move.duration) errors.push(`${move.id}: invalid chain window`);
  }
  if (move.cost < 0 || move.cooldown < 0) errors.push(`${move.id}: negative cost/cooldown`);
  return errors;
}
