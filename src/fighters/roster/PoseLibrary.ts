import type { PartialPose } from '../../animation/types';
import { BONE_NAMES } from '../../animation/types';
import type { RigStyle } from '../Rig';
import type { FighterSpec, MotionTag, RosterArchetype, SpecialKind } from './Shared';

/**
 * Procedural pose library for roster fighters.
 *
 * The goal is silhouette first, frame data second: every archetype gets its own
 * stance width, guard height, head carriage and cloth/hair lag, and every move
 * tag gets a purpose-built anticipation/contact/follow-through pose. Poses are
 * authored as partials; the animation compiler fills unspecified bones from
 * BASE_POSE, exactly like the handcrafted fighters.
 *
 * All variation is seeded from the fighter id, never random, so two builds of
 * the same spec produce byte-identical clips.
 */

export type Vec3 = readonly [number, number, number];

export interface MotionProfile {
  readonly id: string;
  readonly archetype: RosterArchetype;
  readonly style: RigStyle;
  readonly stanceWidth: number;
  readonly stanceDrop: number;
  readonly armHeight: number;
  readonly guardHeight: number;
  readonly bounce: number;
  readonly lean: number;
  readonly headCarry: number;
  readonly aggression: number;
  readonly bulk: number;
  readonly weapon: boolean;
  readonly weaponHand: 'L' | 'R' | 'both';
  readonly dualWeapon: boolean;
  readonly hairFlow: number;
  readonly clothFlow: number;
  readonly sashFlow: number;
  readonly idleTicks: number;
  readonly weaponMetal: string;
  readonly seed: number;
}

export interface PoseFrame {
  readonly pose: PartialPose;
  readonly rootY: number;
}

export interface StrikePoses {
  readonly stance: PartialPose;
  readonly windup: PartialPose;
  readonly contact: PartialPose;
  readonly follow: PartialPose;
  readonly end: PartialPose;
  readonly windupRoot: number;
  readonly contactRoot: number;
  readonly followRoot: number;
  readonly endRoot: number;
}

/* -------------------------------------------------------------------------- */
/* Deterministic hashing                                                      */
/* -------------------------------------------------------------------------- */

