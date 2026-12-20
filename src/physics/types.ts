import type { Group } from 'three';

/**
 * Public handle for a cosmetic KO ragdoll.
 *
 * The handle is intentionally tiny: the world owns stepping and cleanup, the
 * caller only needs to know whether the ragdoll still exists and, optionally,
 * where its presentation root sits.
 */
export interface RagdollHandle {
  readonly active: boolean;
  readonly root: Group;
  dispose(): void;
}

/** Structural vector type accepted by the Jolt adapter (THREE.Vector3 works). */
export interface Vec3Like {
  readonly x: number;
  readonly y: number;
  readonly z: number;
}

/** Structural quaternion type accepted by the Jolt adapter (THREE.Quaternion works). */
export interface QuatLike {
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly w: number;
}

/**
 * Reusable, allocation-free transform scratch space used when copying a Jolt
 * body transform into a THREE mesh.
 */
export interface BodyTransform {
  px: number;
  py: number;
  pz: number;
  qx: number;
  qy: number;
  qz: number;
  qw: number;
}

export function createBodyTransform(): BodyTransform {
  return { px: 0, py: 0, pz: 0, qx: 0, qy: 0, qz: 0, qw: 1 };
}
