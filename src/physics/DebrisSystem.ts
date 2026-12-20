import {
  Color,
  DynamicDrawUsage,
  Float32BufferAttribute,
  Group,
  IcosahedronGeometry,
  InstancedMesh,
  Matrix4,
  MeshStandardMaterial,
  OctahedronGeometry,
  Quaternion,
  Scene,
  TetrahedronGeometry,
  Vector3,
  type BufferGeometry,
} from 'three';
import type { QualityPreset } from '../core/Settings';
import { Rng } from '../core/Rng';
import type { JoltAdapter } from './JoltAdapter';
import { createBodyTransform, type BodyTransform } from './types';

const LIFETIME = 8;
const FADE_TIME = 1.15;
const DEFAULT_PALETTE = ['#cbb9ad', '#9b8780', '#756470', '#d4775b', '#453a50', '#e8bb77'] as const;

/** Below this height a chunk has escaped/tunnelled out of the arena shell and is culled. */
const KILL_PLANE_Y = -24;
/** Horizontal/vertical escape radius beyond the shell; anything past it is culled. */
const ESCAPE_RADIUS = 64;
/** Cloned burst materials kept around for reuse; each clone costs a shader compile. */
const MAX_POOLED_MATERIALS = 4;

interface DebrisChunk {
  body: number;
  type: number;
  index: number;
  mesh: InstancedMesh | null;
  color: Color;
  scale: Vector3;
  transform: BodyTransform;
  /** Body removed or unreadable; its instance is visually collapsed. */
  gone: boolean;
}

interface DebrisBurst {
  age: number;
  material: MeshStandardMaterial;
  meshes: InstancedMesh[];
  chunks: DebrisChunk[];
  visualScale: number;
}

/**
 * Short-lived stone/coral/dark shards from broken lanterns.
 *
 * Each burst is rendered with up to three InstancedMeshes (one shard silhouette
 * per material family) so a dozen chunks cost very few draw calls. Jolt still
 * simulates every chunk individually.
 */
export class DebrisSystem {
  readonly root = new Group();

  private readonly adapter: JoltAdapter;
  private readonly scene: Scene;
  private readonly geometries: BufferGeometry[] = [];
  private readonly baseMaterial: MeshStandardMaterial;
  private readonly bursts: DebrisBurst[] = [];
  private readonly materialPool: MeshStandardMaterial[] = [];
  private readonly maxChunks: number;
  private readonly minPerBurst: number;
  private readonly maxPerBurst: number;
  private readonly castShadows: boolean;

  private readonly scratchMatrix = new Matrix4();
  private readonly scratchPosition = new Vector3();
  private readonly scratchRotation = new Quaternion();
  private readonly scratchScale = new Vector3();

  private disposed = false;

  constructor(scene: Scene, adapter: JoltAdapter, quality?: QualityPreset) {
    this.scene = scene;
    this.adapter = adapter;
    this.root.name = 'physics-debris';
    this.castShadows = quality ? quality.shadowMap > 0 : true;

    const detail = clamp(quality?.terrainDetail ?? 1, 0.3, 1.3);
    const particles = clamp(quality?.particleScale ?? 1, 0.3, 1.5);
    this.maxChunks = Math.round(38 + 34 * detail);
    this.minPerBurst = Math.max(4, Math.round(4 + 4 * particles));
    this.maxPerBurst = Math.min(this.maxChunks, Math.max(6, Math.round(7 + 6 * particles)));

    const geometryRng = new Rng(0xdeb7_15a1);
    this.geometries.push(
      facetedShard(new IcosahedronGeometry(1, 0), new Vector3(1.0, 0.72, 0.52), geometryRng),
      facetedShard(new TetrahedronGeometry(1.08, 0), new Vector3(0.82, 1.0, 0.55), geometryRng),
      facetedShard(new OctahedronGeometry(1, 0), new Vector3(0.66, 0.9, 0.58), geometryRng),
    );

    this.baseMaterial = new MeshStandardMaterial({
      vertexColors: true,
      roughness: 0.9,
      metalness: 0.02,
      flatShading: true,
      transparent: true,
      opacity: 1,
      emissive: new Color('#2a150c'),
      emissiveIntensity: 0.55,
    });
    this.baseMaterial.name = 'physics-debris-material';
    this.scene.add(this.root);
  }

  get chunkCount(): number {
    let total = 0;
    for (const burst of this.bursts) total += burst.chunks.length;
    return total;
  }