export function hashString(value: string): number {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < value.length; i++) {
    h ^= value.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

/** Stable 32-bit avalanche hash, used as a tiny deterministic PRNG. */
export function hash32(value: number): number {
  let x = value >>> 0;
  x = Math.imul(x ^ (x >>> 16), 0x7feb352d);
  x = Math.imul(x ^ (x >>> 15), 0x846ca68b);
  x ^= x >>> 16;
  return x >>> 0;
}

export function seededUnit(seed: string | number, salt: number | string = 0): number {
  const base = typeof seed === 'number' ? seed : hashString(seed);
  const extra = typeof salt === 'number' ? Math.imul(salt + 1, 0x9e3779b1) : hashString(salt);
  return hash32(base ^ extra) / 4294967296;
}

/** Signed jitter in degrees (or root units), deterministic for seed+salt. */
export function jitter(seed: string, salt: number | string, amount = 1): number {
  return (seededUnit(seed, salt) * 2 - 1) * amount;
}

export function round(value: number, digits = 2): number {
  const p = 10 ** digits;
  return Math.round(value * p) / p;
}

/* -------------------------------------------------------------------------- */
/* Profile derivation                                                         */
/* -------------------------------------------------------------------------- */

interface ArchetypeTuning {
  width: number;
  drop: number;
  arm: number;
  guard: number;
  bounce: number;
  lean: number;
  head: number;
  aggression: number;
}

const ARCHETYPE_TUNING: Record<RosterArchetype, ArchetypeTuning> = {
  balanced: { width: 7.0, drop: -0.03, arm: 1.0, guard: 1.0, bounce: 0.036, lean: -6, head: 0.5, aggression: 0.56 },
  rushdown: { width: 7.7, drop: -0.045, arm: 1.08, guard: 1.04, bounce: 0.052, lean: -9, head: -1.0, aggression: 0.8 },
  zoner: { width: 6.4, drop: -0.03, arm: 0.94, guard: 1.13, bounce: 0.028, lean: -4, head: 1.5, aggression: 0.36 },
  grappler: { width: 9.4, drop: -0.085, arm: 0.8, guard: 0.86, bounce: 0.024, lean: -10, head: 2.2, aggression: 0.64 },
  weapon: { width: 7.4, drop: -0.04, arm: 1.02, guard: 1.0, bounce: 0.036, lean: -6, head: 0.0, aggression: 0.68 },
  stand: { width: 7.1, drop: -0.03, arm: 0.9, guard: 0.95, bounce: 0.042, lean: -2, head: -2.0, aggression: 0.58 },
  tank: { width: 9.1, drop: -0.075, arm: 0.86, guard: 0.96, bounce: 0.02, lean: -11, head: 3.0, aggression: 0.5 },
  speed: { width: 5.9, drop: -0.02, arm: 1.05, guard: 1.16, bounce: 0.062, lean: -10, head: -1.2, aggression: 0.84 },
  trickster: { width: 7.9, drop: -0.04, arm: 0.96, guard: 0.9, bounce: 0.047, lean: -3, head: -3.0, aggression: 0.62 },
};

const HAIR_FLOW: Record<RigStyle['hairType'], number> = {
  spiky: 0.45,
  swept: 0.7,
  upright: 0.58,
  long: 1.15,
  pompadour: 0.64,
  wild: 0.95,
  bald: 0.12,
  short: 0.32,
  ponytail: 0.82,
  flame: 1.0,
};

const CLOTH_FLOW: Record<RigStyle['outfit'], number> = {
  gi: 0.78,
  coat: 1.2,
  armor: 0.38,
  vest: 0.52,
  shihakusho: 1.02,
  captain: 1.15,
  suit: 1.08,
  school: 1.0,
  akatsuki: 1.12,
  pirate: 1.04,
};

export function deriveMotionProfile(spec: FighterSpec): MotionProfile {
  const base = ARCHETYPE_TUNING[spec.archetype];
  const bulk = Math.min(1.3, Math.max(0.84, spec.style.bulk ?? 1));
  const weapon = spec.style.weapon !== undefined && spec.style.weapon !== 'none';
  const seed = hashString(spec.id);
  const r = (salt: string, amount: number) => jitter(spec.id, salt, amount);
  const widthScale = 0.92 + bulk * 0.08;
  const weaponHand: 'L' | 'R' | 'both' =
    spec.style.weapon === 'threeSwords' ? 'both' : spec.style.weapon === 'staff' || spec.style.weapon === 'gunbai' ? 'both' : 'R';
  return {
    id: spec.id,
    archetype: spec.archetype,
    style: spec.style,
    stanceWidth: round(base.width * widthScale + (weapon ? 0.35 : 0) + r('stance-width', 0.35), 2),
    stanceDrop: round(base.drop + (bulk - 1) * -0.05 + r('stance-drop', 0.012), 3),
    armHeight: round(base.arm * (1.02 - (bulk - 1) * 0.16), 3),
    guardHeight: round(base.guard + (weapon ? 0.04 : 0) + r('guard-height', 0.03), 3),
    bounce: round(base.bounce * (0.9 + seededUnit(spec.id, 'bounce') * 0.25), 4),
    lean: round(base.lean + r('lean', 1.2), 2),
    headCarry: round(base.head + r('head', 0.7), 2),
    aggression: round(Math.min(0.95, Math.max(0.2, base.aggression + r('aggression', 0.05))), 3),
    bulk,
    weapon,
    weaponHand,
    dualWeapon: spec.style.weapon === 'threeSwords',
    hairFlow: round(HAIR_FLOW[spec.style.hairType] * (0.86 + seededUnit(spec.id, 'hair') * 0.28), 3),
    clothFlow: round(CLOTH_FLOW[spec.style.outfit] * (0.88 + seededUnit(spec.id, 'cloth') * 0.24), 3),
    sashFlow: round((spec.style.outfit === 'gi' ? 1 : 0.55) * (0.9 + seededUnit(spec.id, 'sash') * 0.2), 3),
    idleTicks: 150 + Math.floor(seededUnit(spec.id, 'idle-ticks') * 43),
    weaponMetal: spec.style.weaponMetal ?? spec.style.accent,
    seed,
  };
}

/* -------------------------------------------------------------------------- */
/* Pose helpers                                                               */
/* -------------------------------------------------------------------------- */

export function applyJitter(pose: PartialPose, seed: string, amount = 1.1): PartialPose {
  const out: PartialPose = {};
  for (const bone of BONE_NAMES) {
    const value = pose[bone];
    if (!value) continue;
    out[bone] = [
      round(value[0] + jitter(seed, `${bone}:x`, amount), 2),
      round(value[1] + jitter(seed, `${bone}:y`, amount * 0.75), 2),
      round(value[2] + jitter(seed, `${bone}:z`, amount * 0.75), 2),
    ];
  }
  return out;
}

export function mergePose(base: PartialPose, patch: PartialPose): PartialPose {
  return { ...base, ...patch };
}

export function blendPoses(a: PartialPose, b: PartialPose, t: number): PartialPose {
  const k = Math.min(1, Math.max(0, t));
  const out: PartialPose = {};
  for (const bone of BONE_NAMES) {
    const av = a[bone];
    const bv = b[bone];
    if (!av && !bv) continue;
    if (!av) {
      out[bone] = bv;
      continue;
    }
    if (!bv) {
      out[bone] = av;
      continue;
    }
    out[bone] = [
      round(av[0] + (bv[0] - av[0]) * k, 2),
      round(av[1] + (bv[1] - av[1]) * k, 2),
      round(av[2] + (bv[2] - av[2]) * k, 2),
    ];
  }
  return out;
}

/**
 * Mirror across the fighter's sagittal plane. Swaps the L/R chains and flips
 * yaw/roll so barrage alternation reads as two different arms instead of a
 * repeated one-arm loop.
 */
export function mirrorPose(pose: PartialPose): PartialPose {
  const out: PartialPose = {};
  for (const bone of BONE_NAMES) {
    let target: (typeof BONE_NAMES)[number] = bone;
    if (bone.endsWith('L')) target = `${bone.slice(0, -1)}R` as typeof bone;
    else if (bone.endsWith('R')) target = `${bone.slice(0, -1)}L` as typeof bone;
    const value = pose[bone];
    if (!value) continue;
    out[target] = [value[0], -value[1], -value[2]];
  }
  return out;
}

export function sampleTrack(
  phase: number,
  keys: ReadonlyArray<{ at: number; pose: PartialPose; rootY: number }>,
): PoseFrame {
  if (keys.length === 0) return { pose: {}, rootY: 0 };
  const p = Math.min(1, Math.max(0, phase));
  let a = keys[0];
  let b = keys[keys.length - 1];
  for (let i = 0; i < keys.length - 1; i++) {
    if (p >= keys[i].at && p <= keys[i + 1].at) {
      a = keys[i];
      b = keys[i + 1];
      break;
    }
  }
  const span = b.at - a.at;
  const t = span <= 0 ? 0 : (p - a.at) / span;
  return {
    pose: blendPoses(a.pose, b.pose, t),
    rootY: round(a.rootY + (b.rootY - a.rootY) * t, 3),
  };
}

/* -------------------------------------------------------------------------- */
/* Base stance                                                                */
/* -------------------------------------------------------------------------- */

export function stanceFor(profile: MotionProfile, variant = 0, tone = 'neutral'): PartialPose {
  const w = profile.stanceWidth + variant * 0.28;
  const bulkKnee = 14 + (profile.bulk - 1) * 10;
  const weapon = profile.weapon;
  let arms: PartialPose;

  if (weapon) {
    if (profile.weaponHand === 'both') {
      arms = {
        upperArmR: [-38 - profile.aggression * 6, -4, -24],
        lowerArmR: [-76, 0, 16],
        handR: [-18, 0, -4],
        upperArmL: [-36 - profile.aggression * 4, 4, 22],
        lowerArmL: [-80, 0, -18],
        handL: [-14, 0, 4],
      };
    } else {
      arms = {
        upperArmR: [-34 - profile.aggression * 7, -5, -25],
        lowerArmR: [-73, 0, 17],
        handR: [-20, 0, -3],
        upperArmL: [-16, 6, 25],
        lowerArmL: [-64, 0, -17],
        handL: [10, 0, 0],
      };
    }
  } else {
    switch (profile.archetype) {
      case 'rushdown':
        arms = {
          upperArmR: [-34, 0, -20],
          lowerArmR: [-62, 0, 12],
          upperArmL: [-12, 0, 26],
          lowerArmL: [-52, 0, -18],
          handL: [10, 0, 0],
          handR: [12, 0, 0],
        };
        break;
      case 'zoner':
        arms = {
          upperArmR: [-44, 0, -15],
          lowerArmR: [-48, 0, 10],
          upperArmL: [-34, 8, 22],
          lowerArmL: [-86, 0, -20],
          handL: [8, 0, 0],
          handR: [6, 0, 0],
        };
        break;
      case 'grappler':
        arms = {
          upperArmR: [-10, 0, -35],
          lowerArmR: [-56, 0, 24],
          upperArmL: [-8, 0, 35],
          lowerArmL: [-56, 0, -24],
          handL: [15, 0, 8],
          handR: [15, 0, -8],
        };
        break;
      case 'stand':
        arms = {
          upperArmL: [-50, 18, 26],
          lowerArmL: [-98, 0, -42],
          handL: [8, 0, -18],
          upperArmR: [-8, -6, -22],
          lowerArmR: [-38, 0, 10],
          handR: [12, 0, 0],
        };
        break;
      case 'tank':
        arms = {
          upperArmR: [-20, 0, -28],
          lowerArmR: [-82, 0, 18],
          upperArmL: [-18, 0, 28],
          lowerArmL: [-80, 0, -18],
          handL: [12, 0, 0],
          handR: [12, 0, 0],
        };
        break;
      case 'speed':
        arms = {
          upperArmR: [-18, 0, -18],
          lowerArmR: [-54, 0, 10],
          upperArmL: [-12, 0, 18],
          lowerArmL: [-48, 0, -10],
          handL: [8, 0, 0],
          handR: [8, 0, 0],
        };
        break;
      case 'trickster':
        arms = {
          upperArmR: [-30, -8, -24],
          lowerArmR: [-68, 0, 14],
          upperArmL: [-6, 10, 30],
          lowerArmL: [-42, 0, -20],
          handL: [5, 0, -10],
          handR: [15, 0, 0],
        };
        break;
      case 'balanced':
      default:
        arms = {
          upperArmR: [-26, 0, -20],
          lowerArmR: [-68, 0, 12],
          upperArmL: [-14, 0, 23],
          lowerArmL: [-60, 0, -16],
          handL: [10, 0, 0],
          handR: [12, 0, 0],
        };
        break;
    }
  }

  const guardBend = profile.guardHeight;
  const weaponLift = weapon ? 4 : 0;
  const pose: PartialPose = {
    hips: [0, variant * 1.2, 0],
    spine: [profile.lean + 2 + profile.headCarry * 0.4, variant * 0.8, 0],
    chest: [3 + profile.headCarry * 0.3, -variant * 0.5, 0],
    neck: [0, 0, 0],
    head: [1 + profile.headCarry, profile.headCarry * -1.6 + variant * 0.6, profile.archetype === 'trickster' ? -4 : profile.headCarry * 0.4],
    ...arms,
    lowerArmL: [-Math.abs(arms.lowerArmL?.[0] ?? 60) * guardBend, 0, arms.lowerArmL?.[2] ?? -16],
    lowerArmR: [-Math.abs(arms.lowerArmR?.[0] ?? 68) * guardBend, 0, arms.lowerArmR?.[2] ?? 12],
    upperArmL: [arms.upperArmL?.[0] ?? -14, arms.upperArmL?.[1] ?? 0, arms.upperArmL?.[2] ?? 23],
    upperArmR: [arms.upperArmR?.[0] ?? -26, arms.upperArmR?.[1] ?? 0, (arms.upperArmR?.[2] ?? -20) - weaponLift],
    thighL: [-7 - (profile.bulk - 1) * 4, variant * 1.4, w],
    shinL: [bulkKnee, 0, 0],
    footL: [-8, 0, 0],
    thighR: [-5 - (profile.bulk - 1) * 3, -variant * 1.1, -w + profile.bulk * 0.8],
    shinR: [bulkKnee - 2, 0, 0],
    footR: [-7, 0, 0],
    hairBack: [-3 - profile.aggression * 4, 0, profile.hairFlow * 1.2],
    hairL: [profile.hairFlow * 2, 0, profile.hairFlow * 1.5],
    hairR: [profile.hairFlow * 2, 0, -profile.hairFlow * 1.5],
  };

  if (profile.style.outfit === 'gi') {
    pose.bandTail = [4 + profile.sashFlow * 2, 0, profile.sashFlow * 1.4];
    pose.sash = [3, 0, profile.sashFlow * 1.6];
  } else {
    pose.coatL = [4 + profile.clothFlow * 2, 0, profile.clothFlow * 1.7];
    pose.coatR = [4 + profile.clothFlow * 2, 0, -profile.clothFlow * 1.7];
    pose.sash = [2, 0, profile.sashFlow];
  }
  if (profile.style.traits?.includes('tail')) {
    pose.tail1 = [52 + profile.hairFlow * 3, 0, 8];
    pose.tail2 = [18, 0, 6];
  }
  return applyJitter(pose, `${profile.id}:stance:${variant}:${tone}`, 1.15);
}

export function airStance(profile: MotionProfile, tone = 'air'): PartialPose {
  const w = profile.stanceWidth * 0.8;
  const pose: PartialPose = {
    spine: [profile.lean * 0.6, 0, 0],
    chest: [2, 0, 0],
    head: [2 + profile.headCarry, -2, 0],
    thighL: [-44, 0, w],
    shinL: [68, 0, 0],
    footL: [-20, 0, 0],
    thighR: [-22, 0, -w],
    shinR: [48, 0, 0],
    footR: [-10, 0, 0],
    upperArmL: [-30 - profile.aggression * 8, 0, 38],
    lowerArmL: [-44, 0, -10],
    upperArmR: [-28 - profile.aggression * 10, 0, -38],
    lowerArmR: [-42, 0, 10],
    hairBack: [18 + profile.hairFlow * 8, 0, profile.hairFlow * 2],
    hairL: [12, 0, 5],
    hairR: [12, 0, -5],
    coatL: [36 + profile.clothFlow * 10, 0, 8],
    coatR: [36 + profile.clothFlow * 10, 0, -8],
    sash: [28 + profile.sashFlow * 8, 0, 0],
    bandTail: [28, 0, profile.sashFlow * 2],
  };
  return applyJitter(pose, `${profile.id}:air:${tone}`, 1.2);
}

export function guardPose(profile: MotionProfile): PartialPose {
  const pose = mergePose(stanceFor(profile, 0, 'guard'), {
    spine: [profile.lean - 2, 0, 0],
    chest: [5, 0, 0],
    head: [4 + profile.headCarry, 0, 0],
    thighL: [-30, 0, profile.stanceWidth + 0.6],
    shinL: [58, 0, 0],
    footL: [-16, 0, 0],
    thighR: [-18, 0, -profile.stanceWidth - 0.4],
    shinR: [44, 0, 0],
    upperArmL: [-68, 12, 18],
    lowerArmL: [-98, 0, -36],
    handL: [0, 0, -18],
    upperArmR: [-62, -12, -18],
    lowerArmR: [-102, 0, 36],
    handR: [0, 0, 18],
    coatL: [16, 0, 10],
    coatR: [16, 0, -10],
    sash: [10, 0, 2],
  });
  return applyJitter(pose, `${profile.id}:guard`, 0.9);
}

export function crouchPose(profile: MotionProfile, phase = 0): PartialPose {
  const breath = Math.sin(phase * Math.PI * 2) * 0.8;
  const pose = mergePose(stanceFor(profile, 0, 'crouch'), {
    spine: [profile.lean - 8 + breath * 0.4, 0, 0],
    chest: [5, 0, 0],
    head: [7 + profile.headCarry, 2 + breath, 0],
    thighL: [-64, 0, profile.stanceWidth + 1],
    shinL: [112, 0, 0],
    footL: [-36, 0, 0],
    thighR: [-58, 0, -profile.stanceWidth - 1],
    shinR: [106, 0, 0],
    footR: [-32, 0, 0],
    upperArmL: [-36, 0, 22],
    lowerArmL: [-74, 0, -12],
    upperArmR: [-32, 0, -22],
    lowerArmR: [-76, 0, 12],
    coatL: [36, 0, 9],
    coatR: [36, 0, -9],
    sash: [16, 0, 0],
    hairBack: [-8, 0, profile.hairFlow * 2],
  });
  return applyJitter(pose, `${profile.id}:crouch`, 0.8);
}

export function chargePose(profile: MotionProfile, phase = 0.5): PartialPose {
  const power = Math.min(1, Math.max(0, phase));
  const flare = 10 + power * 28;
  const pose = mergePose(stanceFor(profile, 0, 'charge'), {
    spine: [profile.lean - 4 - power * 6, 0, 0],
    chest: [-4 - power * 6, 0, 0],
    head: [-8 - power * 14, 0, 0],
    thighL: [-34 - power * 12, 0, profile.stanceWidth + 5],
    shinL: [64 + power * 18, 0, 0],
    thighR: [-31 - power * 12, 0, -profile.stanceWidth - 5],
    shinR: [61 + power * 18, 0, 0],
    upperArmL: [34 + power * 16, 0, 34 + power * 10],
    lowerArmL: [-82 - power * 12, 0, -22],
    upperArmR: [34 + power * 16, 0, -34 - power * 10],
    lowerArmR: [-82 - power * 12, 0, 22],
    hairBack: [-12 - flare, 0, profile.hairFlow * 2],
    hairL: [-flare * 0.5, 0, profile.hairFlow * 3],
    hairR: [-flare * 0.5, 0, -profile.hairFlow * 3],
    coatL: [20 + flare * 0.8, 0, profile.clothFlow * 6],
    coatR: [20 + flare * 0.8, 0, -profile.clothFlow * 6],
    sash: [12 + flare * 0.5, 0, 0],
    bandTail: [12 + flare * 0.7, 0, 2],
  });
  return applyJitter(pose, `${profile.id}:charge`, 1.0);
}

/* -------------------------------------------------------------------------- */
/* Locomotion frames                                                          */
/* -------------------------------------------------------------------------- */

export function idleFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const breath = Math.sin(cycle);
  const sway = Math.sin(cycle + 0.8);
  const pose = mergePose(stanceFor(profile, 0, 'idle'), {
    spine: [profile.lean + 2 + breath * 1.2, sway * 1.1, 0],
    chest: [3 + breath * 0.8, sway * 0.6, 0],
    head: [1 + profile.headCarry + breath * 0.6, -profile.headCarry * 1.6 + sway * 1.8, 0],
    upperArmL: [-14 - breath * 1.4, 0, 23 + sway * 1.3],
    lowerArmL: [-60 - breath * 2.2, 0, -16],
    upperArmR: [-26 - breath * 1.8, 0, -20 - sway * 1.3],
    lowerArmR: [-68 - breath * 2.4, 0, 12],
    hairBack: [-3 - profile.aggression * 4 + breath * 1.4, 0, profile.hairFlow * (1.2 + sway * 0.8)],
    hairL: [profile.hairFlow * 2 + breath, 0, profile.hairFlow * 1.5],
    hairR: [profile.hairFlow * 2 - breath, 0, -profile.hairFlow * 1.5],
    coatL: [4 + profile.clothFlow * 2 + sway * 1.5, 0, profile.clothFlow * 1.7],
    coatR: [4 + profile.clothFlow * 2 - sway * 1.5, 0, -profile.clothFlow * 1.7],
    sash: [3 + sway * 1.2, 0, profile.sashFlow * 1.6],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:idle`, 0.5),
    rootY: round(profile.stanceDrop + breath * profile.bounce * 0.4, 3),
  };
}

export function walkFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const stride = Math.sin(cycle);
  const lift = Math.max(0, Math.cos(cycle));
  const w = profile.stanceWidth;
  const guard = profile.weapon ? 8 : 0;
  const pose = mergePose(stanceFor(profile, 0, 'walk'), {
    spine: [profile.lean - 1, stride * 2.2, 0],
    chest: [3, -stride * 2.6, 0],
    head: [1 + profile.headCarry, stride * 2.4, 0],
    thighL: [-8 + stride * 16, 0, w],
    shinL: [16 + lift * 24, 0, 0],
    footL: [-8 - stride * 6, 0, 0],
    thighR: [-8 - stride * 16, 0, -w],
    shinR: [16 + (1 - lift) * 18, 0, 0],
    footR: [-8 + stride * 6, 0, 0],
    upperArmL: [-14 - stride * 7, 0, 23 + guard],
    lowerArmL: [-60 - Math.abs(stride) * 8, 0, -16],
    upperArmR: [-26 + stride * 9, 0, -20 - guard],
    lowerArmR: [-68 - Math.abs(stride) * 9, 0, 12],
    hairBack: [-3 - profile.aggression * 4 + Math.abs(stride) * 4, 0, profile.hairFlow * (2 + stride)],
    coatL: [4 + profile.clothFlow * 2 + Math.max(0, stride) * 6, 0, profile.clothFlow * 2],
    coatR: [4 + profile.clothFlow * 2 + Math.max(0, -stride) * 6, 0, -profile.clothFlow * 2],
    sash: [3 + Math.abs(stride) * 4, 0, profile.sashFlow * 1.6],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:walk`, 0.65),
    rootY: round(profile.stanceDrop + Math.abs(stride) * profile.bounce * 0.9, 3),
  };
}

