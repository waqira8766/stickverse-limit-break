import { beforeAll, describe, expect, it } from 'vitest';
import { Bone, Group, InstancedMesh, Matrix4, Object3D, Scene, Vector3 } from 'three';
import type { BoneName } from '../../src/animation/types';
import { FIXED_DT } from '../../src/core/constants';
import { Rng } from '../../src/core/Rng';
import type { FighterRig, RigStyle } from '../../src/fighters/Rig';
import { DebrisSystem } from '../../src/physics/DebrisSystem';
import { JoltAdapter } from '../../src/physics/JoltAdapter';
import { PhysicsWorld } from '../../src/physics/PhysicsWorld';
import type { BodyTransform } from '../../src/physics/types';

/**
 * Physics-layer tests.
 *
 * `jolt-physics/wasm-compat` embeds its WASM as base64 and loads fine under
 * Node, so these run against real Jolt. The no-op fallback path is covered
 * separately by passing `null` as the adapter override to `PhysicsWorld.create`.
 * Everything here is presentation-only: nothing reads combat state and nothing
 * here is allowed to gate gameplay.
 */

const STYLE: RigStyle = {
  id: 'physics-test',
  skin: '#e8b98f',
  skinShadow: '#c9986f',
  hair: '#2b2233',
  hairShadow: '#1a1420',
  primary: '#3d5a99',
  secondary: '#e8e8f2',
  accent: '#e8bb77',
  trim: '#151522',
  boots: '#2a2a3a',
  eye: '#66e0ff',
  aura: '#66ccff',
  energy: '#8ef2ff',
  hairType: 'spiky',
  outfit: 'gi',
  scale: 1,
};

/** Flat stick-figure bone layout; world positions equal local positions at the origin. */
const BONE_POSITIONS: ReadonlyArray<readonly [BoneName, number, number, number]> = [
  ['hips', 0, 0.92, 0],
  ['spine', 0, 1.08, 0],
  ['chest', 0, 1.28, 0],
  ['neck', 0, 1.46, 0],
  ['head', 0, 1.62, 0],
  ['upperArmL', 0.18, 1.4, 0],
  ['lowerArmL', 0.18, 1.14, 0],
  ['handL', 0.18, 0.92, 0],
  ['upperArmR', -0.18, 1.4, 0],
  ['lowerArmR', -0.18, 1.14, 0],
  ['handR', -0.18, 0.92, 0],
  ['thighL', 0.1, 0.86, 0],
  ['shinL', 0.1, 0.5, 0],
  ['footL', 0.1, 0.08, 0.05],
  ['thighR', -0.1, 0.86, 0],
  ['shinR', -0.1, 0.5, 0],
  ['footR', -0.1, 0.08, 0.05],
];

function createMockRig(): FighterRig {
  const root = new Group();
  const bones = new Map<BoneName, Bone>();
  for (const [name, x, y, z] of BONE_POSITIONS) {
    const bone = new Bone();
    bone.name = name;
    bone.position.set(x, y, z);
    root.add(bone);
    bones.set(name, bone);
  }
  root.updateMatrixWorld(true);
  // Ragdoll only needs `root` and `bones`; the full rig builds canvas-backed
  // face textures that do not exist under Node.
  return { root, bones } as unknown as FighterRig;
}

/** Collects every instance transform in the scene to prove nothing went NaN. */
function sceneInstanceMatrices(scene: Scene, scratch = new Matrix4()): number[][] {
  const rows: number[][] = [];
  scene.traverse((child) => {
    if (!(child instanceof InstancedMesh)) return;
    for (let i = 0; i < child.count; i++) {
      child.getMatrixAt(i, scratch);
      rows.push([...scratch.elements]);
    }
  });
  return rows;
}

function collectObject3Ds(scene: Scene): Object3D[] {
  const out: Object3D[] = [];
  scene.traverse((child) => out.push(child));
  return out;
}

function expectFiniteObjects(scene: Scene): void {
  for (const node of collectObject3Ds(scene)) {
    expect(Number.isFinite(node.position.x), 'node.position.x').toBe(true);
    expect(Number.isFinite(node.position.y), 'node.position.y').toBe(true);
    expect(Number.isFinite(node.position.z), 'node.position.z').toBe(true);
    expect(Number.isFinite(node.quaternion.w), 'node.quaternion.w').toBe(true);
  }
}

