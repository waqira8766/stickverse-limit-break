# `src/physics` — cosmetic Jolt adapter

Jolt handles **presentation physics only**: the arena shell, lantern debris and
KO ragdolls. Combat positions, hitboxes, hurtboxes and frame data are never read
back from Jolt, so physics cannot change the deterministic 60 Hz fight.

```ts
import { PhysicsWorld } from './physics';
import { ARENA } from './core/constants';

const physics = await PhysicsWorld.create({ scene, rng, quality });
physics.addArenaColliders(ARENA.maxX, ARENA.maxZ);

// Inside the fixed simulation tick:
physics.step(1 / 60);
// Once per rendered frame:
physics.update(renderDelta);
```

`PhysicsWorld.create` never rejects because Jolt/WASM failed. The returned
instance then has `ready === false`; every effect method is a safe no-op.

## Public API

```ts
interface PhysicsWorldOptions {
  scene: Scene;
  /** Per-match seeded RNG. Physics derives a separate stream without advancing it. */
  rng?: Rng;
  /** Presentation budgets only; never changes combat. */
  quality?: QualityPreset;
}

class PhysicsWorld {
  static create(opts: PhysicsWorldOptions): Promise<PhysicsWorld>;

  readonly ready: boolean;

  addArenaColliders(halfX: number, halfZ: number): void;
  spawnDebris(position: Vector3, impulse: Vector3, palette?: readonly string[]): void;
  spawnRagdoll(rig: FighterRig, style: RigStyle, impulse: Vector3): RagdollHandle | null;

  /** Fixed 1/60 s Jolt steps + transform sync. */
  step(dt: number): void;
  /** Ages effects, drives fades/removal and syncs meshes. */
  update(dt: number): void;

  /** Removes debris + ragdolls (round transition); arena colliders stay. */
  clear(): void;
  /** Removes every body/mesh and destroys the Jolt world. */
  dispose(): void;

  readonly debrisCount: number;
  readonly ragdollCount: number;
}

interface RagdollHandle {
  readonly active: boolean;
  readonly root: Group;
  dispose(): void;
}
```

### `addArenaColliders(halfX, halfZ)`

Builds a static Jolt floor whose top is exactly `y = 0`, plus invisible wall and
ceiling bodies around the requested half extents. Calling it again rebuilds the
shell. Meshes are not created — the arena already draws its own stage.

### `spawnDebris(position, impulse, palette?)`

Spawns one burst of 5–13 irregular stone/coral/dark shards at a lantern position.
The shards get seeded spread, spin and the supplied impulse. Default palette:
stone, rose stone, dark stone, coral, charcoal, warm gold. Each burst uses up to
three `InstancedMesh` groups (one shard silhouette per family) while Jolt
simulates every chunk. Shards auto-sleep, fade/shrink during the last ~1.1 s and
are removed after **8 s**. Total live chunks are capped (about 53 at low quality,
72 at high); old bursts are retired early when a new burst would exceed the cap.

`impulse` is a gameplay-scale vector roughly in `0..12`; per-chunk variation is
added internally. Pass a monochrome palette for a different lantern material.

### `spawnRagdoll(rig, style, impulse)`

Captures the **current world transforms** of the fighter's hips, spine, chest,
head, upper/lower arms, thighs and shins. Each part becomes a dynamic Jolt
capsule or sphere; `PointConstraint`s at the captured joint positions preserve
the pose. Visuals are built from the same bones with `RigStyle` colours:
primary outfit, skin/coat limbs, accent belt and cuffs, boots, energy core or
void halo, and style-specific spiky/swept hair. Each body part is one merged
vertex-coloured `MeshStandardMaterial` mesh with an optional ink outline.

- Call after the rig has been positioned/posed and its world matrices updated.
- `impulse` is the KO knockback in gameplay units; the ragdoll scales and spreads
  it across chest, pelvis, head and limbs plus seeded spin.
- Self-collision inside one ragdoll is disabled with a `GroupFilterTable` to
  prevent capsule jitter; ragdolls still collide with the arena and debris.
- Auto-removes after **6 s**, or earlier via `handle.dispose()` / `clear()`.
- Active ragdoll cap is 2 (1 at low quality); spawning another retires the oldest.
- Returns `null` if Jolt is unavailable or the rig is missing a required bone.

The fighter view should hide its own rig when the KO ragdoll is spawned; the two
are independent.

## Implementation notes

- **Jolt boundary:** only `JoltAdapter.ts` imports the WASM module. It wraps
  `JoltInterface`, `JoltSettings`, body creation, constraints and transforms in
  plain numeric handles. No `any` leaks into the rest of physics.
- **Layers:** object layer 0 = static, layer 1 = moving, with two broad-phase
  layers and the standard `ObjectLayerPairFilterTable` setup from Jolt examples.
  Moving bodies collide with static and with each other.
- **Fixed stepping:** `step(dt)` accumulates time but only ever submits exact
  `1/60` second steps (max 4 per call, excess dropped). Jolt never receives a
  variable timestep. `update(dt)` is presentation-only.
- **Determinism:** all variation comes from the supplied `Rng`. No
  `Math.random`. A dedicated physics stream is derived from the passed RNG
  state, so spawning effects cannot disturb combat rolls.
- **Budgets:** quality changes only shard counts, shadow casting, outlines and
  ragdoll cap. It never changes simulation timing or combat behaviour.
- **Lifecycle:** every body, constraint, collision filter, geometry and material
  is released by `dispose()`. `clear()` is the cheap round-transition reset.
- **Fallback:** if `WebAssembly` is missing or Jolt init throws, `create()`
  resolves with a no-op world (`ready === false`) and logs one warning. The game
  keeps running without cosmetic physics.

## Files

| File | Responsibility |
| --- | --- |
| `PhysicsWorld.ts` | public lifecycle, fixed stepping, RNG, budgets, fallback |
| `JoltAdapter.ts` | Jolt init, layers, arena bodies, constraints, handles, teardown |
| `DebrisSystem.ts` | instanced shard meshes, burst budgets, fade/removal |
| `Ragdoll.ts` | rig capture, capsule bodies, joint constraints, stylised meshes |
| `types.ts` | `RagdollHandle`, vector/quaternion/transform helper types |