export function runFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const stride = Math.sin(cycle);
  const bounce = Math.abs(Math.cos(cycle));
  const w = profile.stanceWidth * 0.8;
  const pose = mergePose(stanceFor(profile, 0, 'run'), {
    spine: [profile.lean - 5, stride * 3.5, 0],
    chest: [5, -stride * 7, 0],
    head: [-2 + profile.headCarry, stride * 5, 0],
    thighL: [-14 + stride * 30, 0, w],
    shinL: [24 + Math.max(0, -stride) * 48, 0, 0],
    footL: [-12 - stride * 10, 0, 0],
    thighR: [-14 - stride * 30, 0, -w],
    shinR: [24 + Math.max(0, stride) * 48, 0, 0],
    footR: [-12 + stride * 10, 0, 0],
    upperArmL: [10 - stride * 26, 0, 20],
    lowerArmL: [-72 - Math.abs(stride) * 14, 0, -8],
    upperArmR: [-36 + stride * 26, 0, -20],
    lowerArmR: [-70 - Math.abs(stride) * 14, 0, 8],
    hairBack: [10 + profile.hairFlow * 8 + bounce * 4, 0, stride * profile.hairFlow * 2],
    coatL: [28 + profile.clothFlow * 14, 0, profile.clothFlow * 4],
    coatR: [28 + profile.clothFlow * 14, 0, -profile.clothFlow * 4],
    sash: [24 + profile.sashFlow * 10, 0, stride * 2],
    bandTail: [22, 0, stride * 2],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:run`, 0.8),
    rootY: round(profile.stanceDrop + 0.015 + bounce * profile.bounce * 1.6, 3),
  };
}

export function dashFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const surge = Math.sin(cycle);
  const pose = mergePose(stanceFor(profile, 0, 'dash'), {
    spine: [profile.lean - 16, surge * 2, 0],
    chest: [10, -surge * 2, 0],
    head: [-8, 0, 0],
    thighL: [-45, 0, profile.stanceWidth * 0.7],
    shinL: [30, 0, 0],
    thighR: [35, 0, -profile.stanceWidth * 0.7],
    shinR: [58, 0, 0],
    footR: [-10, 0, 0],
    upperArmL: [55, 0, 15],
    lowerArmL: [-25, 0, 0],
    upperArmR: [50, 0, -15],
    lowerArmR: [-20, 0, 0],
    hairBack: [42 + profile.hairFlow * 8, 0, surge * 3],
    coatL: [62 + profile.clothFlow * 14, 0, 8],
    coatR: [62 + profile.clothFlow * 14, 0, -8],
    sash: [46 + profile.sashFlow * 10, 0, 0],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:dash`, 0.7),
    rootY: round(0.02 + surge * 0.01, 3),
  };
}

export function blockFrame(profile: MotionProfile, phase: number): PoseFrame {
  const brace = Math.sin(phase * Math.PI * 2) * 0.8;
  const pose = mergePose(guardPose(profile), {
    spine: [profile.lean - 4 + brace, 0, 0],
    chest: [6, 0, 0],
    head: [4 + brace, 0, 0],
    thighL: [-30, 0, profile.stanceWidth + 0.8],
    shinL: [58, 0, 0],
    thighR: [-18, 0, -profile.stanceWidth - 0.6],
    shinR: [44, 0, 0],
    upperArmL: [-70 - brace, 12, 18],
    lowerArmL: [-100, 0, -36],
    upperArmR: [-64 - brace, -12, -18],
    lowerArmR: [-104, 0, 36],
    coatL: [16 + brace, 0, 10],
    coatR: [16 - brace, 0, -10],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:block`, 0.45),
    rootY: round(-0.1 + brace * 0.006, 3),
  };
}

export function airUpFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const flutter = Math.sin(cycle);
  const pose = mergePose(airStance(profile, 'up'), {
    spine: [-5 + flutter * 1.4, 0, 2],
    chest: [0, 0, 0],
    head: [-2, 2, 1],
    thighL: [-52 + flutter * 4, 0, profile.stanceWidth * 0.8],
    shinL: [74, 0, 0],
    thighR: [-20, 0, -profile.stanceWidth * 0.7],
    shinR: [52, 0, 0],
    upperArmL: [-35, 0, 43],
    lowerArmL: [-48, 0, -8],
    upperArmR: [-18, 0, -43],
    lowerArmR: [-28, 0, 8],
    hairBack: [20 + profile.hairFlow * 8 + flutter * 3, 0, profile.hairFlow * 2],
    coatL: [42 + profile.clothFlow * 12, 0, 8],
    coatR: [42 + profile.clothFlow * 12, 0, -8],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:air-up`, 0.8),
    rootY: round(flutter * 0.008, 3),
  };
}

export function airDownFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const flutter = Math.sin(cycle);
  const pose = mergePose(airStance(profile, 'down'), {
    spine: [4 + flutter, 0, -2],
    chest: [-3, 0, 0],
    head: [4, -2, 0],
    thighL: [-20, 0, profile.stanceWidth * 0.9],
    shinL: [36, 0, 0],
    thighR: [4, 0, -profile.stanceWidth * 0.9],
    shinR: [30, 0, 0],
    upperArmL: [10, 0, 58],
    lowerArmL: [-24, 0, -5],
    upperArmR: [14, 0, -58],
    lowerArmR: [-22, 0, 5],
    hairBack: [-18 - profile.hairFlow * 8 + flutter * 2, 0, 0],
    coatL: [-28 - profile.clothFlow * 10, 0, 10],
    coatR: [-28 - profile.clothFlow * 10, 0, -10],
  });
  return {
    pose: applyJitter(pose, `${profile.id}:air-down`, 0.8),
    rootY: round(-flutter * 0.008, 3),
  };
}

/* -------------------------------------------------------------------------- */
/* Reactions and ceremony frames                                              */
/* -------------------------------------------------------------------------- */

export function hitLightPose(profile: MotionProfile, intensity: number, seed: string): PartialPose {
  const k = Math.min(1, Math.max(0, intensity));
  const recoil = mergePose(stanceFor(profile, 0, 'hit-light'), {
    spine: [profile.lean + 8 * k, -8 * k, 0],
    chest: [3 + 10 * k, -12 * k, 0],
    head: [1 + profile.headCarry + 16 * k, -14 * k, -3 * k],
    upperArmL: [-14 - 2 * k, 0, 23 + 8 * k],
    lowerArmL: [-60 - 6 * k, 0, -16],
    upperArmR: [-26 - 8 * k, 0, -20 - 5 * k],
    lowerArmR: [-68, 0, 12],
    thighL: [-7 - 10 * k, 0, profile.stanceWidth + 0.5],
    shinL: [16 + 14 * k, 0, 0],
    thighR: [-5 - 8 * k, 0, -profile.stanceWidth],
    shinR: [14 + 12 * k, 0, 0],
    hairBack: [-3 - profile.aggression * 4 - 8 * k, 0, profile.hairFlow * 1.2],
    coatL: [4 + profile.clothFlow * 2 - 10 * k, 0, profile.clothFlow * 1.7],
    coatR: [4 + profile.clothFlow * 2 - 10 * k, 0, -profile.clothFlow * 1.7],
  });
  return applyJitter(recoil, `${profile.id}:hit-light:${seed}`, 0.6);
}