  spawn(position: Vector3, impulse: Vector3, palette: readonly string[] | undefined, rng: Rng): void {
    if (this.disposed || !this.adapter.ready) return;
    if (!isFiniteVector(position) || !isFiniteVector(impulse)) return;

    const colors = palette && palette.length > 0 ? palette : DEFAULT_PALETTE;
    const count = Math.min(this.maxChunks, rng.int(this.minPerBurst, this.maxPerBurst + 1));
    this.ensureBudget(count);

    const material = this.acquireMaterial();
    const burst: DebrisBurst = { age: 0, material, meshes: [], chunks: [], visualScale: 1 };
    const buckets: DebrisChunk[][] = [[], [], []];

    for (let i = 0; i < count; i++) {
      const type = rng.int(0, this.geometries.length);
      const scale = new Vector3(
        rng.range(0.11, 0.28),
        rng.range(0.09, 0.22),
        rng.range(0.09, 0.24),
      );
      const half = { x: scale.x * 0.78, y: scale.y * 0.78, z: scale.z * 0.78 };

      const x = position.x + rng.range(-0.42, 0.42);
      const y = Math.max(0.14 + half.y, position.y + rng.range(-0.35, 0.95));
      const z = position.z + rng.range(-0.42, 0.42);
      const angle = rng.range(0, Math.PI * 2);
      const axis = new Vector3(rng.range(-1, 1), rng.range(-1, 1), rng.range(-1, 1));
      if (axis.lengthSq() < 1e-5) axis.set(0, 1, 0);
      axis.normalize();
      const rotation = new Quaternion().setFromAxisAngle(axis, angle);

      const body = this.adapter.createBox(half, { x, y, z }, rotation, {
        friction: 0.78,
        restitution: rng.range(0.05, 0.28),
        linearDamping: 0.05,
        angularDamping: rng.range(0.2, 0.42),
        allowSleep: true,
        velocitySteps: 6,
        positionSteps: 4,
      });
      if (!body) continue;

      this.adapter.addImpulse(
        body,
        impulse.x + rng.range(-2.3, 2.3),
        impulse.y + rng.range(0.5, 3.6),
        impulse.z + rng.range(-2.3, 2.3),
      );
      this.adapter.addAngularImpulse(
        body,
        rng.range(-2.6, 2.6),
        rng.range(-2.6, 2.6),
        rng.range(-2.6, 2.6),
      );

      const color = safeColor(rng.pick(colors), '#cbb9ad');
      color.offsetHSL(rng.range(-0.02, 0.02), rng.range(-0.05, 0.03), rng.range(-0.07, 0.06));

      const chunk: DebrisChunk = {
        body,
        type,
        index: buckets[type].length,
        mesh: null,
        color,
        scale,
        transform: createBodyTransform(),
        gone: false,
      };
      buckets[type].push(chunk);
      burst.chunks.push(chunk);
    }

    if (burst.chunks.length === 0) {
      this.releaseMaterial(material);
      return;
    }

    for (let type = 0; type < buckets.length; type++) {
      const bucket = buckets[type];
      if (bucket.length === 0) continue;
      const mesh = new InstancedMesh(this.geometries[type], material, bucket.length);
      mesh.name = `physics-debris-${type}`;
      mesh.frustumCulled = false;
      mesh.castShadow = this.castShadows;
      mesh.receiveShadow = false;
      mesh.instanceMatrix.setUsage(DynamicDrawUsage);
      for (let i = 0; i < bucket.length; i++) {
        const chunk = bucket[i];
        chunk.mesh = mesh;
        chunk.index = i;
        mesh.setColorAt(i, chunk.color);
      }
      if (mesh.instanceColor) mesh.instanceColor.needsUpdate = true;
      burst.meshes.push(mesh);
      this.root.add(mesh);
    }

    this.bursts.push(burst);
    this.syncBurst(burst);
  }

  /** Copy every live Jolt body transform into its instanced matrix. */
  sync(): void {
    if (this.disposed) return;
    for (const burst of this.bursts) this.syncBurst(burst);
  }

  private syncBurst(burst: DebrisBurst): void {
    for (const chunk of burst.chunks) {
      if (chunk.gone) continue;
      const readable = this.adapter.readBodyTransform(chunk.body, chunk.transform);
      if (readable && !this.isRunaway(chunk.transform)) {
        this.scratchPosition.set(chunk.transform.px, chunk.transform.py, chunk.transform.pz);
        this.scratchRotation.set(chunk.transform.qx, chunk.transform.qy, chunk.transform.qz, chunk.transform.qw);
        this.scratchScale.copy(chunk.scale).multiplyScalar(burst.visualScale);
        this.scratchMatrix.compose(this.scratchPosition, this.scratchRotation, this.scratchScale);
        chunk.mesh?.setMatrixAt(chunk.index, this.scratchMatrix);
        continue;
      }
      // An unreadable transform (poisoned body) or one far outside the shell
      // means the chunk is done: free the body slot and collapse the instance
      // so nothing invisible keeps simulating or rendering.
      this.adapter.removeBody(chunk.body);
      chunk.gone = true;
      this.collapseChunk(chunk);
    }
    for (const mesh of burst.meshes) mesh.instanceMatrix.needsUpdate = true;
  }

