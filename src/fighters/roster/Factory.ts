import type { AbilityData, AttackWindow, HitLevel, MoveDef, NormalSet } from '../../combat/MoveTypes';
import { validateMove } from '../../combat/MoveTypes';
import { FIGHT } from '../../core/constants';
import { FighterRig } from '../Rig';
import { hit, move } from '../MoveFactory';
import { movesFrom, type FighterDefinition } from '../types';
import { buildRosterClips, ROSTER_COMMON_CLIP_IDS } from './ClipFactory';
import { deriveMotionProfile, jitter, round, seededUnit, type MotionProfile } from './PoseLibrary';
import type { FighterSpec, MotionTag, NormalBlueprint, SpecialBlueprint, SpecialKind } from './Shared';

/**
 * Data factory for the 25-fighter roster.
 *
 * Inputs are pure FighterSpec objects. This module owns the translation from
 * narrative blueprints (reach/startup/damage/kind) into the deterministic
 * combat MoveDef frame data, while ClipFactory owns the corresponding
 * procedural animation. No global state and no unseeded randomness is used.
 */

export interface RosterMoveSet {
  readonly moves: Map<string, MoveDef>;
  readonly normalSet: NormalSet;
  readonly specials: readonly [string, string, string, string];
  readonly ultimate: string;
}

/* -------------------------------------------------------------------------- */
/* Tuning tables                                                              */
/* -------------------------------------------------------------------------- */

const ARCHETYPE_DAMAGE: Record<MotionProfile['archetype'], number> = {
  balanced: 1.0,
  rushdown: 1.02,
  zoner: 0.98,
  grappler: 1.1,
  weapon: 1.04,
  stand: 1.0,
  tank: 1.08,
  speed: 0.94,
  trickster: 0.98,
};

const ARCHETYPE_RECOVERY: Record<MotionProfile['archetype'], number> = {
  balanced: 1.0,
  rushdown: 0.92,
  zoner: 1.05,
  grappler: 1.1,
  weapon: 1.0,
  stand: 1.02,
  tank: 1.12,
  speed: 0.88,
  trickster: 0.95,
};

const MOTION_ACTIVE: Record<MotionTag, number> = {
  jab: 3,
  cross: 3,
  palm: 3,
  uppercut: 4,
  kick: 4,
  roundhouse: 5,
  sweep: 4,
  axeKick: 4,
  airKick: 4,
  airSlam: 4,
  weaponSlash: 4,
  weaponThrust: 3,
  greatSlash: 5,
  barrage: 5,
  grab: 4,
  whip: 5,
  cast: 4,
  stomp: 5,
};

const MOTION_RECOVERY: Record<MotionTag, number> = {
  jab: 8,
  cross: 10,
  palm: 9,
  uppercut: 13,
  kick: 13,
  roundhouse: 16,
  sweep: 12,
  axeKick: 15,
  airKick: 9,
  airSlam: 12,
  weaponSlash: 14,
  weaponThrust: 11,
  greatSlash: 18,
  barrage: 12,
  grab: 15,
  whip: 15,
  cast: 14,
  stomp: 14,
};

const MOTION_HEIGHT: Record<MotionTag, number> = {
  jab: 1.42,
  cross: 1.38,
  palm: 1.4,
  uppercut: 1.45,
  kick: 1.2,
  roundhouse: 1.32,
  sweep: 0.28,
  axeKick: 1.0,
  airKick: 1.12,
  airSlam: 0.55,
  weaponSlash: 1.35,
  weaponThrust: 1.4,
  greatSlash: 1.2,
  barrage: 1.38,
  grab: 1.3,
  whip: 1.35,
  cast: 1.35,
  stomp: 0.3,
};

const MOTION_IMPACT: Record<MotionTag, AttackWindow['impact']> = {
  jab: 'fist',
  cross: 'fist',
  palm: 'fist',
  uppercut: 'fist',
  kick: 'kick',
  roundhouse: 'kick',
  sweep: 'kick',
  axeKick: 'kick',
  airKick: 'kick',
  airSlam: 'slam',
  weaponSlash: 'slash',
  weaponThrust: 'slash',
  greatSlash: 'slash',
  barrage: 'fist',
  grab: 'heavy',
  whip: 'slash',
  cast: 'energy',
  stomp: 'slam',
};

interface SpecialTuning {
  duration: number;
  startup: number;
  damage: number;
  cost: number;
  cooldown: number;
  active: number;
  radius: number;
  reach: number;
  height: number;
  hits: number;
  spacing: number;
  speed: number;
  projectileLife: number;
  zoneRadius: number;
  zoneDelay: number;
  teleportDistance: number;
  lungeSpeed: number;
  lungeTicks: number;
}