export function hitHeavyPose(profile: MotionProfile, intensity: number, seed: string): PartialPose {
  const k = Math.min(1, Math.max(0, intensity));
  const recoil = mergePose(stanceFor(profile, 0, 'hit-heavy'), {
    spine: [profile.lean + 18 * k, -15 * k, 0],
    chest: [3 + 20 * k, -20 * k, 0],
    head: [1 + profile.headCarry + 26 * k, -22 * k, -8 * k],
    upperArmL: [-14 - 14 * k, 0, 23 + 30 * k],
    lowerArmL: [-60 - 8 * k, 0, -16],
    upperArmR: [-26 - 12 * k, 0, -20 - 24 * k],
    lowerArmR: [-68 - 8 * k, 0, 12],
    thighL: [-7 - 22 * k, 0, profile.stanceWidth + 1],
    shinL: [16 + 36 * k, 0, 0],
    thighR: [-5 + 16 * k, 0, -profile.stanceWidth],
    shinR: [14 + 16 * k, 0, 0],
    hairBack: [-3 - profile.aggression * 4 - 24 * k, 0, profile.hairFlow * 2],
    coatL: [4 + profile.clothFlow * 2 - 22 * k, 0, profile.clothFlow * 2 + 8 * k],
    coatR: [4 + profile.clothFlow * 2 - 22 * k, 0, -profile.clothFlow * 2 - 8 * k],
    sash: [3 - 14 * k, 0, profile.sashFlow * 1.6],
  });
  return applyJitter(recoil, `${profile.id}:hit-heavy:${seed}`, 0.75);
}

export function launchedFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const spin = Math.sin(cycle);
  const pose: PartialPose = {
    spine: [24 + spin * 6, 0, -6],
    chest: [16, 0, 4],
    head: [28, spin * 4, 0],
    upperArmL: [-48, 0, 68 + spin * 8],
    lowerArmL: [-16, 0, -20],
    upperArmR: [-38, 0, -64 + spin * 8],
    lowerArmR: [-22, 0, 20],
    thighL: [-34, 0, 20],
    shinL: [52, 0, 0],
    thighR: [-14, 0, -24],
    shinR: [40, 0, 0],
    hairBack: [-36, 0, profile.hairFlow * 3],
    coatL: [-42, 0, 20],
    coatR: [-42, 0, -20],
    sash: [-30, 0, 0],
    bandTail: [-30, 0, 0],
  };
  return {
    pose: applyJitter(pose, `${profile.id}:launched`, 0.9),
    rootY: round(Math.sin(cycle) * 0.02, 3),
  };
}

export function landFrame(profile: MotionProfile, phase: number): PoseFrame {
  const k = 1 - Math.min(1, Math.max(0, phase));
  const crouched = mergePose(stanceFor(profile, 0, 'land'), {
    spine: [profile.lean - 12 * k, 0, 0],
    chest: [5 + 3 * k, 0, 0],
    head: [8 * k + profile.headCarry, 0, 0],
    thighL: [-55 * k - 7, 0, profile.stanceWidth + 1.2 * k],
    shinL: [16 + 78 * k, 0, 0],
    footL: [-8 - 22 * k, 0, 0],
    thighR: [-52 * k - 5, 0, -profile.stanceWidth - k],
    shinR: [14 + 76 * k, 0, 0],
    footR: [-7 - 20 * k, 0, 0],
    upperArmL: [-15 - 5 * k, 0, 48 + 6 * k],
    lowerArmL: [-35 - 8 * k, 0, -10],
    upperArmR: [-18 - 5 * k, 0, -48 - 6 * k],
    lowerArmR: [-35 - 8 * k, 0, 10],
    coatL: [30 * k + 4, 0, 15 * k + 2],
    coatR: [30 * k + 4, 0, -15 * k - 2],
    sash: [20 * k + 3, 0, profile.sashFlow],
  });
  return {
    pose: applyJitter(crouched, `${profile.id}:land:${Math.round(phase * 6)}`, 0.6),
    rootY: round(-0.2 * k + profile.stanceDrop * 0.4, 3),
  };
}

export function introFrame(profile: MotionProfile, phase: number): PoseFrame {
  const stance = stanceFor(profile, 0, 'intro');
  let signature: PartialPose;
  switch (profile.archetype) {
    case 'weapon':
      signature = mergePose(stance, {
        spine: [profile.lean - 2, 18, 0],
        chest: [4, 24, 0],
        head: [0, -18, 0],
        upperArmR: [-78, -10, -42],
        lowerArmR: [-24, 0, 0],
        handR: [-35, 0, 0],
        upperArmL: [-12, 0, 30],
        lowerArmL: [-58, 0, -18],
        coatL: [26, 0, 12],
        coatR: [26, 0, -12],
      });
      break;
    case 'stand':
      signature = mergePose(stance, {
        spine: [profile.lean + 2, -12, 0],
        chest: [6, -18, 0],
        head: [-4, 16, -6],
        upperArmL: [-64, 24, 34],
        lowerArmL: [-116, 0, -48],
        handL: [0, 0, -20],
        upperArmR: [-4, -10, -30],
        lowerArmR: [-42, 0, 14],
        hairBack: [-12, 0, profile.hairFlow * 4],
      });
      break;
    case 'grappler':
      signature = mergePose(stance, {
        spine: [profile.lean - 2, 0, 0],
        chest: [-4, 0, 0],
        head: [-5, 0, 0],
        upperArmL: [12, 0, 62],
        lowerArmL: [-92, 0, -28],
        upperArmR: [12, 0, -62],
        lowerArmR: [-92, 0, 28],
        handL: [25, 0, 0],
        handR: [25, 0, 0],
        thighL: [-12, 0, profile.stanceWidth + 3],
        thighR: [-10, 0, -profile.stanceWidth - 3],
      });
      break;
    case 'speed':
      signature = mergePose(stance, {
        spine: [profile.lean - 4, 0, 0],
        head: [6, 22, -4],
        upperArmL: [-10, 0, 42],
        lowerArmL: [-116, 0, -34],
        handL: [0, 0, -22],
        upperArmR: [4, 0, -30],
        lowerArmR: [-48, 0, 18],
        thighL: [-18, 0, profile.stanceWidth + 1],
        shinL: [34, 0, 0],
      });
      break;
    case 'tank':
      signature = mergePose(stance, {
        spine: [profile.lean, 0, 0],
        chest: [8, 0, 0],
        head: [2, 0, 0],
        upperArmL: [-58, 0, 18],
        lowerArmL: [-118, 0, -24],
        upperArmR: [-58, 0, -18],
        lowerArmR: [-118, 0, 24],
        handL: [0, 0, -10],
        handR: [0, 0, 10],
      });
      break;
    case 'rushdown':
      signature = mergePose(stance, {
        spine: [profile.lean - 6, -8, 0],
        chest: [7, -12, 0],
        head: [2, 8, 0],
        upperArmR: [-54, 0, -26],
        lowerArmR: [-92, 0, 24],
        handR: [30, 0, 0],
        upperArmL: [-18, 0, 30],
        lowerArmL: [-64, 0, -18],
      });
      break;
    case 'zoner':
      signature = mergePose(stance, {
        spine: [profile.lean, 0, 0],
        chest: [2, 0, 0],
        head: [1, 10, 0],
        upperArmL: [-48, 12, 26],
        lowerArmL: [-105, 0, -38],
        handL: [0, 0, -24],
        upperArmR: [-32, -8, -34],
        lowerArmR: [-96, 0, 30],
        handR: [-10, 0, 20],
      });
      break;
    case 'trickster':
      signature = mergePose(stance, {
        spine: [profile.lean + 2, 14, -4],
        chest: [4, 20, 0],
        head: [-4, -18, 8],
        upperArmL: [-42, 0, 56],
        lowerArmL: [-76, 0, -18],
        upperArmR: [4, 0, -34],
        lowerArmR: [-30, 0, 10],
        thighL: [-14, 0, profile.stanceWidth + 3],
      });
      break;
    case 'balanced':
    default:
      signature = mergePose(stance, {
        spine: [profile.lean, 0, 0],
        chest: [2, 0, 0],
        head: [1, 0, 0],
        upperArmL: [-70, 18, 22],
        lowerArmL: [-112, 0, -32],
        upperArmR: [-68, -18, -22],
        lowerArmR: [-112, 0, 32],
        handL: [0, 0, -20],
        handR: [0, 0, 20],
      });
      break;
  }
  const frame = sampleTrack(phase, [
    { at: 0, pose: mergePose(stance, { head: [6, 0, 0], upperArmL: [-10, 0, 20], lowerArmL: [-70, 0, -15], upperArmR: [-10, 0, -20], lowerArmR: [-72, 0, 15] }), rootY: 0 },
    { at: 0.3, pose: signature, rootY: 0.015 },
    { at: 0.62, pose: mergePose(signature, { spine: [profile.lean - 4, 0, 0], head: [-6, 0, 0], hairBack: [22, 0, profile.hairFlow * 3] }), rootY: 0.005 },
    { at: 0.82, pose: stance, rootY: profile.stanceDrop },
    { at: 1, pose: stance, rootY: profile.stanceDrop },
  ]);
  return {
    pose: applyJitter(frame.pose, `${profile.id}:intro:${Math.round(phase * 12)}`, 0.7),
    rootY: frame.rootY,
  };
}

