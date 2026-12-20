import { BTN } from '../input/InputFrame';
import type { HitLevel, MoveButton, MoveDef } from '../combat/MoveTypes';
import type { FighterDefinition } from '../fighters/types';

/**
 * Frame-data view of a move for the CPU.
 *
 * Ranges are estimated from the authored hit offsets plus a victim hurtbox
 * radius (0.30). Lunge travel is folded into each hit window so a special such
 * as Dragon Rush is not judged by its standing hitbox alone. This keeps action
 * choices grounded in the same data humans see in the move list.
 *
 * Special categorisation accepts both the legacy handcrafted ability names
 * (solar_lance, dragon_rush, ...) and the roster factory kinds (beam,
 * projectile, rush, teleport, slam, ...) so the full 25-fighter roster gets
 * the same tactical options as the legacy duo.
 */

const HURTBOX_RADIUS = 0.3;
const BUTTON_MASK: Readonly<Record<MoveButton, number>> = {
  light: BTN.Light,
  heavy: BTN.Heavy,
  special1: BTN.Special1,
  special2: BTN.Special2,
  special3: BTN.Special3,
  special4: BTN.Special4,
  ultimate: BTN.Ultimate,
};

/** Specials that spawn a travelling projectile the CPU can zone with. */
const PROJECTILE_ABILITIES: ReadonlySet<string> = new Set([
  'solar_lance',
  'void_pulse',
  'beam',
  'projectile',
  'bomb',
]);

/** Specials whose hit window is a falling strike from above. */
const DIVE_ABILITIES: ReadonlySet<string> = new Set(['heavensfall', 'slam', 'meteor']);

/** Specials that place a delayed ground zone. */
const ZONE_ABILITIES: ReadonlySet<string> = new Set(['collapsed_space', 'zone']);

/** Legacy teleport-style ability names (roster uses the 'teleport' kind). */
export function isTeleportAbility(ability: string): boolean {
  return ability === 'teleport' || ability.includes('afterimage') || ability.includes('rift');
}

/** True when the ability spawns a projectile (used by Tracking and the book). */
export function isProjectileAbility(ability: string): boolean {
  return PROJECTILE_ABILITIES.has(ability);
}

export interface MoveHitWindow {
  readonly start: number;
  readonly end: number;
  readonly hitLevel: HitLevel;
  readonly reach: number;
  readonly maxY: number;
  readonly damage: number;
  readonly launch: boolean;
}

export interface MoveFacts {
  readonly id: string;
  readonly name: string;
  readonly kind: MoveDef['kind'];
  readonly button: MoveButton;
  readonly buttonMask: number;
  readonly input: string;
  /** Original definition, used by the AI for exact hitbox prediction. */
  readonly move: MoveDef;
  readonly startup: number;
  readonly active: number;
  readonly recovery: number;
  readonly duration: number;
  readonly cooldown: number;
  readonly cost: number;
  readonly reach: number;
  readonly maxHitY: number;
  readonly minHitY: number;
  readonly hitLevels: readonly HitLevel[];
  readonly windows: readonly MoveHitWindow[];
  readonly launch: boolean;
  readonly damage: number;
  readonly totalDamage: number;
  readonly guardDamage: number;
  /** Largest absolute Z knockback in the move (2.5D lane drift). */
  readonly knockbackZ: number;
  /**
   * Signed Z knockback of the window with the largest lane push. FighterSim
   * never damps vz, so the CPU uses this to refuse or prefer moves that would
   * push the opponent out of the shared 2.5D hit plane.
   */
  readonly knockbackZSigned: number;
  readonly ability: string;
  readonly airOk: boolean;
  readonly groundOk: boolean;
  readonly requiresDown: boolean;
  readonly requiresForward: boolean;
  readonly airAttack: boolean;
  readonly invuln?: readonly [number, number];
  readonly counterWindow?: readonly [number, number];
  readonly chain: readonly string[];
  readonly chainWindow?: readonly [number, number];
  readonly lungeDistance: number;
}

export interface MoveBook {
  readonly definitionId: string;
  readonly byId: Map<string, MoveFacts>;
  readonly normals: readonly MoveFacts[];
  readonly lightChain: readonly MoveFacts[];
  readonly heavy: MoveFacts;
  readonly forwardHeavy: MoveFacts;
  readonly downHeavy: MoveFacts;
  readonly airLight: MoveFacts;
  readonly airHeavy: MoveFacts;
  readonly specials: readonly MoveFacts[];
  readonly ultimate: MoveFacts | null;
  /** Fast, high-reaching normal used to swat jump-ins. */
  readonly antiAir: MoveFacts;
  /** Overhead normal used against crouch guard. */
  readonly overhead: MoveFacts;
  /** Low normal used against standing guard. */
  readonly low: MoveFacts;
  readonly fastestPunish: MoveFacts;
  readonly bestGuardBreak: MoveFacts;
  readonly safePoke: MoveFacts;
  readonly projectile: MoveFacts | null;
  readonly rush: MoveFacts | null;
  readonly dive: MoveFacts | null;
  readonly counter: MoveFacts | null;
  readonly teleport: MoveFacts | null;
  readonly zone: MoveFacts | null;
  readonly maxNormalReach: number;
  /** Spacing distance that keeps normals just inside their tip. */
  readonly idealRange: number;
}

