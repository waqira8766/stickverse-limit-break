import { Euler, MathUtils, Quaternion } from 'three';
import { BONE_NAMES, type BoneName, type Clip, type CompiledPose, type PartialPose, type PoseKey } from './types';
import { easeInCubic, easeOutBack, easeOutCubic, smoothstep } from '../core/math';

export const BASE_POSE: Required<PartialPose> = {
  hips: [0, 0, 0],
  spine: [-2, 0, 0],
  chest: [2, 0, 0],
  neck: [0, 0, 0],
  head: [0, 0, 0],
  shoulderL: [0, 0, -2],
  upperArmL: [0, 0, 7],
  lowerArmL: [-7, 0, 0],
  handL: [0, 0, 0],
  shoulderR: [0, 0, 2],
  upperArmR: [0, 0, -7],
  lowerArmR: [-7, 0, 0],
  handR: [0, 0, 0],
  thighL: [-3, 0, 4],
  shinL: [7, 0, 0],
  footL: [-4, 0, 0],
  thighR: [-3, 0, -4],
  shinR: [7, 0, 0],
  footR: [-4, 0, 0],
  hairBack: [0, 0, 0],
  hairL: [0, 0, 0],
  hairR: [0, 0, 0],
  bandTail: [0, 0, 0],
  sash: [0, 0, 0],
  coatL: [0, 0, 0],
  coatR: [0, 0, 0],
  tail1: [52, 0, 0],
  tail2: [18, 0, 0],
};

const EULER = new Euler();
const scratchQ = new Quaternion();

function compileRotations(pose: PartialPose, base?: PartialPose): Record<BoneName, Quaternion> {
  const rotations = {} as Record<BoneName, Quaternion>;
  for (const bone of BONE_NAMES) {
    const deg = pose[bone] ?? base?.[bone] ?? BASE_POSE[bone];
    EULER.set(MathUtils.degToRad(deg[0]), MathUtils.degToRad(deg[1]), MathUtils.degToRad(deg[2]), 'XYZ');
    rotations[bone] = new Quaternion().setFromEuler(EULER);
  }
  return rotations;
}

export function poseToQuaternions(pose: PartialPose): Record<BoneName, Quaternion> {
  return compileRotations(pose);
}

export function fullPose(pose: PartialPose): Required<PartialPose> {
  return { ...BASE_POSE, ...pose };
}

function ease(name: NonNullable<PoseKey['ease']>, t: number): number {
  switch (name) {
    case 'linear':
      return t;
    case 'out':
      return easeOutCubic(t);
    case 'in':
      return easeInCubic(t);
    case 'snap':
      return t < 0.82 ? 0 : 1;
    case 'overshoot':
      return easeOutBack(t);
    case 'smooth':
    default:
      return smoothstep(t);
  }
}

interface CompiledKey {
  tick: number;
  rotations: Record<BoneName, Quaternion>;
  rootY: number;
  ease: NonNullable<PoseKey['ease']>;
}

export class CompiledClip {
  readonly id: string;
  readonly length: number;
  readonly loop: boolean;
  private readonly keys: CompiledKey[];

  constructor(clip: Clip) {
    if (clip.keys.length === 0) throw new Error(`Clip ${clip.id} has no keys`);
    this.id = clip.id;
    this.length = Math.max(1, clip.length);
    this.loop = clip.loop;
    this.keys = clip.keys
      .map((key) => ({
        tick: Math.max(0, Math.min(this.length, key.tick)),
        rotations: compileRotations(key.pose),
        rootY: key.rootY ?? 0,
        ease: key.ease ?? 'smooth',
      }))
      .sort((a, b) => a.tick - b.tick);
  }

  evaluate(tick: number, out: CompiledPose): CompiledPose {
    let t = tick;
    if (this.loop) {
      t = ((t % this.length) + this.length) % this.length;
    } else {
      t = Math.max(0, Math.min(this.length, t));
    }
    const keys = this.keys;
    if (keys.length === 1) {
      for (const bone of BONE_NAMES) out.rotations[bone].copy(keys[0].rotations[bone]);
      out.rootY = keys[0].rootY;
      return out;
    }
    let a = keys[0];
    let b = keys[keys.length - 1];
    for (let i = 0; i < keys.length - 1; i++) {
      if (t >= keys[i].tick && t <= keys[i + 1].tick) {
        a = keys[i];
        b = keys[i + 1];
        break;
      }
    }
    if (t <= keys[0].tick) {
      a = keys[0];
      b = keys[0];
    } else if (t >= keys[keys.length - 1].tick) {
      a = keys[keys.length - 1];
      b = a;
    }
    const span = b.tick - a.tick;
    const raw = span <= 0 ? 1 : (t - a.tick) / span;
    const k = ease(a.ease, raw);
    for (const bone of BONE_NAMES) {
      out.rotations[bone].copy(a.rotations[bone]).slerp(b.rotations[bone], k);
    }
    out.rootY = a.rootY + (b.rootY - a.rootY) * k;
    return out;
  }

  lastPose(out: CompiledPose): CompiledPose {
    const key = this.keys[this.keys.length - 1];
    for (const bone of BONE_NAMES) out.rotations[bone].copy(key.rotations[bone]);
    out.rootY = key.rootY;
    return out;
  }
}

export function makeEmptyPose(): CompiledPose {
  const rotations = {} as Record<BoneName, Quaternion>;
  for (const bone of BONE_NAMES) rotations[bone] = new Quaternion();
  return { rotations, rootY: 0 };
}

export function blendPose(out: CompiledPose, a: CompiledPose, b: CompiledPose, weight: number): CompiledPose {
  const w = Math.max(0, Math.min(1, weight));
  for (const bone of BONE_NAMES) {
    out.rotations[bone].copy(a.rotations[bone]).slerp(b.rotations[bone], w);
  }
  out.rootY = a.rootY + (b.rootY - a.rootY) * w;
  return out;
}

export function copyPose(out: CompiledPose, source: CompiledPose): CompiledPose {
  for (const bone of BONE_NAMES) out.rotations[bone].copy(source.rotations[bone]);
  out.rootY = source.rootY;
  return out;
}

/** Handy utility for tests and tooling. */
export function quatAngle(a: Quaternion, b: Quaternion): number {
  scratchQ.copy(a).invert().multiply(b);
  return 2 * Math.acos(Math.min(1, Math.abs(scratchQ.w)));
}