describe('PhysicsWorld with real Jolt (Node wasm-compat)', () => {
  let scene: Scene;
  let world: PhysicsWorld;

  beforeAll(async () => {
    scene = new Scene();
    world = await PhysicsWorld.create({ scene, rng: new Rng(1234) });
  });

  it('loads the wasm-compat module and reports ready', () => {
    expect(world.ready).toBe(true);
    expect(world.bodyCount).toBe(0);
  });

  it('builds exactly the 6-piece arena shell and rebuilds it in place', () => {
    world.addArenaColliders(12.5, 2.6);
    expect(world.bodyCount).toBe(6);
    world.addArenaColliders(10, 2.6);
    expect(world.bodyCount).toBe(6);
    // Non-finite extents must be ignored, not thrown on or baked in.
    world.addArenaColliders(Number.NaN, 2.6);
    expect(world.bodyCount).toBe(6);
    world.addArenaColliders(12.5, 2.6);
    expect(world.bodyCount).toBe(6);
  });

  it('spawns finite debris and cleans its bodies up', () => {
    world.spawnDebris(new Vector3(0, 1.2, 0), new Vector3(3, 5, 0));
    const chunks = world.debrisCount;
    expect(chunks).toBeGreaterThan(0);
    expect(world.bodyCount).toBe(6 + chunks);
    // Presentation sync leaves finite instance matrices.
    world.update(0.016);
    for (const row of sceneInstanceMatrices(scene)) {
      for (const value of row) expect(Number.isFinite(value)).toBe(true);
    }
    // update() clamps each call to 0.1 s, so age the bursts out in slices.
    for (let i = 0; i < 90; i++) world.update(0.1); // 9 s > LIFETIME (8 s)
    expect(world.debrisCount).toBe(0);
    expect(world.bodyCount).toBe(6);
  });

  it('ignores non-finite debris requests', () => {
    world.spawnDebris(new Vector3(Number.NaN, 1, 0), new Vector3(1, 1, 1));
    world.spawnDebris(new Vector3(0, 1, 0), new Vector3(Number.POSITIVE_INFINITY, 0, 0));
    world.spawnDebris(new Vector3(0, 1, 0), new Vector3(0, 0, Number.NaN));
    expect(world.debrisCount).toBe(0);
    expect(world.bodyCount).toBe(6);
  });

  it('spawns a ragdoll from a minimal mock rig, keeps it finite, and cleans up', () => {
    const handle = world.spawnRagdoll(createMockRig(), STYLE, new Vector3(4, 3, 0));
    expect(handle).not.toBeNull();
    expect(handle!.active).toBe(true);
    expect(world.ragdollCount).toBe(1);
    for (let i = 0; i < 90; i++) world.step(FIXED_DT);
    world.update(0.016);
    expectFiniteObjects(scene);
    for (const node of collectObject3Ds(scene)) {
      expect(Math.abs(node.position.x)).toBeLessThan(40);
      expect(node.position.y).toBeGreaterThan(-30);
      expect(node.position.y).toBeLessThan(40);
    }
    handle!.dispose();
    expect(handle!.active).toBe(false);
    expect(world.ragdollCount).toBe(0);
    expect(world.bodyCount).toBe(6);
  });

  it('evicts the oldest ragdoll beyond the presentation budget', () => {
    const first = world.spawnRagdoll(createMockRig(), STYLE, new Vector3(0, 2, 0));
    const second = world.spawnRagdoll(createMockRig(), STYLE, new Vector3(0, 2, 0));
    expect(first).not.toBeNull();
    expect(second).not.toBeNull();
    expect(world.ragdollCount).toBe(2);
    const third = world.spawnRagdoll(createMockRig(), STYLE, new Vector3(0, 2, 0));
    expect(third).not.toBeNull();
    expect(world.ragdollCount).toBe(2);
    expect(first!.active).toBe(false);
    expect(second!.active).toBe(true);
    world.clear();
    expect(world.ragdollCount).toBe(0);
    expect(world.bodyCount).toBe(6);
  });

  it('stays finite and leak-free across repeated fixed steps', () => {
    world.spawnDebris(new Vector3(2, 1.5, 0), new Vector3(2, 4, -1));
    const chunks = world.debrisCount;
    for (let i = 0; i < 240; i++) {
      world.step(FIXED_DT);
      if (i % 30 === 0) world.update(0.016);
    }
    expect(world.bodyCount).toBe(6 + chunks);
    expectFiniteObjects(scene);
    for (const row of sceneInstanceMatrices(scene)) {
      const px = row[12];
      const py = row[13];
      const pz = row[14];
      expect(Number.isFinite(px)).toBe(true);
      expect(Number.isFinite(py)).toBe(true);
      expect(Number.isFinite(pz)).toBe(true);
      expect(py).toBeGreaterThan(-20);
      expect(py).toBeLessThan(30);
      expect(Math.abs(px)).toBeLessThan(30);
      expect(Math.abs(pz)).toBeLessThan(30);
    }
  });

  it('tolerates non-finite and zero deltas', () => {
    expect(() => world.step(Number.NaN)).not.toThrow();
    expect(() => world.step(-0.5)).not.toThrow();
    expect(() => world.step(0)).not.toThrow();
    expect(() => world.update(Number.NaN)).not.toThrow();
    expect(world.ready).toBe(true);
  });

  it('disposes every body exactly once and is idempotent', () => {
    world.spawnDebris(new Vector3(0, 1, 0), new Vector3(1, 2, 0));
    world.spawnRagdoll(createMockRig(), STYLE, new Vector3(0, 2, 0));
    expect(world.bodyCount).toBeGreaterThan(6);
    world.dispose();
    expect(world.bodyCount).toBe(0);
    expect(world.ready).toBe(false);
    // Post-dispose calls must be silent no-ops, not crashes or resurrects.
    expect(() => world.step(FIXED_DT)).not.toThrow();
    expect(() => world.update(0.016)).not.toThrow();
    expect(() => world.spawnDebris(new Vector3(0, 1, 0), new Vector3(1, 1, 0))).not.toThrow();
    expect(() => world.dispose()).not.toThrow();
    expect(world.bodyCount).toBe(0);
  });
});