function travelAt(move: MoveDef, tick: number): number {
  if (!move.lunge) return 0;
  const elapsed = Math.min(Math.max(tick - move.lunge.tick, 0), move.lunge.ticks);
  return (move.lunge.speed * elapsed) / 60;
}

function toFacts(move: MoveDef): MoveFacts {
  const windows: MoveHitWindow[] = [];
  let reach = 0;
  let maxHitY = 0;
  let minHitY = Number.POSITIVE_INFINITY;
  let damage = 0;
  let totalDamage = 0;
  let guardDamage = 0;
  let knockbackZ = 0;
  let knockbackZSigned = 0;
  let launch = false;
  const levels = new Set<HitLevel>();

  for (const hit of move.hits) {
    const travel = travelAt(move, hit.start);
    const hitReach = hit.offset[0] + hit.radius + HURTBOX_RADIUS + travel;
    reach = Math.max(reach, hitReach);
    maxHitY = Math.max(maxHitY, hit.offset[1] + hit.radius);
    minHitY = Math.min(minHitY, hit.offset[1] - hit.radius);
    damage = Math.max(damage, hit.damage);
    totalDamage += hit.damage;
    guardDamage = Math.max(guardDamage, hit.guardDamage ?? 8);
    knockbackZ = Math.max(knockbackZ, Math.abs(hit.knockback[2]));
    if (Math.abs(hit.knockback[2]) > Math.abs(knockbackZSigned)) knockbackZSigned = hit.knockback[2];
    launch = launch || hit.launch;
    levels.add(hit.hitLevel);
    windows.push({
      start: hit.start,
      end: hit.end,
      hitLevel: hit.hitLevel,
      reach: hitReach,
      maxY: hit.offset[1] + hit.radius,
      damage: hit.damage,
      launch: hit.launch,
    });
  }

  const startup = move.hits.length > 0 ? Math.min(...move.hits.map((h) => h.start)) : move.duration;
  const lastEnd = move.hits.length > 0 ? Math.max(...move.hits.map((h) => h.end)) : move.duration;
  const firstStart = move.hits.length > 0 ? Math.min(...move.hits.map((h) => h.start)) : 0;

  return {
    id: move.id,
    name: move.name,
    kind: move.kind,
    button: move.button,
    buttonMask: BUTTON_MASK[move.button],
    input: move.input,
    move,
    startup,
    active: Math.max(1, lastEnd - firstStart + 1),
    recovery: Math.max(0, move.duration - lastEnd),
    duration: move.duration,
    cooldown: move.cooldown,
    cost: move.cost,
    reach,
    maxHitY,
    minHitY: Number.isFinite(minHitY) ? minHitY : 0,
    hitLevels: [...levels],
    windows,
    launch,
    damage,
    totalDamage,
    guardDamage,
    knockbackZ,
    knockbackZSigned,
    ability: move.ability ?? '',
    airOk: move.airOk,
    groundOk: move.groundOk,
    requiresDown: move.requiresDown ?? false,
    requiresForward: move.requiresForward ?? false,
    airAttack: move.airAttack ?? false,
    invuln: move.invuln,
    counterWindow: move.counterWindow,
    chain: move.chain ?? [],
    chainWindow: move.chainWindow,
    lungeDistance: move.lunge ? (move.lunge.speed * move.lunge.ticks) / 60 : 0,
  };
}

function bestBy<T>(items: readonly T[], score: (item: T) => number): T | null {
  let best: T | null = null;
  let bestScore = Number.NEGATIVE_INFINITY;
  for (const item of items) {
    const value = score(item);
    if (value > bestScore) {
      best = item;
      bestScore = value;
    }
  }
  return best;
}

function mustGet(map: Map<string, MoveFacts>, id: string, fallback: MoveFacts): MoveFacts {
  return map.get(id) ?? fallback;
}

const BOOK_CACHE = new WeakMap<FighterDefinition, MoveBook>();

