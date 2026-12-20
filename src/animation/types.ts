import type { Quaternion } from 'three';

export const BONE_NAMES = [
  'hips',
  'spine',
  'chest',
  'neck',
  'head',
  'shoulderL',
  'upperArmL',
  'lowerArmL',
  'handL',
  'shoulderR',
  'upperArmR',
  'lowerArmR',
  'handR',
  'thighL',
  'shinL',
  'footL',
  'thighR',
  'shinR',
  'footR',
  'hairBack',
  'hairL',
  'hairR',
  'bandTail',
  'sash',
  'coatL',
  'coatR',
  'tail1',
  'tail2',
] as const;

export type BoneName = (typeof BONE_NAMES)[number];
export type EulerDegrees = readonly [number, number, number];
export type PartialPose = Partial<Record<BoneName, EulerDegrees>>;

export interface PoseKey {
  /** Local tick inside the clip. */
  tick: number;
  pose: PartialPose;
  /** Easing used from this key to the next. */
  ease?: 'linear' | 'smooth' | 'out' | 'in' | 'snap' | 'overshoot';
  /** Vertical offset of the rig bone root in world units. */
  rootY?: number;
}

export interface Clip {
  id: string;
  /** Length in 60 Hz ticks. */
  length: number;
  loop: boolean;
  keys: PoseKey[];
  /** Optional override of the top-level hip bone rotation for torso-facing moves. */
  snapEnd?: boolean;
}

export interface CompiledPose {
  rotations: Record<BoneName, Quaternion>;
  rootY: number;
}

export interface ClipPlayOptions {
  fadeTicks?: number;
  restart?: boolean;
  speed?: number;
}

export interface AnimatorSnapshot {
  current: string;
  previous: string | null;
  localTick: number;
  fade: number;
  frozen: boolean;
}

export interface LocomotionState {
  mode: 'idle' | 'run' | 'walk' | 'crouch' | 'air' | 'dash' | 'block' | 'charge' | 'stun' | 'ko' | 'win' | 'intro';
  speed: number;
  grounded: boolean;
  facingTarget: number;
}