describe('PhysicsWorld fallback (no WASM adapter)', () => {
  it('is a complete no-op world that never throws', async () => {
    const scene = new Scene();
    const world = await PhysicsWorld.create({ scene, rng: new Rng(77) }, null);
    expect(world.ready).toBe(false);
    expect(() => world.addArenaColliders(12.5, 2.6)).not.toThrow();
    expect(() => world.spawnDebris(new Vector3(0, 1, 0), new Vector3(1, 2, 3))).not.toThrow();
    expect(world.spawnRagdoll(createMockRig(), STYLE, new Vector3(1, 1, 0))).toBeNull();
    expect(() => world.step(FIXED_DT)).not.toThrow();
    expect(() => world.step(Number.NaN)).not.toThrow();
    expect(() => world.update(0.016)).not.toThrow();
    expect(() => world.clear()).not.toThrow();
    expect(world.bodyCount).toBe(0);
    expect(world.debrisCount).toBe(0);
    expect(world.ragdollCount).toBe(0);
    expect(() => world.dispose()).not.toThrow();
    expect(world.bodyCount).toBe(0);
  });
});

describe('JoltAdapter', () => {
  let adapter: JoltAdapter;

  beforeAll(async () => {
    const created = await JoltAdapter.create();
    expect(created).not.toBeNull();
    adapter = created!;
  });

  it('creates bodies and reads finite transforms back', () => {
    const handle = adapter.createBox({ x: 0.2, y: 0.2, z: 0.2 }, { x: 0, y: 1.5, z: 0 }, { x: 0, y: 0, z: 0, w: 1 });
    expect(handle).toBeGreaterThan(0);
    expect(adapter.bodyCount).toBe(1);
    const transform: BodyTransform = { px: 0, py: 0, pz: 0, qx: 0, qy: 0, qz: 0, qw: 1 };
    expect(adapter.readBodyTransform(handle, transform)).toBe(true);
    expect(Number.isFinite(transform.px)).toBe(true);
    expect(Number.isFinite(transform.py)).toBe(true);
    expect(Number.isFinite(transform.pz)).toBe(true);
    // Unknown handles read as "no transform", not as garbage.
    expect(adapter.readBodyTransform(9999, transform)).toBe(false);
    adapter.removeBody(handle);
    expect(adapter.bodyCount).toBe(0);
    expect(adapter.readBodyTransform(handle, transform)).toBe(false);
  });

  it('rejects non-finite spawn parameters instead of creating poisoned bodies', () => {
    const base = adapter.bodyCount;
    expect(adapter.createBox({ x: Number.NaN, y: 0.2, z: 0.2 }, { x: 0, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 1 })).toBe(0);
    expect(adapter.createBox({ x: 0.2, y: 0.2, z: 0.2 }, { x: Number.NaN, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 1 })).toBe(0);
    expect(adapter.createSphere(Number.NaN, { x: 0, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 1 })).toBe(0);
    expect(adapter.createCapsule(0.2, 0.1, { x: Number.POSITIVE_INFINITY, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 1 })).toBe(0);
    expect(adapter.bodyCount).toBe(base);
  });

  it('sanitizes zero-length quaternions to identity', () => {
    const handle = adapter.createBox({ x: 0.2, y: 0.2, z: 0.2 }, { x: 0, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 0 });
    expect(handle).toBeGreaterThan(0);
    const transform: BodyTransform = { px: 0, py: 0, pz: 0, qx: 0, qy: 0, qz: 0, qw: 1 };
    expect(adapter.readBodyTransform(handle, transform)).toBe(true);
    expect(Math.abs(transform.qw)).toBeCloseTo(1, 5);
    adapter.removeBody(handle);
  });

  it('ignores non-finite impulses and deltas', () => {
    const handle = adapter.createSphere(0.2, { x: 0, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 1 });
    expect(() => adapter.addImpulse(handle, Number.NaN, 1, 0)).not.toThrow();
    expect(() => adapter.addAngularImpulse(handle, 0, Number.POSITIVE_INFINITY, 0)).not.toThrow();
    expect(() => adapter.step(Number.NaN)).not.toThrow();
    expect(() => adapter.step(-1)).not.toThrow();
    adapter.step(FIXED_DT);
    adapter.removeBody(handle);
  });

  it('releases all bodies and filters on dispose', () => {
    const filter = adapter.createCollisionFilter(2);
    expect(filter).toBeGreaterThan(0);
    const a = adapter.createSphere(0.15, { x: 0, y: 2, z: 0 }, { x: 0, y: 0, z: 0, w: 1 }, { collisionFilter: filter, subGroup: 0 });
    const b = adapter.createSphere(0.15, { x: 0, y: 2.4, z: 0 }, { x: 0, y: 0, z: 0, w: 1 }, { collisionFilter: filter, subGroup: 1 });
    expect(a).toBeGreaterThan(0);
    expect(b).toBeGreaterThan(0);
    adapter.addArenaColliders(8, 3);
    expect(adapter.bodyCount).toBe(8); // 6-piece shell + 2 spheres
    adapter.dispose();
    expect(adapter.ready).toBe(false);
    expect(adapter.bodyCount).toBe(0);
    expect(() => adapter.step(FIXED_DT)).not.toThrow();
    expect(adapter.createSphere(0.2, { x: 0, y: 1, z: 0 }, { x: 0, y: 0, z: 0, w: 1 })).toBe(0);
    expect(adapter.removeBody(a)).toBeUndefined();
  });
});

