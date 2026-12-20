import type { Scene, Vector3 } from 'three';
import { FIXED_DT } from '../core/constants';
import { Rng } from '../core/Rng';
import type { QualityPreset } from '../core/Settings';
import type { FighterRig, RigStyle } from '../fighters/Rig';
import { DebrisSystem } from './DebrisSystem';
import { JoltAdapter } from './JoltAdapter';
import { Ragdoll } from './Ragdoll';
import type { RagdollHandle } from './types';

export type { RagdollHandle } from './types';

export interface PhysicsWorldOptions {
  scene: Scene;
  /** Seeded match RNG. Physics derives its own stream without advancing this one. */
  rng?: Rng;
  quality?: QualityPreset;
}

const DEFAULT_SEED = 0x5eed_9a12;
/** Cap the catch-up work per call; a stalled tab drops excess time instead of spiralling. */
const MAX_STEPS_PER_CALL = 4;

/**
 * Cosmetic Jolt world for arena bounds, destructible lantern debris and KO
 * ragdolls.
 *
 * This world is intentionally downstream of combat: fighter positions,
 * hitboxes and frame data are authored elsewhere and are never read back from
 * Jolt. The fixed 1/60 s step keeps its motion stable, but it has no authority
 * over the deterministic simulation.
 */
export class PhysicsWorld {
  private readonly scene: Scene;
  private readonly rng: Rng;
  private readonly maxRagdolls: number;
  private readonly quality: QualityPreset | undefined;
  private readonly ragdolls: Ragdoll[] = [];
  private readyState: boolean;

  private adapter: JoltAdapter | null;
  private debris: DebrisSystem | null;
  private accumulator = 0;
  private disposed = false;

  private constructor(options: PhysicsWorldOptions, adapter: JoltAdapter | null) {
    this.scene = options.scene;
    // Derive a separate stream without advancing the caller's RNG: physics is
    // presentation-only and must not perturb combat's deterministic rolls.
    const state = options.rng?.state;
    const seed = state
      ? (state[0] ^ state[1] ^ state[2] ^ state[3] ^ Rng.hash('physics-v1')) >>> 0
      : DEFAULT_SEED;
    this.rng = new Rng(seed);
    this.adapter = adapter;
    this.readyState = adapter !== null && adapter.ready;
    this.maxRagdolls = options.quality && options.quality.terrainDetail <= 0.5 ? 1 : 2;
    this.quality = options.quality;
    this.debris = null;

    if (this.readyState && adapter) {
      try {
        this.debris = new DebrisSystem(this.scene, adapter, options.quality);
      } catch (error) {
        console.warn('[physics] Debris renderer failed to initialise; debris disabled.', error);
        this.debris = null;
      }
    }
  }

  get ready(): boolean {
    return this.readyState;
  }

  /**
   * Never rejects because of WASM/loading failure. On failure the returned
   * instance has `ready === false` and every effect method is a no-op.
   *
   * `adapterOverride` is a test seam: pass `null` to build the no-op fallback
   * world without stubbing WASM, or a prebuilt adapter to inspect it. Production
   * callers omit it and get the real Jolt attempt.
   */
  static async create(options: PhysicsWorldOptions, adapterOverride?: JoltAdapter | null): Promise<PhysicsWorld> {
    let adapter: JoltAdapter | null = null;
    if (adapterOverride !== undefined) {
      adapter = adapterOverride;
    } else {
      try {
        adapter = await JoltAdapter.create();
      } catch (error) {
        console.warn('[physics] Unexpected Jolt initialisation failure; physics disabled.', error);
        adapter = null;
      }
    }
    return new PhysicsWorld(options, adapter);
  }

  /** Rebuilds the static floor and invisible arena shell at the requested extents. */
  addArenaColliders(halfX: number, halfZ: number): void {
    if (!this.ready || !this.adapter) return;
    if (!Number.isFinite(halfX) || !Number.isFinite(halfZ)) return;
    this.adapter.addArenaColliders(halfX, halfZ);
  }

  /**
   * Spawns a short burst of stone/coral/dark shards. `impulse` is in gameplay
   * units (roughly 0..12); the system adds per-chunk spread and spin.
   */
  spawnDebris(position: Vector3, impulse: Vector3, palette?: readonly string[]): void {
    if (this.disposed || !this.ready || !this.debris || !position || !impulse) return;
    this.debris.spawn(position, impulse, palette, this.rng.fork('debris'));
  }