export function winFrame(profile: MotionProfile, phase: number): PoseFrame {
  const cycle = phase * Math.PI * 2;
  const pump = Math.sin(cycle);
  const stance = stanceFor(profile, 0, 'win');
  let signature: PartialPose;
  switch (profile.archetype) {
    case 'weapon':
      signature = mergePose(stance, {
        spine: [profile.lean - 2, -14, 0],
        chest: [5, -20, 0],
        head: [-4, 12, 0],
        upperArmR: [-92, -14, -32],
        lowerArmR: [-18, 0, 0],
        handR: [-30, 0, 0],
        upperArmL: [-10, 0, 34],
        lowerArmL: [-52, 0, -14],
      });
      break;
    case 'stand':
      signature = mergePose(stance, {
        spine: [profile.lean + 4, 16, -3],
        chest: [4, 20, 0],
        head: [-4, -18, -8],
        upperArmL: [-76, 26, 38],
        lowerArmL: [-122, 0, -50],
        handL: [0, 0, -24],
        upperArmR: [-4, -12, -30],
        lowerArmR: [-30, 0, 10],
      });
      break;
    case 'grappler':
      signature = mergePose(stance, {
        spine: [profile.lean - 2, 0, 0],
        chest: [-6, 0, 0],
        head: [-8, 0, 0],
        upperArmL: [28, 0, 78],
        lowerArmL: [-88, 0, -30],
        upperArmR: [-118, -8, -20],
        lowerArmR: [-38, 0, 10],
        handR: [30, 0, 0],
        thighL: [-12, 0, profile.stanceWidth + 3],
        thighR: [-10, 0, -profile.stanceWidth - 3],
      });
      break;
    case 'zoner':
      signature = mergePose(stance, {
        spine: [profile.lean - 2, 0, 0],
        chest: [0, 0, 0],
        head: [-2, 6, 0],
        upperArmL: [-88, 24, 30],
        lowerArmL: [-142, 0, -32],
        upperArmR: [-84, -24, -30],
        lowerArmR: [-142, 0, 32],
        handL: [0, 0, -24],
        handR: [0, 0, 24],
      });
      break;
    case 'tank':
      signature = mergePose(stance, {
        spine: [profile.lean, 0, 0],
        chest: [8, 0, 0],
        head: [2, 0, 0],
        upperArmL: [-70, 0, 22],
        lowerArmL: [-128, 0, -26],
        upperArmR: [-70, 0, -22],
        lowerArmR: [-128, 0, 26],
      });
      break;
    case 'trickster':
      signature = mergePose(stance, {
        spine: [profile.lean, -12, 4],
        chest: [2, -18, 0],
        head: [-4, 20, 6],
        upperArmL: [-110, 10, 42],
        lowerArmL: [-38, 0, -16],
        handL: [20, 0, 0],
        upperArmR: [-20, -6, -26],
        lowerArmR: [-52, 0, 12],
      });
      break;
    case 'rushdown':
    case 'speed':
      signature = mergePose(stance, {
        spine: [profile.lean - 4, 0, 0],
        chest: [-8, 6, 0],
        head: [-14, -6, 0],
        upperArmL: [-14, 0, 92],
        lowerArmL: [-108, 0, -12],
        handL: [0, 0, -12],
        upperArmR: [-112, -10, -22],
        lowerArmR: [-36, 0, 10],
      });
      break;
    case 'balanced':
    default:
      signature = mergePose(stance, {
        spine: [profile.lean - 2, 0, 0],
        chest: [-4, 0, 0],
        head: [-10, 0, 0],
        upperArmL: [-12, 0, 92],
        lowerArmL: [-102, 0, -12],
        upperArmR: [-108, -10, -22],
        lowerArmR: [-36, 0, 10],
      });
      break;
  }
  const trophy = mergePose(signature, {
    upperArmR: [-112 - pump * 10, -12, -22],
    lowerArmR: [-34 + pump * 6, 0, 10],
    head: [-10 - pump * 3, 0, 0],
    hairBack: [-8 + pump * 4, 0, profile.hairFlow * 3],
    coatL: [12 + pump * 4, 0, profile.clothFlow * 5],
    coatR: [12 - pump * 4, 0, -profile.clothFlow * 5],
  });
  return {
    pose: applyJitter(trophy, `${profile.id}:win`, 0.7),
    rootY: round(0.01 + Math.abs(pump) * 0.012, 3),
  };
}

export function awakenFrame(profile: MotionProfile, phase: number): PoseFrame {
  const stance = stanceFor(profile, 0, 'awaken');
  const gather = mergePose(stance, {
    spine: [profile.lean - 12, 0, 0],
    chest: [8, 0, 0],
    head: [12, 0, 0],
    thighL: [-48, 0, profile.stanceWidth + 4],
    shinL: [98, 0, 0],
    thighR: [-46, 0, -profile.stanceWidth - 4],
    shinR: [96, 0, 0],
    upperArmL: [34, 0, 40],
    lowerArmL: [-96, 0, -24],
    upperArmR: [34, 0, -40],
    lowerArmR: [-96, 0, 24],
    hairBack: [-20, 0, profile.hairFlow * 2],
  });
  const burst = mergePose(stance, {
    spine: [8, 0, 0],
    chest: [-14, 0, 0],
    head: [-30, 0, 0],
    thighL: [-28, 0, profile.stanceWidth + 3],
    shinL: [56, 0, 0],
    thighR: [-26, 0, -profile.stanceWidth - 3],
    shinR: [54, 0, 0],
    upperArmL: [-26, 0, 104],
    lowerArmL: [-20, 0, -16],
    handL: [24, 0, 0],
    upperArmR: [-26, 0, -104],
    lowerArmR: [-20, 0, 16],
    handR: [24, 0, 0],
    hairBack: [56, 0, profile.hairFlow * 4],
    hairL: [22, 0, profile.hairFlow * 4],
    hairR: [22, 0, -profile.hairFlow * 4],
    coatL: [52, 0, 20],
    coatR: [52, 0, -20],
    sash: [42, 0, 0],
    bandTail: [40, 0, 4],
  });
  const settle = mergePose(stance, {
    spine: [profile.lean - 1, 0, 0],
    chest: [1, 0, 0],
    head: [2, 0, 0],
    upperArmL: [-22, 0, 42],
    lowerArmL: [-72, 0, -18],
    upperArmR: [-32, 0, -38],
    lowerArmR: [-78, 0, 18],
    hairBack: [24, 0, profile.hairFlow * 3],
    coatL: [30, 0, 12],
    coatR: [30, 0, -12],
  });
  const frame = sampleTrack(phase, [
    { at: 0, pose: gather, rootY: -0.26 },
    { at: 0.28, pose: mergePose(gather, { spine: [profile.lean - 18, 0, 0], hairBack: [-30, 0, profile.hairFlow * 2] }), rootY: -0.34 },
    { at: 0.5, pose: burst, rootY: 0.04 },
    { at: 0.72, pose: mergePose(burst, { spine: [profile.lean - 4, 0, 0], head: [-8, 0, 0] }), rootY: 0.02 },
    { at: 0.9, pose: settle, rootY: profile.stanceDrop },
    { at: 1, pose: stance, rootY: profile.stanceDrop },
  ]);
  return {
    pose: applyJitter(frame.pose, `${profile.id}:awaken:${Math.round(phase * 12)}`, 0.8),
    rootY: frame.rootY,
  };
}

/* -------------------------------------------------------------------------- */
/* Attack templates                                                           */
/* -------------------------------------------------------------------------- */

function jitterRoots(profile: MotionProfile, seed: string, roots: readonly [number, number, number, number]): readonly [number, number, number, number] {
  return [
    round(roots[0] + jitter(seed, 'root-wind', 0.015), 3),
    round(roots[1] + jitter(seed, 'root-contact', 0.015), 3),
    round(roots[2] + jitter(seed, 'root-follow', 0.015), 3),
    round(roots[3] + jitter(seed, 'root-end', 0.01), 3),
  ];
}

const WEAPON_FLOURISH_MOTIONS: ReadonlySet<MotionTag> = new Set<MotionTag>([
  'jab',
  'cross',
  'palm',
  'barrage',
  'grab',
]);

/**
 * Build the anticipation/contact/follow poses for one normal or special.
 * Weapon users convert short hand strikes into blade thrusts/slashes so their
 * silhouette reads as armed even though the rig itself owns the blade mesh.
 */
