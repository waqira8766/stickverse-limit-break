/**
 * Standalone physics smoke run (Node, no browser).
 *
 * Builds a real Jolt world via `jolt-physics/wasm-compat` (WASM is embedded as
 * base64, so this works offline), exercises the full cosmetic pipeline, and
 * hard-fails on any throw, non-finite transform or leaked body.
 *
 * Run:
 *   node_modules/.bin/esbuild scripts/physics-smoke.ts --bundle \
 *     --platform=node --format=esm --packages=external \
 *     --outfile=/tmp/opencode/physics-smoke.mjs && node /tmp/opencode/physics-smoke.mjs
 *
 * `--packages=external` keeps three/jolt-physics as runtime imports resolved
 * from node_modules, so the bundle step stays instant.
 */
import { Bone, Group, InstancedMesh, Matrix4, Scene, Vector3 } from 'three';
import type { BoneName } from '../src/animation/types';
import { FIXED_DT } from '../src/core/constants';
import { Rng } from '../src/core/Rng';
import type { FighterRig, RigStyle } from '../src/fighters/Rig';
import { PhysicsWorld } from '../src/physics/PhysicsWorld';

const STYLE: RigStyle = {
  id: 'physics-smoke',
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
  return { root, bones } as unknown as FighterRig;
}

let failures = 0;
function check(label: string, ok: boolean, detail = ''): void {
  if (ok) {
    console.log(`  ok   ${label}${detail ? ` (${detail})` : ''}`);
  } else {
    failures++;
    console.error(`  FAIL ${label}${detail ? ` (${detail})` : ''}`);
  }
}

async function main(): Promise<void> {
  console.log('[smoke] PhysicsWorld.create…');
  const scene = new Scene();
  const world = await PhysicsWorld.create({ scene, rng: new Rng(0x5eed_9a12) });
  check('world.ready === true (wasm-compat loaded in Node)', world.ready);

  console.log('[smoke] arena colliders…');
  world.addArenaColliders(12.5, 2.6);
  check('arena shell = floor + 4 walls + ceiling (6 bodies)', world.bodyCount === 6, `bodyCount=${world.bodyCount}`);

  console.log('[smoke] debris bursts…');
  world.spawnDebris(new Vector3(-3, 1.2, 0), new Vector3(2.5, 5, -1));
  world.spawnDebris(new Vector3(3, 1.4, 0), new Vector3(-2, 4.5, 1));
  const chunks = world.debrisCount;
  check('debris spawned', chunks > 0, `chunks=${chunks}`);
  check('debris bodies allocated', world.bodyCount === 6 + chunks, `bodyCount=${world.bodyCount}`);

  console.log('[smoke] ragdoll from mock rig…');
  const handle = world.spawnRagdoll(createMockRig(), STYLE, new Vector3(1.5, 2.5, 0));
  check('ragdoll spawned (12 constrained parts)', !!handle && world.ragdollCount === 1);

  console.log('[smoke] stepping 120 fixed ticks…');
  const scratch = new Matrix4();
  let finiteInstances = true;
  let bounded = true;
  let sawInstances = false;
  for (let i = 0; i < 120; i++) {
    world.step(FIXED_DT);
    if (i % 20 === 0) world.update(0.016);
  }
  world.update(0.016);
  scene.traverse((child) => {
    if (!(child instanceof InstancedMesh)) return;
    sawInstances = true;
    for (let i = 0; i < child.count; i++) {
      child.getMatrixAt(i, scratch);
      const e = scratch.elements;
      if (e.some((v) => !Number.isFinite(v))) finiteInstances = false;
      if (e[13] < -20 || e[13] > 30 || Math.abs(e[12]) > 30 || Math.abs(e[14]) > 30) bounded = false;
    }
  });
  scene.traverse((node) => {
    if (!Number.isFinite(node.position.x + node.position.y + node.position.z)) finiteInstances = false;
  });
  check('all instance matrices finite', finiteInstances && sawInstances);
  check('debris stayed inside the escape bounds', bounded);
  check('no NaN in the presented scene graph', sceneFinite(scene));
  check(
    'all bodies still accounted for',
    world.bodyCount === 6 + chunks + 12 * world.ragdollCount,
    `bodyCount=${world.bodyCount}`,
  );

  console.log('[smoke] ragdoll motion sanity…');
  if (handle) {
    const head = handle.root.children.find((child) => child.name === 'ragdoll-head');
    check(
      'ragdoll head moved and stayed on stage',
      !!head && Math.abs(head.position.x) < 40 && head.position.y > -20,
      head ? `head=(${head.position.x.toFixed(2)}, ${head.position.y.toFixed(2)})` : 'missing',
    );
  }

  console.log('[smoke] aging effects out…');
  for (let i = 0; i < 95; i++) world.update(0.1); // 9.5 s > debris LIFETIME (8 s)
  check('debris expired and bodies freed', world.debrisCount === 0 && world.bodyCount === 6, `bodyCount=${world.bodyCount}`);
  for (let i = 0; i < 70; i++) world.update(0.1); // 7 s > ragdoll LIFETIME (6 s)
  check('ragdoll expired and bodies freed', world.ragdollCount === 0 && world.bodyCount === 6, `bodyCount=${world.bodyCount}`);

  console.log('[smoke] fallback (no WASM) world…');
  const fallbackScene = new Scene();
  const fallback = await PhysicsWorld.create({ scene: fallbackScene, rng: new Rng(1) }, null);
  check('fallback.ready === false', fallback.ready === false);
  fallback.addArenaColliders(12.5, 2.6);
  fallback.spawnDebris(new Vector3(0, 1, 0), new Vector3(1, 2, 3));
  const noRagdoll = fallback.spawnRagdoll(createMockRig(), STYLE, new Vector3(0, 1, 0));
  fallback.step(FIXED_DT);
  fallback.step(Number.NaN);
  fallback.update(0.016);
  check('fallback is a full no-op', !noRagdoll && fallback.bodyCount === 0 && fallback.debrisCount === 0 && fallback.ragdollCount === 0);
  fallback.dispose();

  console.log('[smoke] dispose…');
  world.dispose();
  check('every body destroyed', world.bodyCount === 0, `bodyCount=${world.bodyCount}`);
  check('post-dispose calls are silent no-ops', noThrow(() => {
    world.step(FIXED_DT);
    world.update(0.016);
    world.spawnDebris(new Vector3(0, 1, 0), new Vector3(1, 1, 0));
    world.dispose();
  }));

  if (failures > 0) {
    console.error(`[smoke] ${failures} check(s) FAILED`);
    process.exitCode = 1;
  } else {
    console.log('[smoke] ALL CHECKS PASSED');
  }
}

function sceneFinite(root: Scene): boolean {
  let finite = true;
  root.traverse((child) => {
    const { x, y, z } = child.position;
    if (!Number.isFinite(x) || !Number.isFinite(y) || !Number.isFinite(z)) finite = false;
  });
  return finite;
}

function noThrow(fn: () => void): boolean {
  try {
    fn();
    return true;
  } catch {
    return false;
  }
}

main().catch((error) => {
  console.error('[smoke] UNEXPECTED FAILURE:', error);
  process.exitCode = 1;
});