  /**
   * Captures the current world pose of `rig` into a dynamic ragdoll. The fighter
   * view is expected to hide its own rig on KO; this ragdoll is independent.
   */
  spawnRagdoll(rig: FighterRig, style: RigStyle, impulse: Vector3): RagdollHandle | null {
    if (!this.ready || !this.adapter || !rig || !style || !impulse) return null;

    while (this.ragdolls.length >= this.maxRagdolls) {
      const oldest = this.ragdolls[0];
      if (!oldest) break;
      const before = this.ragdolls.length;
      oldest.dispose();
      if (this.ragdolls.length >= before) this.ragdolls.shift();
    }

    let ragdoll: Ragdoll | null = null;
    try {
      ragdoll = Ragdoll.create({
        adapter: this.adapter,
        scene: this.scene,
        rig,
        style,
        impulse,
        rng: this.rng.fork('ragdoll'),
        quality: this.quality,
      });
    } catch (error) {
      console.warn('[physics] Ragdoll spawn failed; continuing without ragdoll.', error);
      return null;
    }
    if (!ragdoll) return null;

    ragdoll.onDispose = (disposed) => {
      const index = this.ragdolls.indexOf(disposed);
      if (index >= 0) this.ragdolls.splice(index, 1);
    };
    this.ragdolls.push(ragdoll);
    return ragdoll;
  }

  /**
   * Advances Jolt by whole 1/60 s steps. Call once per simulation tick (or with
   * render delta; the accumulator still only submits fixed steps). Also syncs
   * transforms so the presentation is correct even without `update`.
   */
  step(dt: number): void {
    if (!this.ready || !this.adapter || this.disposed) return;
    const delta = Number.isFinite(dt) ? Math.min(Math.max(dt, 0), 0.25) : 0;
    if (delta <= 0) {
      this.sync();
      return;
    }

    this.accumulator += delta;
    let steps = 0;
    while (this.accumulator + 1e-8 >= FIXED_DT && steps < MAX_STEPS_PER_CALL) {
      this.adapter.step(FIXED_DT);
      this.accumulator -= FIXED_DT;
      steps++;
    }
    // Drop excess time after a long stall rather than running an unbounded catch-up.
    if (steps >= MAX_STEPS_PER_CALL && this.accumulator >= FIXED_DT) this.accumulator = 0;

    this.sync();
  }

  /**
   * Presentation tick: ages debris/ragdolls, drives fade-out and removes expired
   * effects. Physics itself is not stepped here; call `step` for that.
   */
  update(dt: number): void {
    if (!this.ready || this.disposed) return;
    const delta = Number.isFinite(dt) ? Math.min(Math.max(dt, 0), 0.1) : 0;
    if (delta <= 0) {
      this.sync();
      return;
    }

    this.debris?.tick(delta);
    for (const ragdoll of this.ragdolls.slice()) ragdoll.tick(delta);
    this.sync();
  }

  /** Removes debris and ragdolls (round transition); arena colliders stay. */
  clear(): void {
    if (this.disposed) return;
    this.debris?.clear();
    for (const ragdoll of this.ragdolls.slice()) ragdoll.dispose();
    this.ragdolls.length = 0;
    this.accumulator = 0;
  }

  /** Destroys every body, constraint, mesh and the Jolt world itself. */
  dispose(): void {
    if (this.disposed) return;
    this.clear();
    this.debris?.dispose();
    this.debris = null;
    this.adapter?.dispose();
    this.adapter = null;
    this.readyState = false;
    this.disposed = true;
  }

  get debrisCount(): number {
    return this.debris?.chunkCount ?? 0;
  }

  get ragdollCount(): number {
    return this.ragdolls.length;
  }

  /** Live Jolt bodies (arena shell + debris + ragdoll parts); debug/tests only. */
  get bodyCount(): number {
    return this.adapter?.bodyCount ?? 0;
  }

  private sync(): void {
    if (!this.ready) return;
    this.debris?.sync();
    for (const ragdoll of this.ragdolls) ragdoll.sync();
  }
}