const SPECIAL_TUNING: Record<SpecialKind, SpecialTuning> = {
  beam: { duration: 58, startup: 20, damage: 96, cost: 25, cooldown: 240, active: 4, radius: 0.36, reach: 0.95, height: 1.4, hits: 1, spacing: 4, speed: 25, projectileLife: 30, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  projectile: { duration: 52, startup: 16, damage: 78, cost: 20, cooldown: 210, active: 3, radius: 0.4, reach: 0.88, height: 1.36, hits: 1, spacing: 4, speed: 14, projectileLife: 74, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  bomb: { duration: 64, startup: 24, damage: 142, cost: 35, cooldown: 400, active: 4, radius: 0.58, reach: 0.82, height: 1.5, hits: 1, spacing: 5, speed: 9, projectileLife: 92, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  rush: { duration: 46, startup: 12, damage: 82, cost: 20, cooldown: 280, active: 2, radius: 0.42, reach: 0.92, height: 1.34, hits: 4, spacing: 4, speed: 26, projectileLife: 0, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 26, lungeTicks: 22 },
  teleport: { duration: 42, startup: 12, damage: 62, cost: 15, cooldown: 200, active: 4, radius: 0.5, reach: 0.92, height: 1.38, hits: 1, spacing: 4, speed: 0, projectileLife: 0, zoneRadius: 0, zoneDelay: 0, teleportDistance: 3.6, lungeSpeed: 0, lungeTicks: 0 },
  slam: { duration: 60, startup: 28, damage: 118, cost: 30, cooldown: 340, active: 5, radius: 1.3, reach: 1.1, height: 0.35, hits: 1, spacing: 5, speed: 0, projectileLife: 0, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 5, lungeTicks: 8 },
  zone: { duration: 58, startup: 18, damage: 96, cost: 28, cooldown: 300, active: 4, radius: 0.6, reach: 1.2, height: 0.35, hits: 1, spacing: 4, speed: 0, projectileLife: 0, zoneRadius: 1.8, zoneDelay: 32, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  counter: { duration: 40, startup: 16, damage: 58, cost: 15, cooldown: 200, active: 4, radius: 0.55, reach: 0.92, height: 1.38, hits: 1, spacing: 4, speed: 0, projectileLife: 0, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  barrage: { duration: 52, startup: 10, damage: 88, cost: 22, cooldown: 260, active: 2, radius: 0.38, reach: 0.9, height: 1.36, hits: 6, spacing: 3, speed: 20, projectileLife: 0, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 22, lungeTicks: 20 },
  grab: { duration: 44, startup: 8, damage: 98, cost: 18, cooldown: 240, active: 4, radius: 0.46, reach: 0.72, height: 1.28, hits: 2, spacing: 10, speed: 6, projectileLife: 0, zoneRadius: 0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 8, lungeTicks: 4 },
  stand: { duration: 56, startup: 12, damage: 104, cost: 28, cooldown: 300, active: 2, radius: 0.44, reach: 1.0, height: 1.34, hits: 6, spacing: 3, speed: 18, projectileLife: 0, zoneRadius: 2.0, zoneDelay: 0, teleportDistance: 0, lungeSpeed: 10, lungeTicks: 6 },
  clone: { duration: 48, startup: 14, damage: 72, cost: 20, cooldown: 240, active: 4, radius: 0.5, reach: 1.05, height: 1.34, hits: 1, spacing: 4, speed: 16, projectileLife: 40, zoneRadius: 1.2, zoneDelay: 14, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  buff: { duration: 44, startup: 12, damage: 44, cost: 20, cooldown: 360, active: 3, radius: 0.48, reach: 0.9, height: 1.34, hits: 1, spacing: 4, speed: 0, projectileLife: 0, zoneRadius: 1.4, zoneDelay: 8, teleportDistance: 0, lungeSpeed: 0, lungeTicks: 0 },
  meteor: { duration: 64, startup: 28, damage: 136, cost: 32, cooldown: 380, active: 5, radius: 1.5, reach: 1.1, height: 0.4, hits: 1, spacing: 5, speed: 10, projectileLife: 0, zoneRadius: 1.5, zoneDelay: 10, teleportDistance: 0, lungeSpeed: 7, lungeTicks: 10 },
};

const ULTIMATE_DEFAULT_DURATION: Record<FighterSpec['ultimate']['kind'], number> = {
  rush: 540,
  beam: 540,
  domain: 600,
  meteor: 600,
  stand: 600,
  barrage: 540,
};

/* -------------------------------------------------------------------------- */
/* Helpers                                                                    */
/* -------------------------------------------------------------------------- */

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

function int(value: number, min: number, max: number): number {
  return clamp(Math.round(value), min, max);
}

function v3(x: number, y: number, z: number): readonly [number, number, number] {
  return [round(x, 2), round(y, 2), round(z, 2)];
}

function paramNumber(bp: SpecialBlueprint, key: string, fallback: number): number {
  const value = bp.params?.[key];
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}

function naturalHitLevel(motion: MotionTag, index: number, airHeavy: boolean): HitLevel {
  if (motion === 'sweep' || motion === 'stomp') return 'low';
  if (airHeavy || motion === 'airSlam' || motion === 'axeKick') return 'overhead';
  if (index === 4 && (motion === 'greatSlash' || motion === 'weaponSlash')) return 'overhead';
  return 'mid';
}

function normalInput(index: number): string {
  switch (index) {
    case 0:
      return 'LIGHT';
    case 1:
      return 'LIGHT ×2';
    case 2:
      return 'LIGHT ×3';
    case 3:
      return 'HEAVY';
    case 4:
      return 'FORWARD + HEAVY';
    case 5:
      return 'DOWN + HEAVY';
    case 6:
      return 'AIR + LIGHT';
    default:
      return 'AIR + HEAVY';
  }
}

function specialInput(index: number): string {
  return ['SPECIAL I', 'SPECIAL II', 'SPECIAL III', 'SPECIAL IV'][index] ?? 'SPECIAL';
}

/* -------------------------------------------------------------------------- */
/* Normals                                                                    */
/* -------------------------------------------------------------------------- */

function buildNormal(spec: FighterSpec, index: number, profile: MotionProfile): MoveDef {
  const bp: NormalBlueprint = spec.normals[index];
  const id = `${spec.id}_n${index}`;
  const seed = `${spec.id}:normal:${index}`;
  const motion = bp.motion;
  const heavy = index === 3 || index === 4 || index === 5 || index === 7;
  const air = index === 6 || index === 7;
  const weapon = profile.weapon;

  let startup = Number.isFinite(bp.startup) ? bp.startup : heavy ? 10 : 5;
  if (profile.archetype === 'speed' || profile.archetype === 'rushdown') startup -= 1;
  if ((profile.archetype === 'tank' || profile.archetype === 'grappler') && heavy) startup += 1;
  if (weapon && (motion === 'greatSlash' || motion === 'weaponSlash' || heavy)) startup += 1;
  if (seededUnit(seed, 'startup') > 0.7) startup += 1;
  startup = int(startup, 3, 24);

  let active = MOTION_ACTIVE[motion] + (heavy ? 1 : 0) + (seededUnit(seed, 'active') > 0.55 ? 1 : 0);
  active = int(active, 3, 6);

  const recovery = int(
    MOTION_RECOVERY[motion] * ARCHETYPE_RECOVERY[profile.archetype] +
      (heavy ? 3 : 0) +
      seededUnit(seed, 'recovery') * 3 -
      (air ? 2 : 0),
    5,
    32,
  );
  const duration = startup + active + recovery;

  const damageMul = ARCHETYPE_DAMAGE[profile.archetype] * (heavy ? 1.04 : 1) * (weapon ? 1.03 : 1);
  let damage = Math.round(bp.damage * damageMul + jitter(seed, 'damage', 1.5));
  damage = int(damage, 6, 240);

  let reach = bp.reach * (weapon ? 1.06 : 1) + (profile.bulk - 1) * 0.08 + jitter(seed, 'reach', 0.015);
  reach = round(clamp(reach, 0.4, 1.55), 2);

  const radius = round(
    clamp(
      0.26 + reach * 0.26 + (heavy ? 0.05 : 0) + (motion === 'greatSlash' || motion === 'airSlam' ? 0.05 : 0) + jitter(seed, 'radius', 0.02),
      0.26,
      0.72,
    ),
    2,
  );

  const hitLevel: HitLevel = bp.hitLevel ?? naturalHitLevel(motion, index, air && index === 7);
  const height =
    motion === 'airSlam'
      ? MOTION_HEIGHT.airSlam
      : hitLevel === 'low'
        ? 0.26
        : hitLevel === 'overhead'
          ? Math.max(1.2, MOTION_HEIGHT[motion] + 0.06)
          : MOTION_HEIGHT[motion] + jitter(seed, 'height', 0.03);
  const offset: readonly [number, number, number] = [
    round(reach * 0.92 + (motion === 'sweep' ? 0.06 : 0), 2),
    round(height, 2),
    round(jitter(seed, 'side', 0.035), 2),
  ];

  const launch = bp.launch ?? (motion === 'uppercut' && (index === 2 || heavy));
  const knockdown = bp.knockdown ?? (!launch && (motion === 'airSlam' || motion === 'stomp' || (motion === 'sweep' && heavy)));
  const hitstun = int(
    bp.hitstun ?? 14 + damage * 0.18 + startup * 0.5 + (launch ? 6 : 0) + (knockdown ? 4 : 0),
    12,
    44,
  );
  const blockstun = int(hitstun * 0.5 + 4 + active * 0.4, 7, 22);
  const hitstop = int(
    bp.hitstop ?? (damage > 80 ? 8 : damage > 55 ? 6 : damage > 36 ? 5 : 4) + (heavy ? 1 : 0),
    3,
    12,
  );
  const knockdownLift = motion === 'airSlam' ? -4.5 - damage * 0.02 : motion === 'stomp' ? 1.2 : 3.8 + damage * 0.008;
  const knockback: readonly [number, number, number] = launch
    ? v3(2.4 + damage * 0.02, 8.4 + damage * 0.032, jitter(seed, 'kbz', 0.25))
    : knockdown
      ? v3(5.2 + damage * 0.018, knockdownLift, jitter(seed, 'kbz', 0.2))
      : v3(2.4 + damage * 0.026, hitLevel === 'low' ? 1.4 : 0.35, jitter(seed, 'kbz', 0.18));
  const impact = bp.impact ?? MOTION_IMPACT[motion];
  const guardDamage = heavy || hitLevel === 'overhead' ? int(damage * (weapon ? 0.26 : 0.2), 4, 36) : undefined;

  const chainStart = Math.max(1, startup - 1);
  let chain: readonly string[] | undefined;
  if (index === 0) chain = [`${spec.id}_n1`];
  else if (index === 1) chain = [`${spec.id}_n2`, `${spec.id}_n3`];
  else if (index === 2) chain = [`${spec.id}_n3`, `${spec.id}_n4`];
  else if (index === 3) chain = [`${spec.id}_n4`];
  else if (index === 6) chain = [`${spec.id}_n7`];

  let lunge: MoveDef['lunge'];
  if (index === 4) {
    lunge = { tick: Math.max(1, startup - 4), speed: round(7.2 + profile.aggression * 3.4, 1), ticks: 7 };
  } else if (index === 3 && profile.archetype !== 'zoner' && profile.archetype !== 'stand') {
    lunge = { tick: Math.max(1, startup - 4), speed: round(3.8 + profile.aggression * 2.2, 1), ticks: 4 };
  } else if (index <= 2 && (profile.archetype === 'rushdown' || profile.archetype === 'speed' || weapon)) {
    lunge = { tick: Math.max(1, startup - 2), speed: round(2.4 + profile.aggression * 1.6, 1), ticks: 3 };
  } else if (index === 5) {
    lunge = { tick: Math.max(1, startup - 3), speed: 4.6, ticks: 4 };
  } else if (index === 7) {
    lunge = { tick: Math.max(1, startup - 2), speed: 2.2, ticks: 3, vertical: -4.5 };
  }

  return move({
    id,
    name: bp.name,
    kind: 'normal',
    button: index <= 2 || index === 6 ? 'light' : 'heavy',
    input: normalInput(index),
    duration,
    hits: [
      hit({
        id: `${id}_hit`,
        start: startup,
        end: startup + active - 1,
        offset,
        radius,
        damage,
        hitLevel,
        hitstun,
        blockstun,
        hitstop,
        knockback,
        launch,
        groundBounce: knockdown,
        impact,
        ...(guardDamage !== undefined ? { guardDamage } : {}),
        punishBonus: weapon ? 2 : 1,
      }),
    ],
    cost: 0,
    cooldown: 0,
    chain,
    chainWindow: chain ? [chainStart, duration] : undefined,
    lunge,
    groundOk: !air,
    airOk: air,
    requiresDown: index === 5,
    requiresForward: index === 4,
    airAttack: air,
    animation: `${spec.id}_anim_n${index}`,
    description: bp.description,
    hiddenCooldown: true,
    ...(index === 3 ? { cameraPunch: 0.6 } : index === 4 ? { cameraPunch: 0.5 } : index === 7 ? { cameraPunch: 0.55 } : index === 2 ? { cameraPunch: 0.35 } : {}),
  });
}

/* -------------------------------------------------------------------------- */
/* Specials                                                                   */
/* -------------------------------------------------------------------------- */

function specialAbilityData(
  spec: FighterSpec,
  bp: SpecialBlueprint,
  kind: SpecialKind,
  totalDamage: number,
  hitCount: number,
  tuning: SpecialTuning,
  radius: number,
  profile: MotionProfile,
): AbilityData {
  const paramRadius = paramNumber(bp, 'radius', 0);
  const abilityRadius =
    paramRadius > 0
      ? paramRadius
      : kind === 'slam'
        ? Math.max(1.2, radius)
        : kind === 'meteor'
          ? Math.max(1.4, radius)
          : kind === 'zone' || kind === 'stand'
            ? 1.8 + profile.aggression * 0.3
            : radius;
  return {
    kind,
    element: bp.element,
    damage: totalDamage,
    speed: tuning.speed,
    radius: round(abilityRadius, 2),
    projectileLife: kind === 'beam' || kind === 'projectile' || kind === 'bomb' || kind === 'clone' ? tuning.projectileLife : 0,
    zoneRadius: kind === 'zone' || kind === 'clone' || kind === 'buff' || kind === 'stand' ? round(paramNumber(bp, 'zoneRadius', tuning.zoneRadius || 1.4), 2) : 0,
    zoneDelay: kind === 'zone' || kind === 'clone' || kind === 'buff' || kind === 'stand' ? int(paramNumber(bp, 'zoneDelay', tuning.zoneDelay), 4, 72) : 0,
    teleportDistance: kind === 'teleport' ? round(paramNumber(bp, 'distance', tuning.teleportDistance || 3.2), 2) : 0,
    color: spec.style.energy,
    accent: spec.style.accent,
    hits: hitCount,
    variant: `${bp.element}:${kind}`,
  };
}

function buildSpecialHitWindow(
  id: string,
  start: number,
  end: number,
  reach: number,
  height: number,
  radius: number,
  damage: number,
  hitLevel: HitLevel,
  impact: AttackWindow['impact'],
  options: { launch?: boolean; knockdown?: boolean; hitstun?: number; hitstop?: number; blockstun?: number } = {},
): AttackWindow {
  return hit({
    id,
    start,
    end,
    offset: [round(reach, 2), round(height, 2), 0],
    radius: round(radius, 2),
    damage,
    hitLevel,
    hitstun: options.hitstun ?? (options.launch ? 28 : options.knockdown ? 30 : 20),
    blockstun: options.blockstun ?? (options.launch ? 14 : 10),
    hitstop: options.hitstop ?? 6,
    knockback: options.launch ? v3(4.2, 9.5, 0) : options.knockdown ? v3(6.5, 5.2, 0) : v3(3.2, 0.4, 0),
    launch: options.launch ?? false,
    groundBounce: Boolean(options.knockdown),
    impact,
  });
}

function buildSpecial(spec: FighterSpec, index: number, profile: MotionProfile): MoveDef {
  const bp = spec.specials[index];
  const kind = bp.kind;
  const tuning = SPECIAL_TUNING[kind];
  const id = `${spec.id}_s${index}`;
  const seed = `${spec.id}:special:${index}`;

  const startup = int(bp.startup ?? tuning.startup, 6, 34);
  const durationJitter = seededUnit(seed, 'duration') > 0.55 ? 1 : seededUnit(seed, 'duration2') > 0.8 ? 2 : 0;
  let duration = int((bp.duration ?? tuning.duration) + durationJitter, 40, 70);
  if (duration < startup + 12) duration = Math.min(70, startup + 14);
  const impact = Math.min(startup, duration - 8);
  const totalDamage = int(
    bp.damage ?? tuning.damage * ARCHETYPE_DAMAGE[profile.archetype] * (profile.weapon ? 1.02 : 1),
    0,
    260,
  );
  const cost = int(bp.cost ?? tuning.cost, 10, 85);
  const cooldown = int(bp.cooldown ?? tuning.cooldown, 60, 900);
  const hitCount = int(paramNumber(bp, 'hits', tuning.hits), 1, 7);
  const spacing = tuning.spacing;
  const active = tuning.active;
  const reachJ = round(clamp(tuning.reach + jitter(seed, 'reach', 0.035), 0.55, 1.45), 2);
  const heightJ = round(clamp(tuning.height + jitter(seed, 'height', 0.04), 0.25, 1.55), 2);
  const lungeSpeedJ = round(tuning.lungeSpeed + jitter(seed, 'lunge', 0.8), 2);
  if (kind === 'rush' || kind === 'barrage' || kind === 'stand') {
    const plannedCount = int(hitCount, 3, 7);
    const needed = impact + (plannedCount - 1) * spacing + 5;
    if (needed > duration) duration = Math.min(70, needed);
  }

  const hits: AttackWindow[] = [];
  let lunge: MoveDef['lunge'];
  let invuln: readonly [number, number] | undefined;
  let counterWindow: readonly [number, number] | undefined;

  const closeRadius = round(clamp(tuning.radius * 0.85 + profile.aggression * 0.08 + jitter(seed, 'close-radius', 0.025), 0.28, 0.65), 2);
  const bigRadius = round(clamp(tuning.radius + jitter(seed, 'impact-radius', 0.045), 0.34, 1.8), 2);

  if (kind === 'beam' || kind === 'projectile' || kind === 'bomb') {
    hits.push(
      buildSpecialHitWindow(
        `${id}_muzzle`,
        impact,
        Math.min(duration - 2, impact + active - 1),
        reachJ,
        heightJ,
        closeRadius,
        Math.max(6, Math.round(totalDamage * 0.16)),
        'mid',
        'energy',
        { hitstun: 18, hitstop: 7, blockstun: 11 },
      ),
    );
  } else if (kind === 'rush' || kind === 'barrage' || kind === 'stand') {
    const count = int(hitCount, 3, 7);
    const perHit = Math.max(4, Math.round((totalDamage * 0.55) / Math.max(1, count - 1)));
    for (let i = 0; i < count; i++) {
      const isFinal = i === count - 1;
      const start = Math.min(duration - 6, impact + i * spacing);
      const damage = isFinal ? Math.max(perHit + 4, totalDamage - perHit * (count - 1)) : perHit;
      hits.push(
        buildSpecialHitWindow(
          `${id}_hit${i}`,
          start,
          start + (isFinal ? 3 : Math.min(2, active - 1)),
          reachJ + i * 0.03,
          heightJ + (i % 2 === 0 ? 0.03 : -0.02),
          closeRadius + (isFinal ? 0.12 : 0),
          damage,
          'mid',
          isFinal ? (profile.weapon ? 'slash' : 'heavy') : 'fist',
          isFinal
            ? { launch: kind === 'rush', knockdown: kind === 'barrage' || kind === 'stand', hitstun: 30, hitstop: 9, blockstun: 15 }
            : { hitstun: 14, hitstop: 3, blockstun: 7 },
        ),
      );
    }
    lunge = { tick: Math.max(1, impact - 4), speed: round(lungeSpeedJ + profile.aggression * 4, 1), ticks: tuning.lungeTicks };
  } else if (kind === 'grab') {
    const firstDamage = Math.max(4, Math.round(totalDamage * 0.3));
    const throwDamage = Math.max(firstDamage, totalDamage - firstDamage);
    hits.push(
      buildSpecialHitWindow(`${id}_grab`, impact, impact + 2, reachJ, heightJ, closeRadius, firstDamage, 'mid', 'heavy', {
        hitstun: 18,
        hitstop: 5,
        blockstun: 9,
      }),
    );
    hits.push(
      buildSpecialHitWindow(
        `${id}_throw`,
        Math.min(duration - 5, impact + 10),
        Math.min(duration - 2, impact + 13),
        reachJ + 0.15,
        0.9,
        closeRadius + 0.1,
        throwDamage,
        'overhead',
        'slam',
        { knockdown: true, hitstun: 32, hitstop: 10, blockstun: 16 },
      ),
    );
    lunge = { tick: Math.max(1, impact - 2), speed: 8, ticks: 4 };
  } else {
    const hitLevel: HitLevel = kind === 'slam' || kind === 'meteor' ? 'overhead' : kind === 'counter' ? 'mid' : kind === 'zone' ? 'low' : 'mid';
    const isRangedZone = kind === 'zone' || kind === 'clone' || kind === 'buff';
    const damage = isRangedZone ? Math.max(8, Math.round(totalDamage * 0.22)) : Math.max(4, totalDamage);
    const radius = kind === 'slam' || kind === 'meteor' ? bigRadius : kind === 'zone' || kind === 'buff' ? closeRadius + 0.2 : bigRadius;
    hits.push(
      buildSpecialHitWindow(
        `${id}_impact`,
        impact,
        Math.min(duration - 2, impact + active - 1),
        reachJ,
        heightJ,
        radius,
        damage,
        hitLevel,
        kind === 'teleport' ? (profile.weapon ? 'slash' : 'heavy') : kind === 'slam' || kind === 'meteor' ? 'slam' : kind === 'buff' || kind === 'clone' ? 'energy' : 'energy',
        kind === 'slam' || kind === 'meteor' || kind === 'teleport'
          ? { launch: kind === 'teleport', knockdown: kind === 'slam' || kind === 'meteor', hitstun: 32, hitstop: 10, blockstun: 17 }
          : { hitstun: 22, hitstop: 7, blockstun: 11 },
      ),
    );
    if (kind === 'slam' || kind === 'meteor') {
      lunge = { tick: 4, speed: round(6 + jitter(seed, 'dive-speed', 0.7), 1), ticks: 8, vertical: kind === 'meteor' ? 14.5 : 15.5 };
    }
  }

  if (kind === 'teleport') {
    invuln = [Math.max(2, impact - 8), Math.max(3, impact - 2)];
    lunge = undefined;
  }
  if (kind === 'counter') {
    counterWindow = [4, Math.max(6, impact - 2)];
  }
  if (kind === 'zone') {
    lunge = undefined;
  }

  const hitCountActual = hits.length;
  const abilityData = specialAbilityData(spec, bp, kind, totalDamage, hitCountActual, tuning, bigRadius, profile);

  return move({
    id,
    name: bp.name,
    kind: 'special',
    button: `special${index + 1}` as MoveDef['button'],
    input: specialInput(index),
    duration,
    hits,
    cost,
    cooldown,
    lunge,
    groundOk: true,
    airOk: kind === 'beam' || kind === 'projectile' || kind === 'teleport' || kind === 'barrage',
    invuln,
    counterWindow,
    ability: kind,
    abilityData,
    animation: `${spec.id}_anim_s${index}`,
    description: bp.description,
    cameraPunch: kind === 'slam' || kind === 'meteor' || kind === 'bomb' ? 0.8 : kind === 'beam' ? 0.6 : 0.35,
  });
}

/* -------------------------------------------------------------------------- */
/* Ultimate                                                                   */
/* -------------------------------------------------------------------------- */

function buildUltimate(spec: FighterSpec, profile: MotionProfile): MoveDef {
  const id = `${spec.id}_ult`;
  const duration = int(spec.ultimate.duration ?? ULTIMATE_DEFAULT_DURATION[spec.ultimate.kind], 480, 660);
  const finalTick = int(duration * (0.58 + seededUnit(spec.id, 'ult-tick') * 0.08), 280, duration - 40);
  const damage = int(1000 * (spec.ultimate.damageMultiplier ?? 0.37), 280, 520);
  const abilityData: AbilityData = {
    kind: 'ultimate',
    element: spec.ultimate.element,
    damage,
    speed: 0,
    radius: round(0.6 + profile.bulk * 0.1, 2),
    projectileLife: 0,
    zoneRadius: 0,
    zoneDelay: 0,
    teleportDistance: 0,
    color: spec.style.energy,
    accent: spec.style.accent,
    hits: 1,
    variant: spec.ultimate.kind,
  };
  return move({
    id,
    name: spec.ultimate.name,
    kind: 'ultimate',
    button: 'ultimate',
    input: 'ULTIMATE',
    duration,
    hits: [
      hit({
        id: `${id}_cinematic`,
        start: finalTick,
        end: finalTick,
        offset: [0.2, 1.25, 0],
        radius: 0.6,
        damage,
        hitLevel: 'unblockable',
        hitstun: 90,
        blockstun: 40,
        hitstop: 14,
        knockback: v3(12, 8, 0),
        launch: true,
        impact: 'ultimate',
      }),
    ],
    cost: FIGHT.ultimateCost,
    cooldown: FIGHT.ultimateCooldown,
    groundOk: true,
    airOk: true,
    ability: 'ultimate',
    abilityData,
    animation: `${spec.id}_ult_finish`,
    description: spec.ultimate.description,
    cameraPunch: 1,
  });
}

/* -------------------------------------------------------------------------- */
/* Public move set / fighter                                                  */
/* -------------------------------------------------------------------------- */

export function buildRosterMoves(spec: FighterSpec): RosterMoveSet {
  const profile = deriveMotionProfile(spec);
  const moves: MoveDef[] = [];
  for (let i = 0; i < 8; i++) moves.push(buildNormal(spec, i, profile));
  for (let i = 0; i < 4; i++) moves.push(buildSpecial(spec, i, profile));
  moves.push(buildUltimate(spec, profile));
  const normalSet: NormalSet = {
    lightChain: [`${spec.id}_n0`, `${spec.id}_n1`, `${spec.id}_n2`],
    heavy: `${spec.id}_n3`,
    forwardHeavy: `${spec.id}_n4`,
    downHeavy: `${spec.id}_n5`,
    airLight: `${spec.id}_n6`,
    airHeavy: `${spec.id}_n7`,
  };
  return {
    moves: movesFrom(moves),
    normalSet,
    specials: [`${spec.id}_s0`, `${spec.id}_s1`, `${spec.id}_s2`, `${spec.id}_s3`],
    ultimate: `${spec.id}_ult`,
  };
}

export function buildRosterFighter(spec: FighterSpec): FighterDefinition {
  const profile = deriveMotionProfile(spec);
  const moveSet = buildRosterMoves(spec);
  const clips = buildRosterClips(spec, moveSet.moves, profile);
  const ultimateName = spec.ultimate.name;
  return {
    id: spec.id,
    name: spec.name,
    epithet: spec.epithet,
    title: spec.title,
    archetype: spec.archetype,
    bio: spec.bio,
    quote: spec.quote,
    universe: spec.universe,
    rosterSpec: spec,
    style: spec.style,
    stats: spec.stats,
    normalSet: moveSet.normalSet,
    moves: moveSet.moves,
    specials: moveSet.specials,
    ultimate: moveSet.ultimate,
    transformName: spec.forms[0]?.name ?? 'LIMIT BREAK',
    transformTag: 'Limit Break',
    ultimateName,
    theme: {
      primary: spec.style.primary,
      secondary: spec.style.secondary,
      glow: spec.style.energy,
      css: spec.id,
    },
    clips,
    forms: spec.forms,
    // Forms drive hair-length silhouette work and the form/stand layer.
    buildRig: () => new FighterRig(spec.style, { forms: spec.forms, universe: spec.universe }),
  };
}

/* -------------------------------------------------------------------------- */
/* Validation                                                                 */
/* -------------------------------------------------------------------------- */

/**
 * Structural validation for roster definitions. Returns human-readable errors
 * instead of throwing so tools/tests can report every problem at once.
 */
export function validateRosterFighter(def: FighterDefinition): string[] {
  const errors: string[] = [];
  const normalIds = [...def.moves.values()].filter((m) => m.kind === 'normal').map((m) => m.id);
  const specialIds = [...def.moves.values()].filter((m) => m.kind === 'special').map((m) => m.id);
  const ultimates = [...def.moves.values()].filter((m) => m.kind === 'ultimate').map((m) => m.id);

  if (normalIds.length !== 8) errors.push(`${def.id}: expected 8 normals, found ${normalIds.length}`);
  if (specialIds.length !== 4) errors.push(`${def.id}: expected 4 specials, found ${specialIds.length}`);
  if (ultimates.length !== 1) errors.push(`${def.id}: expected 1 ultimate, found ${ultimates.length}`);
  if (def.specials.length !== 4) errors.push(`${def.id}: specials tuple must have 4 ids`);
  if (def.specials.some((id) => !def.moves.has(id))) errors.push(`${def.id}: specials tuple references a missing move`);
  if (!def.moves.has(def.ultimate)) errors.push(`${def.id}: ultimate id missing from moves`);

  const setIds = [...def.normalSet.lightChain, def.normalSet.heavy, def.normalSet.forwardHeavy, def.normalSet.downHeavy, def.normalSet.airLight, def.normalSet.airHeavy];
  if (setIds.length !== 8 || new Set(setIds).size !== 8) errors.push(`${def.id}: normalSet must contain 8 unique ids`);
  for (const id of setIds) {
    const move = def.moves.get(id);
    if (!move) errors.push(`${def.id}: normalSet references missing move ${id}`);
    else if (move.kind !== 'normal') errors.push(`${def.id}: normalSet entry ${id} is not a normal`);
  }

  for (const common of ROSTER_COMMON_CLIP_IDS) {
    if (!def.clips.has(common)) errors.push(`${def.id}: missing common clip ${common}`);
  }

  for (const [id, move] of def.moves) {
    for (const error of validateMove(move)) errors.push(error);
    if (!def.clips.has(move.animation)) errors.push(`${def.id}/${id}: missing animation ${move.animation}`);
    for (const target of move.chain ?? []) {
      if (!def.moves.has(target)) errors.push(`${def.id}/${id}: chain target ${target} missing`);
    }
    if (move.kind === 'special' && !move.abilityData) errors.push(`${def.id}/${id}: special missing abilityData`);
    if (move.kind === 'ultimate' && move.ability !== 'ultimate') errors.push(`${def.id}/${id}: ultimate ability must be 'ultimate'`);
  }

  if (ultimates.length === 1) {
    const ult = def.moves.get(ultimates[0]);
    if (ult && !def.clips.has(ult.animation)) errors.push(`${def.id}: ultimate animation missing`);
  }
  if (!def.clips.has(`${def.id}_ult_charge`) || !def.clips.has(`${def.id}_ult_barrage`) || !def.clips.has(`${def.id}_ult_finish`)) {
    errors.push(`${def.id}: ultimate cinematic clips incomplete`);
  }
  return errors;
}

/** Convenience for tools: build + validate without touching the renderer. */
export function buildAndValidateRosterFighter(spec: FighterSpec): { fighter: FighterDefinition; errors: readonly string[] } {
  const fighter = buildRosterFighter(spec);
  return { fighter, errors: validateRosterFighter(fighter) };
}

/** Re-export for coordinator tests that need the raw naming contract. */
export type { SpecialKind };