export function buildStrikePoses(
  profile: MotionProfile,
  motion: MotionTag,
  seed: string,
  options: { heavy?: boolean; air?: boolean } = {},
): StrikePoses {
  const heavy = Boolean(options.heavy);
  const air = Boolean(options.air);
  let tag = motion;
  if (profile.weapon && WEAPON_FLOURISH_MOTIONS.has(tag)) {
    tag = tag === 'jab' || tag === 'cross' ? 'weaponThrust' : 'weaponSlash';
  }
  const stance = air ? airStance(profile, `attack-${motion}`) : stanceFor(profile, 0, `attack-${motion}`);
  const power = heavy ? 1.16 : 1;
  const agg = profile.aggression;
  const w = profile.stanceWidth;
  const hair = profile.hairFlow;
  const cloth = profile.clothFlow;
  const weaponSide = profile.weaponHand === 'L' ? 'L' : 'R';

  const weaponBackArm: PartialPose =
    weaponSide === 'R'
      ? { upperArmR: [24 * power, 0, -36], lowerArmR: [-96, 0, 24], handR: [-20, 0, -8] }
      : { upperArmL: [24 * power, 0, 36], lowerArmL: [-96, 0, -24], handL: [-20, 0, 8] };
  const weaponContactArm: PartialPose =
    weaponSide === 'R'
      ? { upperArmR: [-98, -8, -16], lowerArmR: [-8, 0, 0], handR: [-20, 0, -6] }
      : { upperArmL: [-98, 8, 16], lowerArmL: [-8, 0, 0], handL: [-20, 0, 6] };

  let windup: PartialPose;
  let contact: PartialPose;
  let follow: PartialPose;

  switch (tag) {
    case 'jab': {
      windup = mergePose(stance, {
        spine: [profile.lean - 2, 10 * power, 0],
        chest: [3, 16 * power, 0],
        hips: [0, -6, 0],
        head: [1, -4, 0],
        upperArmR: [22, 0, -28],
        lowerArmR: [-88, 0, 20],
        upperArmL: [-22, 0, 28],
        lowerArmL: [-66, 0, -18],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 4, -12 * power, 0],
        chest: [5, -22 * power, 0],
        hips: [0, 16 * power, 0],
        head: [0, 5, 0],
        upperArmR: [-92 - agg * 4, 0, -8],
        lowerArmR: [-4, 0, 0],
        handR: [-4, 0, 0],
        upperArmL: [32, 0, 40],
        lowerArmL: [-65, 0, -25],
        thighL: [-14, 0, w],
        shinL: [23, 0, 0],
        thighR: [-4, 0, -w],
        shinR: [12, 0, 0],
        hairBack: [-10 - agg * 3, 0, hair * 2.4],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 6, -18 * power, 0],
        chest: [7, -26 * power, 0],
        hips: [0, 20 * power, 0],
        upperArmR: [-98, 0, -5],
        lowerArmR: [-2, 0, 0],
        upperArmL: [20, 0, 35],
        lowerArmL: [-60, 0, -20],
        hairBack: [-14, 0, hair * 3],
      });
      break;
    }
    case 'cross': {
      windup = mergePose(stance, {
        spine: [profile.lean, -12 * power, 0],
        chest: [2, -20 * power, 0],
        hips: [0, 8, 0],
        upperArmL: [25, 0, 30],
        lowerArmL: [-92, 0, -22],
        upperArmR: [-40, 0, -25],
        lowerArmR: [-80, 0, 15],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 6, 16 * power, 0],
        chest: [8, 28 * power, 0],
        hips: [0, -18 * power, 0],
        head: [0, -6, 0],
        upperArmL: [-96 - agg * 4, 0, 8],
        lowerArmL: [-3, 0, 0],
        handL: [-5, 0, 0],
        upperArmR: [30, 0, -38],
        lowerArmR: [-60, 0, 20],
        thighR: [-16, 0, -w],
        shinR: [26, 0, 0],
        thighL: [-10, 0, w],
        shinL: [22, 0, 0],
        hairBack: [-12 - agg * 3, 0, hair * 2.2],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 8, 22 * power, 0],
        chest: [10, 32 * power, 0],
        hips: [0, -22 * power, 0],
        upperArmL: [-102, 0, 10],
        lowerArmL: [-2, 0, 0],
        upperArmR: [18, 0, -32],
        lowerArmR: [-55, 0, 18],
        hairBack: [-16, 0, hair * 2.8],
      });
      break;
    }
    case 'palm': {
      windup = mergePose(stance, {
        spine: [profile.lean - 2, -14, 0],
        chest: [2, -20, 0],
        upperArmR: [20, 0, -30],
        lowerArmR: [-102, 0, 22],
        handR: [25, 0, 0],
        upperArmL: [-18, 0, 30],
        lowerArmL: [-72, 0, -20],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 6, 14 * power, 0],
        chest: [6, 22 * power, 0],
        hips: [0, -10 * power, 0],
        head: [2, -5, 0],
        upperArmR: [-88, 0, -18],
        lowerArmR: [-12, 0, 0],
        handR: [-35 * power, 0, 0],
        upperArmL: [26, 0, 34],
        lowerArmL: [-58, 0, -18],
        thighR: [-18, 0, -w],
        shinR: [30, 0, 0],
        hairBack: [-8 - agg * 2, 0, hair * 2],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 8, 20 * power, 0],
        chest: [8, 28 * power, 0],
        upperArmR: [-96, 0, -14],
        lowerArmR: [-6, 0, 0],
        handR: [-42, 0, 0],
        hairBack: [-12, 0, hair * 2.6],
      });
      break;
    }
    case 'uppercut': {
      windup = mergePose(stance, {
        spine: [profile.lean + 10, 0, 0],
        chest: [8, 10, 0],
        head: [12, 0, 0],
        thighL: [-26, 0, w + 1],
        shinL: [58, 0, 0],
        thighR: [-18, 0, -w],
        shinR: [48, 0, 0],
        upperArmR: [26, 0, -30],
        lowerArmR: [-92, 0, 18],
        upperArmL: [-14, 0, 34],
        lowerArmL: [-78, 0, -20],
      });
      contact = mergePose(stance, {
        spine: [profile.lean + 8, -12, 0],
        chest: [-12, -20, 0],
        hips: [0, 14, 0],
        head: [-18, 6, 0],
        thighR: [-118, 0, -w - 4],
        shinR: [-4, 0, 0],
        footR: [-25, 0, 0],
        thighL: [-18, 0, w],
        shinL: [42, 0, 0],
        upperArmR: [-152 - agg * 8, 0, -14],
        lowerArmR: [-16, 0, 0],
        handR: [-12, 0, 0],
        upperArmL: [25, 0, 55],
        lowerArmL: [-40, 0, -15],
        hairBack: [-35, 0, hair * 3.6],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 12, -16, 0],
        chest: [-8, -26, 0],
        thighR: [-136, 0, -w - 4],
        shinR: [8, 0, 0],
        upperArmR: [-164, 0, -10],
        hairBack: [-45, 0, hair * 4],
      });
      break;
    }
    case 'kick': {
      windup = mergePose(stance, {
        spine: [profile.lean + 6, 0, 0],
        chest: [-8, 0, 0],
        head: [-12, 0, 0],
        thighL: [-40, 0, w],
        shinL: [78, 0, 0],
        thighR: [-28, 0, -w],
        shinR: [58, 0, 0],
        upperArmL: [10, 0, 45],
        lowerArmL: [-30, 0, -15],
        upperArmR: [12, 0, -45],
        lowerArmR: [-28, 0, 15],
      });
      contact = mergePose(stance, {
        spine: [profile.lean + 12, -8 * power, 0],
        chest: [-12, -14 * power, 0],
        head: [-14, 5, 0],
        thighR: [-112, 0, -w],
        shinR: [-4, 0, 0],
        footR: [-25, 0, 0],
        thighL: [-32, 0, w],
        shinL: [64, 0, 0],
        upperArmL: [30, 0, 62],
        lowerArmL: [-20, 0, -10],
        upperArmR: [30, 0, -62],
        lowerArmR: [-20, 0, 10],
        hairBack: [-22, 0, hair * 3],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 16, -12 * power, 0],
        chest: [-10, -20 * power, 0],
        thighR: [-126, 0, -w],
        shinR: [12, 0, 0],
        hairBack: [-30, 0, hair * 3.4],
      });
      break;
    }
    case 'roundhouse': {
      windup = mergePose(stance, {
        spine: [profile.lean - 6, -22, 0],
        chest: [6, -30, 0],
        hips: [0, 18, 0],
        head: [6, 12, 0],
        thighL: [-30, 0, w],
        shinL: [62, 0, 0],
        thighR: [-42, 0, -w - 4],
        shinR: [82, 0, 0],
        upperArmL: [25, 0, 45],
        lowerArmL: [-55, 0, -20],
        upperArmR: [-18, 0, -38],
        lowerArmR: [-78, 0, 16],
      });
      contact = mergePose(stance, {
        spine: [profile.lean + 4, 58 * power, 0],
        chest: [-8, 66 * power, 0],
        hips: [0, 42 * power, 0],
        head: [-12, -32, 0],
        thighR: [-98, 0, -w - 38],
        shinR: [-2, 0, 0],
        footR: [-24, 0, 0],
        thighL: [-40, 0, w],
        shinL: [84, 0, 0],
        upperArmL: [25, 0, 58],
        lowerArmL: [-32, 0, -14],
        upperArmR: [-52, 0, -46],
        lowerArmR: [-28, 0, 12],
        hairBack: [18, 0, hair * 5],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 8, 82 * power, 0],
        chest: [-5, 92 * power, 0],
        hips: [0, 58 * power, 0],
        head: [-8, -48, 0],
        thighR: [-88, 0, -w - 52],
        shinR: [18, 0, 0],
        upperArmL: [20, 0, 52],
        upperArmR: [-38, 0, -40],
        hairBack: [26, 0, hair * 5.8],
      });
      break;
    }
    case 'sweep': {
      windup = mergePose(stance, {
        spine: [profile.lean - 14, -20, 0],
        chest: [8, -26, 0],
        head: [8, 14, 0],
        thighL: [-46, 0, w],
        shinL: [92, 0, 0],
        thighR: [-34, 0, -w - 2],
        shinR: [74, 0, 0],
        upperArmL: [-42, 0, 36],
        lowerArmL: [-94, 0, -20],
        upperArmR: [26, 0, -30],
        lowerArmR: [-70, 0, 15],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 12, 52 * power, 0],
        chest: [8, 48 * power, 0],
        hips: [0, 36 * power, 0],
        head: [8, -30, 0],
        thighL: [-52, 0, w + 1],
        shinL: [114, 0, 0],
        footL: [-38, 0, 0],
        thighR: [-82, 0, -w - 54],
        shinR: [8, 0, 0],
        footR: [-18, 0, 0],
        upperArmL: [32, 0, 64],
        lowerArmL: [-30, 0, -10],
        upperArmR: [-38, 0, -54],
        lowerArmR: [-26, 0, 10],
        hairBack: [22, 0, hair * 4],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 10, 78 * power, 0],
        chest: [5, 74 * power, 0],
        hips: [0, 52 * power, 0],
        head: [10, -46, 0],
        thighL: [-54, 0, w + 1],
        shinL: [120, 0, 0],
        thighR: [-70, 0, -w - 72],
        shinR: [18, 0, 0],
        upperArmL: [28, 0, 56],
        upperArmR: [-30, 0, -46],
        hairBack: [30, 0, hair * 4.6],
      });
      break;
    }
    case 'axeKick': {
      windup = mergePose(stance, {
        spine: [profile.lean + 14, 0, 0],
        chest: [-12, 0, 0],
        head: [-16, 0, 0],
        thighR: [-152, 0, -w - 2],
        shinR: [16, 0, 0],
        footR: [-30, 0, 0],
        thighL: [-44, 0, w],
        shinL: [82, 0, 0],
        upperArmL: [-26, 0, 55],
        lowerArmL: [-60, 0, -20],
        upperArmR: [-30, 0, -55],
        lowerArmR: [-58, 0, 20],
        hairBack: [18, 0, hair * 3],
      });
      contact = mergePose(stance, {
        spine: [profile.lean + 26, 0, 0],
        chest: [-18, 0, 0],
        head: [-20, 0, 0],
        thighR: [-34, 0, -w - 3],
        shinR: [4, 0, 0],
        footR: [-12, 0, 0],
        thighL: [-40, 0, w],
        shinL: [76, 0, 0],
        upperArmL: [32, 0, 60],
        lowerArmL: [-18, 0, -10],
        upperArmR: [32, 0, -60],
        lowerArmR: [-18, 0, 10],
        hairBack: [-30, 0, hair * 4],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 34, 0, 0],
        chest: [-14, 0, 0],
        thighR: [-28, 0, -w],
        shinR: [22, 0, 0],
        thighL: [-52, 0, w],
        shinL: [88, 0, 0],
        upperArmL: [40, 0, 52],
        upperArmR: [40, 0, -52],
        hairBack: [-42, 0, hair * 4.4],
      });
      break;
    }
    case 'airKick': {
      windup = mergePose(stance, {
        spine: [4, 10, 0],
        chest: [-5, 12, 0],
        head: [-5, -8, 0],
        thighL: [-50, 0, w * 0.8],
        shinL: [80, 0, 0],
        thighR: [-34, 0, -w * 0.8],
        shinR: [62, 0, 0],
        upperArmL: [10, 0, 45],
        lowerArmL: [-25, 0, -10],
        upperArmR: [12, 0, -45],
        lowerArmR: [-22, 0, 10],
      });
      contact = mergePose(stance, {
        spine: [10, -20, 0],
        chest: [-8, -30, 0],
        head: [-12, 15, 0],
        thighL: [-112, 0, w * 0.9],
        shinL: [-6, 0, 0],
        footL: [-20, 0, 0],
        thighR: [-58, 0, -w * 0.9],
        shinR: [80, 0, 0],
        upperArmL: [30, 0, 62],
        lowerArmL: [-18, 0, -8],
        upperArmR: [30, 0, -62],
        lowerArmR: [-18, 0, 8],
        hairBack: [-26, 0, hair * 3.6],
      });
      follow = mergePose(contact, {
        spine: [14, -28, 0],
        chest: [-10, -38, 0],
        thighL: [-126, 0, w * 0.9],
        shinL: [10, 0, 0],
        thighR: [-50, 0, -w * 0.9],
        shinR: [70, 0, 0],
        hairBack: [-34, 0, hair * 4],
      });
      break;
    }
    case 'airSlam': {
      windup = mergePose(stance, {
        spine: [profile.lean + 8, 0, 0],
        chest: [-6, 0, 0],
        head: [-10, 0, 0],
        thighL: [-60, 0, w * 0.8],
        shinL: [96, 0, 0],
        thighR: [-52, 0, -w * 0.8],
        shinR: [92, 0, 0],
        upperArmL: [-162, 0, -16],
        lowerArmL: [-24, 0, -20],
        upperArmR: [-164, 0, 16],
        lowerArmR: [-22, 0, 20],
        handL: [-20, 0, 0],
        handR: [-20, 0, 0],
        hairBack: [22, 0, hair * 2],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 30, 0, 0],
        chest: [18, 0, 0],
        head: [18, 0, 0],
        thighL: [-42, 0, w * 0.9],
        shinL: [75, 0, 0],
        thighR: [-40, 0, -w * 0.9],
        shinR: [72, 0, 0],
        upperArmL: [-34, 0, 35],
        lowerArmL: [-14, 0, -10],
        upperArmR: [-36, 0, -35],
        lowerArmR: [-12, 0, 10],
        handL: [25, 0, 0],
        handR: [25, 0, 0],
        hairBack: [-40, 0, hair * 4],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 22, 0, 0],
        chest: [12, 0, 0],
        thighL: [-48, 0, w * 0.9],
        shinL: [84, 0, 0],
        thighR: [-46, 0, -w * 0.9],
        shinR: [82, 0, 0],
        upperArmL: [-18, 0, 45],
        lowerArmL: [-28, 0, -12],
        upperArmR: [-20, 0, -45],
        lowerArmR: [-26, 0, 12],
        hairBack: [-50, 0, hair * 4.4],
      });
      break;
    }
    case 'weaponSlash': {
      windup = mergePose(stance, {
        ...weaponBackArm,
        spine: [profile.lean - 4, -28, 0],
        chest: [6, -38, 0],
        hips: [0, 22, 0],
        head: [6, 18, 0],
        thighL: [-20, 0, w],
        shinL: [45, 0, 0],
        thighR: [-16, 0, -w - 2],
        shinR: [38, 0, 0],
        upperArmL: [-18, 0, 30],
        lowerArmL: [-66, 0, -18],
        hairBack: [-8, 0, hair * 2],
      });
      contact = mergePose(stance, {
        ...weaponContactArm,
        spine: [profile.lean + 2, 36 * power, 0],
        chest: [-6, 62 * power, 0],
        hips: [0, 48 * power, 0],
        head: [-10, -38, 0],
        thighL: [-34, 0, w + 2],
        shinL: [58, 0, 0],
        thighR: [-14, 0, -w - 2],
        shinR: [26, 0, 0],
        upperArmL: [28, 0, 52],
        lowerArmL: [-42, 0, -16],
        hairBack: [24, 0, hair * 4],
        coatL: [24, 0, cloth * 10],
        coatR: [24, 0, -cloth * 10],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 6, 58 * power, 0],
        chest: [-2, 86 * power, 0],
        hips: [0, 66 * power, 0],
        head: [-4, -52, 0],
        upperArmR: weaponSide === 'R' ? [-68, -26, 38] : [-30, 0, -44],
        upperArmL: weaponSide === 'L' ? [-68, 26, 38] : [20, 0, 60],
        lowerArmR: weaponSide === 'R' ? [-8, 0, 0] : [-30, 0, 10],
        lowerArmL: weaponSide === 'L' ? [-8, 0, 0] : [-38, 0, -12],
        hairBack: [40, 0, hair * 5],
      });
      break;
    }
    case 'weaponThrust': {
      windup = mergePose(stance, {
        ...weaponBackArm,
        spine: [profile.lean - 2, -8, 0],
        chest: [3, -12, 0],
        hips: [0, -14, 0],
        upperArmL: [-30, 0, 34],
        lowerArmL: [-102, 0, -26],
        thighL: [-14, 0, w],
        thighR: [-24, 0, -w - 4],
        shinR: [46, 0, 0],
      });
      contact = mergePose(stance, {
        ...weaponContactArm,
        spine: [profile.lean - 8, 22 * power, 0],
        chest: [5, 30 * power, 0],
        hips: [0, 8, 0],
        head: [0, -10, 0],
        upperArmL: [-76, 0, 34],
        lowerArmL: [-28, 0, -8],
        handL: [-12, 0, 0],
        thighL: [-42, 0, w + 2],
        shinL: [50, 0, 0],
        thighR: [24, 0, -w - 2],
        shinR: [58, 0, 0],
        hairBack: [30, 0, hair * 3],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 10, 28 * power, 0],
        chest: [7, 38 * power, 0],
        upperArmL: [-88, 0, 30],
        lowerArmL: [-18, 0, -6],
        handL: [-18, 0, 0],
        hairBack: [40, 0, hair * 3.4],
      });
      break;
    }
    case 'greatSlash': {
      windup = mergePose(stance, {
        spine: [profile.lean + 16, 0, 0],
        chest: [-12, 0, 0],
        head: [-20, 0, 0],
        thighL: [-34, 0, w + 2],
        shinL: [70, 0, 0],
        thighR: [-30, 0, -w - 2],
        shinR: [62, 0, 0],
        upperArmL: [-165, 0, -18],
        lowerArmL: [-22, 0, -20],
        upperArmR: [-168, 0, 18],
        lowerArmR: [-20, 0, 20],
        handL: [-20, 0, 0],
        handR: [-20, 0, 0],
        hairBack: [22, 0, hair * 2.4],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 32, 0, 0],
        chest: [20, 0, 0],
        head: [20, 0, 0],
        thighL: [-46, 0, w + 3],
        shinL: [86, 0, 0],
        thighR: [-44, 0, -w - 3],
        shinR: [84, 0, 0],
        upperArmL: [-32, 0, 34],
        lowerArmL: [-12, 0, -10],
        upperArmR: [-34, 0, -34],
        lowerArmR: [-10, 0, 10],
        handL: [28, 0, 0],
        handR: [28, 0, 0],
        hairBack: [-44, 0, hair * 4.6],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 24, 0, 0],
        chest: [14, 0, 0],
        thighL: [-54, 0, w + 3],
        shinL: [100, 0, 0],
        thighR: [-52, 0, -w - 3],
        shinR: [98, 0, 0],
        upperArmL: [-10, 0, 48],
        lowerArmL: [-30, 0, -12],
        upperArmR: [-12, 0, -48],
        lowerArmR: [-28, 0, 12],
        hairBack: [-58, 0, hair * 5],
      });
      break;
    }
    case 'barrage': {
      windup = mergePose(stance, {
        spine: [profile.lean + 2, -8, 0],
        chest: [2, -12, 0],
        upperArmR: [18, 0, -30],
        lowerArmR: [-96, 0, 20],
        upperArmL: [12, 0, 28],
        lowerArmL: [-88, 0, -20],
        thighL: [-18, 0, w + 1],
        shinL: [40, 0, 0],
        thighR: [-16, 0, -w - 1],
        shinR: [36, 0, 0],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 2, 12, 0],
        chest: [4, 18, 0],
        hips: [0, -8, 0],
        upperArmR: [-90, 0, -8],
        lowerArmR: [-4, 0, 0],
        handR: [-4, 0, 0],
        upperArmL: [28, 0, 42],
        lowerArmL: [-74, 0, -24],
        thighL: [-22, 0, w + 1],
        shinL: [46, 0, 0],
        thighR: [-14, 0, -w - 1],
        shinR: [32, 0, 0],
        hairBack: [16, 0, hair * 2.6],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 4, 18, 0],
        chest: [5, 26, 0],
        hips: [0, -12, 0],
        upperArmR: [-96, 0, -4],
        lowerArmR: [-2, 0, 0],
        hairBack: [24, 0, hair * 3],
      });
      break;
    }
    case 'grab': {
      windup = mergePose(stance, {
        spine: [profile.lean + 2, 0, 0],
        chest: [2, 0, 0],
        head: [2, 0, 0],
        thighL: [-26, 0, w + 1],
        shinL: [54, 0, 0],
        thighR: [-24, 0, -w - 1],
        shinR: [50, 0, 0],
        upperArmL: [-50, 10, 32],
        lowerArmL: [-92, 0, -26],
        handL: [20, 0, 0],
        upperArmR: [-52, -10, -32],
        lowerArmR: [-94, 0, 26],
        handR: [20, 0, 0],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 8, 0, 0],
        chest: [6, 0, 0],
        head: [6, 0, 0],
        upperArmL: [-76, 0, 18],
        lowerArmL: [-24, 0, -6],
        handL: [30, 0, -10],
        upperArmR: [-78, 0, -18],
        lowerArmR: [-22, 0, 6],
        handR: [30, 0, 10],
        thighL: [-34, 0, w + 2],
        shinL: [62, 0, 0],
        thighR: [-32, 0, -w - 2],
        shinR: [60, 0, 0],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 6, 0, 0],
        chest: [10, 0, 0],
        upperArmL: [-30, 0, 30],
        lowerArmL: [-118, 0, -24],
        upperArmR: [-32, 0, -30],
        lowerArmR: [-120, 0, 24],
        handL: [40, 0, -12],
        handR: [40, 0, 12],
      });
      break;
    }
    case 'whip': {
      windup = mergePose(stance, {
        spine: [profile.lean - 2, -34, 0],
        chest: [4, -44, 0],
        hips: [0, 24, 0],
        head: [4, 24, 0],
        upperArmR: [18, 0, -54],
        lowerArmR: [-54, 0, 22],
        upperArmL: [-20, 0, 30],
        lowerArmL: [-66, 0, -18],
      });
      contact = mergePose(stance, {
        spine: [profile.lean + 4, 52 * power, 0],
        chest: [-4, 74 * power, 0],
        hips: [0, 50 * power, 0],
        head: [-8, -44, 0],
        upperArmR: [-108, -10, -36],
        lowerArmR: [-14, 0, 0],
        handR: [-20, 0, -12],
        upperArmL: [34, 0, 58],
        lowerArmL: [-46, 0, -18],
        thighL: [-30, 0, w + 2],
        shinL: [58, 0, 0],
        thighR: [-18, 0, -w - 2],
        shinR: [34, 0, 0],
        hairBack: [30, 0, hair * 4.4],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 8, 76 * power, 0],
        chest: [0, 98 * power, 0],
        hips: [0, 68 * power, 0],
        head: [-2, -64, 0],
        upperArmR: [-72, -20, 34],
        lowerArmR: [-20, 0, 0],
        upperArmL: [28, 0, 50],
        hairBack: [42, 0, hair * 5],
      });
      break;
    }
    case 'cast': {
      windup = mergePose(stance, {
        spine: [profile.lean + 6, 8, 0],
        chest: [-4, 12, 0],
        head: [-6, -8, 0],
        thighL: [-30, 0, w + 2],
        shinL: [62, 0, 0],
        thighR: [-28, 0, -w - 2],
        shinR: [58, 0, 0],
        upperArmL: [30, 0, 34],
        lowerArmL: [-106, 0, -34],
        upperArmR: [28, 0, -34],
        lowerArmR: [-108, 0, 34],
        handL: [20, 0, 0],
        handR: [20, 0, 0],
        hairBack: [-12, 0, hair * 2.4],
      });
      contact = mergePose(stance, {
        spine: [profile.lean - 10, 0, 0],
        chest: [6, 0, 0],
        head: [2, 0, 0],
        thighL: [-38, 0, w + 2],
        shinL: [72, 0, 0],
        thighR: [-24, 0, -w - 2],
        shinR: [48, 0, 0],
        upperArmL: [-82, 0, 24],
        lowerArmL: [-18, 0, -6],
        upperArmR: [-84, 0, -24],
        lowerArmR: [-16, 0, 6],
        handL: [-20, 0, 0],
        handR: [-20, 0, 0],
        hairBack: [-28, 0, hair * 3.6],
      });
      follow = mergePose(contact, {
        spine: [profile.lean - 14, 0, 0],
        chest: [8, 0, 0],
        upperArmL: [-90, 0, 20],
        lowerArmL: [-10, 0, -4],
        upperArmR: [-92, 0, -20],
        lowerArmR: [-8, 0, 4],
        hairBack: [-38, 0, hair * 4],
      });
      break;
    }
    case 'stomp': {
      windup = mergePose(stance, {
        spine: [profile.lean + 8, 0, 0],
        chest: [-6, 0, 0],
        head: [-10, 0, 0],
        thighR: [-118, 0, -w - 2],
        shinR: [64, 0, 0],
        footR: [-28, 0, 0],
        thighL: [-24, 0, w],
        shinL: [54, 0, 0],
        upperArmL: [-14, 0, 62],
        lowerArmL: [-58, 0, -16],
        upperArmR: [-16, 0, -62],
        lowerArmR: [-56, 0, 16],
        hairBack: [16, 0, hair * 2],
      });
      contact = mergePose(stance, {
        spine: [profile.lean + 18, 0, 0],
        chest: [-10, 0, 0],
        head: [-8, 0, 0],
        thighR: [-36, 0, -w - 3],
        shinR: [4, 0, 0],
        footR: [-8, 0, 0],
        thighL: [-52, 0, w + 2],
        shinL: [98, 0, 0],
        upperArmL: [28, 0, 58],
        lowerArmL: [-22, 0, -10],
        upperArmR: [30, 0, -58],
        lowerArmR: [-20, 0, 10],
        hairBack: [-32, 0, hair * 4.4],
      });
      follow = mergePose(contact, {
        spine: [profile.lean + 24, 0, 0],
        chest: [-6, 0, 0],
        thighL: [-60, 0, w + 2],
        shinL: [112, 0, 0],
        thighR: [-28, 0, -w - 3],
        shinR: [22, 0, 0],
        upperArmL: [38, 0, 48],
        upperArmR: [40, 0, -48],
        hairBack: [-44, 0, hair * 4.8],
      });
      break;
    }
    default:
      windup = stance;
      contact = stance;
      follow = stance;
      break;
  }

  const end = stance;
  const roots = jitterRoots(
    profile,
    seed,
    air
      ? [0.04, 0.06, 0.04, 0.02]
      : tag === 'sweep'
        ? [-0.22, -0.34, -0.3, -0.03]
        : tag === 'axeKick' || tag === 'stomp' || tag === 'greatSlash' || tag === 'airSlam'
          ? [0.05, -0.16, -0.22, -0.03]
          : tag === 'uppercut' || tag === 'roundhouse' || tag === 'airKick'
            ? [-0.12, 0.05, 0.08, -0.02]
            : tag === 'weaponSlash' || tag === 'whip'
              ? [-0.03, -0.05, -0.08, 0]
              : [-0.02, 0.01, 0.015, 0],
  );

  const poseSeed = `${profile.id}:${seed}:${tag}`;
  return {
    stance: applyJitter(stance, `${poseSeed}:stance`, 0.8),
    windup: applyJitter(windup, `${poseSeed}:wind`, 1.0),
    contact: applyJitter(contact, `${poseSeed}:contact`, 0.9),
    follow: applyJitter(follow, `${poseSeed}:follow`, 1.0),
    end: applyJitter(end, `${poseSeed}:end`, 0.7),
    windupRoot: roots[0],
    contactRoot: roots[1],
    followRoot: roots[2],
    endRoot: roots[3],
  };
}