export function getMoveBook(definition: FighterDefinition): MoveBook {
  const cached = BOOK_CACHE.get(definition);
  if (cached) return cached;

  const byId = new Map<string, MoveFacts>();
  for (const move of definition.moves.values()) byId.set(move.id, toFacts(move));

  // Every definition owns at least eight normals, so these lookups are safe.
  const firstNormal = toFacts(definition.moves.values().next().value as MoveDef);
  const lightChain = definition.normalSet.lightChain.map((id) => mustGet(byId, id, firstNormal));
  const heavy = mustGet(byId, definition.normalSet.heavy, firstNormal);
  const forwardHeavy = mustGet(byId, definition.normalSet.forwardHeavy, heavy);
  const downHeavy = mustGet(byId, definition.normalSet.downHeavy, heavy);
  const airLight = mustGet(byId, definition.normalSet.airLight, lightChain[0] ?? firstNormal);
  const airHeavy = mustGet(byId, definition.normalSet.airHeavy, heavy);

  const normalIds = new Set<string>([
    ...lightChain.map((m) => m.id),
    heavy.id,
    forwardHeavy.id,
    downHeavy.id,
    airLight.id,
    airHeavy.id,
  ]);
  const normals = [...normalIds].map((id) => byId.get(id)).filter((m): m is MoveFacts => Boolean(m));

  const specials = definition.specials.map((id) => byId.get(id)).filter((m): m is MoveFacts => Boolean(m));
  const ultimate = byId.get(definition.ultimate) ?? null;
  const groundNormals = normals.filter((m) => m.groundOk && !m.airAttack);
  const startableGroundIds = new Set<string>([
    lightChain[0]?.id ?? '',
    heavy.id,
    forwardHeavy.id,
    downHeavy.id,
  ]);
  const startableGroundNormals = groundNormals.filter((m) => startableGroundIds.has(m.id));

  // Anti-air must not inject Z knockback (see AdaptiveAI.zSafe): a leaked
  // lane drift turns every later jump-in into an unhittable stalemate.
  const antiAirCandidates = startableGroundNormals.filter((m) => m.knockbackZ < 0.05);
  const antiAir =
    bestBy(
      antiAirCandidates.filter((m) => m.maxHitY >= 1.5),
      (m) => m.maxHitY * 2 - m.startup * 0.5,
    ) ??
    bestBy(antiAirCandidates, (m) => m.maxHitY - m.startup * 0.2) ??
    heavy;

  const groundOverhead = startableGroundNormals.find((m) => m.hitLevels.includes('overhead'));
  const overhead =
    groundOverhead ??
    (airHeavy.hitLevels.includes('overhead') ? airHeavy : airLight);
  const low = groundNormals.find((m) => m.hitLevels.includes('low')) ?? downHeavy;

  const fastestPunish =
    bestBy(
      startableGroundNormals.filter((m) => m.reach >= 1.15),
      (m) => -m.startup * 100 + m.damage,
    ) ?? lightChain[0] ?? heavy;

  const bestGuardBreak =
    bestBy([...startableGroundNormals, ...specials], (m) => m.guardDamage * 4 + m.damage - m.startup * 0.25) ?? heavy;

  const safePoke =
    bestBy(startableGroundNormals, (m) => m.reach * 2 - m.recovery * 0.6 - m.startup * 0.2) ??
    lightChain[0] ??
    heavy;

  const projectile = specials.find((m) => isProjectileAbility(m.ability)) ?? null;
  const rush = specials.find((m) => m.ability === 'dragon_rush' || (m.lungeDistance >= 4 && m.kind === 'special')) ?? null;
  const dive = specials.find((m) => DIVE_ABILITIES.has(m.ability)) ?? null;
  const counter = specials.find((m) => m.counterWindow !== undefined) ?? null;
  const teleport = specials.find((m) => isTeleportAbility(m.ability)) ?? null;
  const zone = specials.find((m) => ZONE_ABILITIES.has(m.ability)) ?? null;

  const maxNormalReach = normals.reduce((max, m) => Math.max(max, m.reach), 0);
  // Hover just inside the light-chain tip: far enough to whiff-punish a
  // careless poke, close enough that the jab itself connects without walking
  // into the opponent's pushbox. The 1.6 cap still leaves long-reach weapon
  // fighters (roster lights reach ~1.9) inside their own tip.
  const lightReach = lightChain[0]?.reach ?? 1.25;
  const idealRange = Math.min(Math.max(lightReach - 0.12, 1.0), 1.6);

  const book: MoveBook = {
    definitionId: definition.id,
    byId,
    normals,
    lightChain,
    heavy,
    forwardHeavy,
    downHeavy,
    airLight,
    airHeavy,
    specials,
    ultimate,
    antiAir,
    overhead,
    low,
    fastestPunish,
    bestGuardBreak,
    safePoke,
    projectile,
    rush,
    dive,
    counter,
    teleport,
    zone,
    maxNormalReach,
    idealRange,
  };

  BOOK_CACHE.set(definition, book);
  return book;
}