  /** Chunks below the arena or beyond the escape radius can never come back. */
  private isRunaway(transform: BodyTransform): boolean {
    return (
      transform.py < KILL_PLANE_Y ||
      transform.py > ESCAPE_RADIUS ||
      Math.abs(transform.px) > ESCAPE_RADIUS ||
      Math.abs(transform.pz) > ESCAPE_RADIUS
    );
  }

  private collapseChunk(chunk: DebrisChunk): void {
    if (!chunk.mesh) return;
    this.scratchMatrix.makeScale(0, 0, 0);
    chunk.mesh.setMatrixAt(chunk.index, this.scratchMatrix);
  }

  /** Ages bursts, applies the fade/shrink tail and removes expired debris. */
  tick(dt: number): void {
    if (this.disposed) return;
    const step = clamp(dt, 0, 0.1);

    for (let i = this.bursts.length - 1; i >= 0; i--) {
      const burst = this.bursts[i];
      burst.age += step;
      if (burst.age >= LIFETIME) {
        this.bursts.splice(i, 1);
        this.disposeBurst(burst);
        continue;
      }
      const fade = burst.age <= LIFETIME - FADE_TIME ? 1 : clamp((LIFETIME - burst.age) / FADE_TIME, 0, 1);
      burst.visualScale = 0.78 + 0.22 * fade;
      burst.material.opacity = fade;
      burst.material.depthWrite = fade > 0.55;
    }
    this.sync();
  }

  clear(): void {
    for (const burst of this.bursts) this.disposeBurst(burst);
    this.bursts.length = 0;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.clear();
    this.scene.remove(this.root);
    this.root.clear();
    for (const geometry of this.geometries) geometry.dispose();
    this.geometries.length = 0;
    for (const material of this.materialPool) material.dispose();
    this.materialPool.length = 0;
    this.baseMaterial.dispose();
  }

  private ensureBudget(additional: number): void {
    let total = this.chunkCount;
    while (total + additional > this.maxChunks && this.bursts.length > 0) {
      const oldest = this.bursts.shift()!;
      total -= oldest.chunks.length;
      this.disposeBurst(oldest);
    }
  }

  private disposeBurst(burst: DebrisBurst): void {
    for (const mesh of burst.meshes) {
      this.root.remove(mesh);
      mesh.dispose();
    }
    burst.meshes.length = 0;
    this.releaseMaterial(burst.material);
    for (const chunk of burst.chunks) this.adapter.removeBody(chunk.body);
    burst.chunks.length = 0;
  }

  /** Reuses a burst material when possible; every clone is a fresh shader compile. */
  private acquireMaterial(): MeshStandardMaterial {
    const pooled = this.materialPool.pop();
    if (!pooled) return this.baseMaterial.clone();
    pooled.opacity = 1;
    pooled.depthWrite = true;
    return pooled;
  }

  private releaseMaterial(material: MeshStandardMaterial): void {
    material.opacity = 1;
    material.depthWrite = true;
    if (this.materialPool.length < MAX_POOLED_MATERIALS) this.materialPool.push(material);
    else material.dispose();
  }
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

function isFiniteVector(v: { x: number; y: number; z: number }): boolean {
  return Number.isFinite(v.x) && Number.isFinite(v.y) && Number.isFinite(v.z);
}

function safeColor(hex: string, fallback: string): Color {
  try {
    const color = new Color(hex);
    if (Number.isFinite(color.r) && Number.isFinite(color.g) && Number.isFinite(color.b)) return color;
  } catch {
    // Invalid palette entries fall through to the default stone tone.
  }
  return new Color(fallback);
}

/**
 * Bakes per-face brightness into vertex colors. A single instance color then
 * tints the whole shard, giving stone/coral/dark variety from one geometry.
 */
function facetedShard(source: BufferGeometry, scale: Vector3, rng: Rng): BufferGeometry {
  let geometry = source.index ? source.toNonIndexed() : source;
  if (geometry !== source) source.dispose();
  geometry.scale(scale.x, scale.y, scale.z);
  geometry.computeVertexNormals();

  const count = geometry.attributes.position.count;
  const colors = new Float32Array(count * 3);
  for (let tri = 0; tri < count / 3; tri++) {
    const shade = 0.48 + rng.next() * 0.58;
    for (let v = 0; v < 3; v++) {
      const i = (tri * 3 + v) * 3;
      colors[i] = shade;
      colors[i + 1] = shade;
      colors[i + 2] = shade;
    }
  }
  geometry.setAttribute('color', new Float32BufferAttribute(colors, 3));
  geometry.computeBoundingSphere();
  return geometry;
}