/**
 * The signature finish for rush/barrage specials: a rising launcher that reads
 * differently from the rapid contacts that precede it.
 */
export function finisherPoses(profile: MotionProfile, seed: string): StrikePoses {
  return buildStrikePoses(profile, profile.weapon ? 'greatSlash' : 'uppercut', `${seed}:finisher`, { heavy: true });
}

/* -------------------------------------------------------------------------- */
/* Special-specific poses                                                     */
/* -------------------------------------------------------------------------- */

export function leapPose(profile: MotionProfile, seed: string): PartialPose {
  const pose: PartialPose = {
    spine: [profile.lean - 8, 0, 0],
    chest: [4, 0, 0],
    head: [-6, 0, 0],
    thighL: [-72, 0, profile.stanceWidth * 0.8],
    shinL: [108, 0, 0],
    footL: [-28, 0, 0],
    thighR: [-58, 0, -profile.stanceWidth * 0.8],
    shinR: [96, 0, 0],
    footR: [-22, 0, 0],
    upperArmL: [-52, 0, 62],
    lowerArmL: [-32, 0, -14],
    upperArmR: [-54, 0, -62],
    lowerArmR: [-30, 0, 14],
    hairBack: [34, 0, profile.hairFlow * 3],
    coatL: [56, 0, 16],
    coatR: [56, 0, -16],
    sash: [48, 0, 0],
  };
  return applyJitter(pose, `${profile.id}:leap:${seed}`, 0.9);
}