describe('DebrisSystem pooling and runaway culling', () => {
  it('reuses burst materials instead of leaking clones', async () => {
    const created = await JoltAdapter.create();
    expect(created).not.toBeNull();
    const jolt = created!;
    const scene = new Scene();
    const debris = new DebrisSystem(scene, jolt);
    try {
      debris.spawn(new Vector3(0, 1, 0), new Vector3(2, 3, 0), undefined, new Rng(9));
      expect(debris.chunkCount).toBeGreaterThan(0);
      // tick() clamps each call to 0.1 s, so age the burst out in slices.
      for (let i = 0; i < 90; i++) debris.tick(0.1); // 9 s > LIFETIME (8 s)
      expect(debris.chunkCount).toBe(0);
      const pooledAfterFirst = pooledCount(debris);
      expect(pooledAfterFirst).toBeGreaterThan(0);
      debris.spawn(new Vector3(0, 1, 0), new Vector3(-2, 3, 1), undefined, new Rng(9));
      expect(debris.chunkCount).toBeGreaterThan(0);
      // The second burst reused a pooled material, so the pool drained again.
      expect(pooledCount(debris)).toBe(pooledAfterFirst - 1);
      debris.dispose();
      expect(pooledCount(debris)).toBe(0);
    } finally {
      jolt.dispose();
    }
  });

  it('culls bodies that escape below the kill plane', async () => {
    const created = await JoltAdapter.create();
    expect(created).not.toBeNull();
    const jolt = created!;
    const scene = new Scene();
    const debris = new DebrisSystem(scene, jolt);
    try {
      // Deliberately no arena colliders: nothing stops the burst from
      // leaving the world, which is exactly the runaway case the kill
      // plane exists for. (With the shell in place the walls + 32 u/s
      // velocity cap make escape practically unreachable.)
      debris.spawn(new Vector3(0, 1, 0), new Vector3(0, -1e6, 0), undefined, new Rng(9));
      const spawned = debris.chunkCount;
      expect(spawned).toBeGreaterThan(0);
      expect(jolt.bodyCount).toBe(spawned);
      for (let i = 0; i < 120; i++) {
        jolt.step(FIXED_DT);
        debris.sync();
      }
      // Every chunk fell past y = -24 and had its body destroyed.
      expect(jolt.bodyCount).toBe(0);
      // The visual instances collapsed to zero scale instead of NaN.
      const scratch = new Matrix4();
      scene.traverse((child) => {
        if (!(child instanceof InstancedMesh)) return;
        for (let i = 0; i < child.count; i++) {
          child.getMatrixAt(i, scratch);
          for (const value of scratch.elements) expect(Number.isFinite(value)).toBe(true);
        }
      });
    } finally {
      jolt.dispose();
    }
  });
});

/** Reads the private material pool just enough to assert pooling behaviour. */
function pooledCount(debris: DebrisSystem): number {
  const pool = (debris as unknown as { materialPool: unknown[] }).materialPool;
  return pool.length;
}