export function divePose(profile: MotionProfile, seed: string): PartialPose {
  const pose: PartialPose = {
    spine: [profile.lean + 12, 0, 0],
    chest: [-8, 0, 0],
    head: [-18, 0, 0],
    thighL: [-24, 0, profile.stanceWidth * 0.9],
    shinL: [22, 0, 0],
    thighR: [-36, 0, -profile.stanceWidth * 0.9],
    shinR: [30, 0, 0],
    upperArmL: [-30, 0, 28],
    lowerArmL: [-8, 0, -6],
    upperArmR: [-32, 0, -28],
    lowerArmR: [-6, 0, 6],
    handL: [30, 0, 0],
    handR: [30, 0, 0],
    hairBack: [-50, 0, profile.hairFlow * 4],
    coatL: [-50, 0, 18],
    coatR: [-50, 0, -18],
    sash: [-44, 0, 0],
  };
  return applyJitter(pose, `${profile.id}:dive:${seed}`, 0.9);
}

export function vanishPose(profile: MotionProfile, seed: string): PartialPose {
  const stance = stanceFor(profile, 0, 'vanish');
  const pose = mergePose(stance, {
    spine: [profile.lean - 14, 0, 0],
    chest: [10, 0, 0],
    head: [10, 0, 0],
    thighL: [-42, 0, profile.stanceWidth + 2],
    shinL: [88, 0, 0],
    thighR: [-40, 0, -profile.stanceWidth - 2],
    shinR: [86, 0, 0],
    upperArmL: [-58, 0, 32],
    lowerArmL: [-110, 0, -38],
    handL: [0, 0, -24],
    upperArmR: [-22, 0, -30],
    lowerArmR: [-78, 0, 22],
    hairBack: [-30, 0, profile.hairFlow * 2],
    coatL: [-24, 0, 12],
    coatR: [-24, 0, -12],
  });
  return applyJitter(pose, `${profile.id}:vanish:${seed}`, 0.8);
}

export function pulsePose(profile: MotionProfile, seed: string): PartialPose {
  const stance = stanceFor(profile, 0, 'pulse');
  const pose = mergePose(stance, {
    spine: [profile.lean - 6, 0, 0],
    chest: [6, 0, 0],
    head: [4, 0, 0],
    thighL: [-38, 0, profile.stanceWidth + 3],
    shinL: [78, 0, 0],
    thighR: [-36, 0, -profile.stanceWidth - 3],
    shinR: [76, 0, 0],
    upperArmL: [-62, 0, 38],
    lowerArmL: [-14, 0, -12],
    upperArmR: [-64, 0, -38],
    lowerArmR: [-12, 0, 12],
    hairBack: [-34, 0, profile.hairFlow * 3.2],
    coatL: [-20, 0, 16],
    coatR: [-20, 0, -16],
  });
  return applyJitter(pose, `${profile.id}:pulse:${seed}`, 0.9);
}

export function resonancePose(profile: MotionProfile, phase: number, seed: string): PartialPose {
  const pose = chargePose(profile, 0.55 + Math.sin(phase * Math.PI * 2) * 0.3);
  return applyJitter(pose, `${profile.id}:resonance:${seed}:${Math.round(phase * 8)}`, 0.7);
}

/** Spectral stand flourish. Presentation-only; the rig itself is not duplicated. */
export function spectralPose(profile: MotionProfile, seed: string): PartialPose {
  const stance = stanceFor(profile, 0, 'spectral');
  const pose = mergePose(stance, {
    spine: [profile.lean + 4, -30, 0],
    chest: [2, -42, 0],
    hips: [0, 20, 0],
    head: [-4, 34, -8],
    upperArmL: [-56, 30, 62],
    lowerArmL: [-58, 0, -28],
    handL: [0, 0, -30],
    upperArmR: [-96, -22, -34],
    lowerArmR: [-16, 0, 0],
    handR: [20, 0, 0],
    thighL: [-18, 0, profile.stanceWidth + 2],
    shinL: [38, 0, 0],
    thighR: [-8, 0, -profile.stanceWidth - 4],
    hairBack: [18, 0, profile.hairFlow * 5],
    coatL: [34, 0, 18],
    coatR: [34, 0, -18],
  });
  return applyJitter(pose, `${profile.id}:spectral:${seed}`, 1.0);
}

/* -------------------------------------------------------------------------- */
/* Special kind -> motion tag mapping                                         */
/* -------------------------------------------------------------------------- */

export function motionForSpecial(kind: SpecialKind): MotionTag {
  switch (kind) {
    case 'beam':
    case 'projectile':
    case 'bomb':
    case 'zone':
    case 'buff':
    case 'clone':
      return 'cast';
    case 'rush':
    case 'barrage':
      return 'barrage';
    case 'teleport':
      return 'whip';
    case 'slam':
      return 'stomp';
    case 'counter':
      return 'weaponSlash';
    case 'grab':
      return 'grab';
    case 'stand':
      return 'barrage';
    case 'meteor':
      return 'airSlam';
    default:
      return 'cast';
  }
}
