import type { BodyTransform, QuatLike, Vec3Like } from './types';

/**
 * The only file allowed to know the shape of the Jolt WASM bindings.
 *
 * Everything above this adapter talks in plain numbers and handles. That keeps
 * the untyped Emscripten boundary contained and lets the rest of `src/physics`
 * be normal strict TypeScript.
 */
type JoltModule = typeof import('jolt-physics/wasm-compat');
export type JoltApi = Awaited<ReturnType<JoltModule['default']>>;

type JVec3 = InstanceType<JoltApi['Vec3']>;
type JRVec3 = InstanceType<JoltApi['RVec3']>;
type JQuat = InstanceType<JoltApi['Quat']>;
type JShape = InstanceType<JoltApi['Shape']>;
type JBody = InstanceType<JoltApi['Body']>;
type JBodyID = InstanceType<JoltApi['BodyID']>;
type JPhysicsSystem = InstanceType<JoltApi['PhysicsSystem']>;
type JBodyInterface = InstanceType<JoltApi['BodyInterface']>;
type JJoltInterface = InstanceType<JoltApi['JoltInterface']>;
type JGroupFilterTable = InstanceType<JoltApi['GroupFilterTable']>;
type JConstraint = InstanceType<JoltApi['Constraint']>;
type JObjectLayerPairFilter = InstanceType<JoltApi['ObjectLayerPairFilterTable']>;
type JBroadPhaseLayerInterface = InstanceType<JoltApi['BroadPhaseLayerInterfaceTable']>;
type JObjectVsBroadPhaseLayerFilter = InstanceType<JoltApi['ObjectVsBroadPhaseLayerFilterTable']>;

const OBJECT_LAYER_STATIC = 0;
const OBJECT_LAYER_MOVING = 1;
const NUM_OBJECT_LAYERS = 2;
const BP_LAYER_STATIC = 0;
const BP_LAYER_MOVING = 1;
const NUM_BP_LAYERS = 2;

/** Gravity tuned for readable, slightly floaty anime debris rather than realism. */
const GRAVITY = -24;

const MAX_BODIES = 512;
const MAX_BODY_PAIRS = 2048;
const MAX_CONTACT_CONSTRAINTS = 1024;

export interface BodySpawnOptions {
  friction?: number;
  restitution?: number;
  linearDamping?: number;
  angularDamping?: number;
  allowSleep?: boolean;
  /** Use continuous collision detection. Reserved for fast ragdoll heads. */
  linearCast?: boolean;
  /** Optional adapter collision-filter handle. */
  collisionFilter?: number;
  subGroup?: number;
  velocitySteps?: number;
  positionSteps?: number;
  activate?: boolean;
}

interface BodyRecord {
  readonly body: JBody;
  readonly id: JBodyID;
}

interface ConstraintRecord {
  readonly constraint: JConstraint;
}

interface FilterRecord {
  readonly filter: JGroupFilterTable;
}

/**
 * Narrow wrapper around JoltInterface + JoltSettings + collision filtering.
 *
 * All methods are no-ops after `dispose()` so a late callback cannot reach a
 * destroyed WASM heap.
 */
export class JoltAdapter {
  private readonly J: JoltApi;
  private readonly world: JJoltInterface;
  private readonly system: JPhysicsSystem;
  private readonly bodies: JBodyInterface;
  private readonly tmpPosition: JRVec3;
  private readonly tmpRotation: JQuat;

  // The layer tables are read by the physics system for its whole lifetime, so
  // they are kept alive and only released in dispose(), after the world is gone.
  // (The pair filter is JS-managed by the bindings and needs no manual destroy.)
  private readonly objectLayerPairFilter: JObjectLayerPairFilter;
  private readonly broadPhaseLayerInterface: JBroadPhaseLayerInterface;
  private readonly objectVsBroadPhaseLayerFilter: JObjectVsBroadPhaseLayerFilter;

  private readonly bodyRecords = new Map<number, BodyRecord>();
  private readonly constraintRecords = new Map<number, ConstraintRecord>();
  private readonly filterRecords = new Map<number, FilterRecord>();
  private readonly arenaBodies: number[] = [];

  private nextHandle = 1;
  private disposed = false;

  private constructor(J: JoltApi) {
    this.J = J;

    // Jolt example layout: one object layer for static geometry, one for all
    // moving cosmetic bodies. Moving bodies collide with static and each other.
    const objectLayerPairFilter = new J.ObjectLayerPairFilterTable(NUM_OBJECT_LAYERS);
    objectLayerPairFilter.EnableCollision(OBJECT_LAYER_STATIC, OBJECT_LAYER_MOVING);
    objectLayerPairFilter.EnableCollision(OBJECT_LAYER_MOVING, OBJECT_LAYER_MOVING);
    this.objectLayerPairFilter = objectLayerPairFilter;

    const bpStatic = new J.BroadPhaseLayer(BP_LAYER_STATIC);
    const bpMoving = new J.BroadPhaseLayer(BP_LAYER_MOVING);
    const broadPhaseInterface = new J.BroadPhaseLayerInterfaceTable(NUM_OBJECT_LAYERS, NUM_BP_LAYERS);
    broadPhaseInterface.MapObjectToBroadPhaseLayer(OBJECT_LAYER_STATIC, bpStatic);
    broadPhaseInterface.MapObjectToBroadPhaseLayer(OBJECT_LAYER_MOVING, bpMoving);
    this.broadPhaseLayerInterface = broadPhaseInterface;

    const settings = new J.JoltSettings();
    settings.mMaxBodies = MAX_BODIES;
    settings.mMaxBodyPairs = MAX_BODY_PAIRS;
    settings.mMaxContactConstraints = MAX_CONTACT_CONSTRAINTS;
    settings.mObjectLayerPairFilter = objectLayerPairFilter;
    settings.mBroadPhaseLayerInterface = broadPhaseInterface;
    const objectVsBroadPhaseLayerFilter = new J.ObjectVsBroadPhaseLayerFilterTable(
      broadPhaseInterface,
      NUM_BP_LAYERS,
      objectLayerPairFilter,
      NUM_OBJECT_LAYERS,
    );
    settings.mObjectVsBroadPhaseLayerFilter = objectVsBroadPhaseLayerFilter;
    this.objectVsBroadPhaseLayerFilter = objectVsBroadPhaseLayerFilter;

    this.world = new J.JoltInterface(settings);
    J.destroy(settings);
    J.destroy(bpStatic);
    J.destroy(bpMoving);

    this.system = this.world.GetPhysicsSystem();
    this.bodies = this.system.GetBodyInterface();

    const gravity = new J.Vec3(0, GRAVITY, 0);
    this.system.SetGravity(gravity);
    J.destroy(gravity);

    this.tmpPosition = new J.RVec3(0, 0, 0);
    this.tmpRotation = new J.Quat(0, 0, 0, 1);
  }

  static async create(): Promise<JoltAdapter | null> {
    if (typeof WebAssembly === 'undefined' || typeof WebAssembly.instantiate !== 'function') {
      console.warn('[physics] WebAssembly unavailable; cosmetic physics disabled.');
      return null;
    }
    try {
      const module = await import('jolt-physics/wasm-compat');
      const J = await module.default();
      return new JoltAdapter(J);
    } catch (error) {
      // The game must remain playable on browsers/devices where WASM is
      // unavailable or blocked. Callers get a no-op world instead.
      console.warn('[physics] Jolt WASM unavailable; cosmetic physics disabled.', error);
      return null;
    }
  }

  get ready(): boolean {
    return !this.disposed;
  }

  get bodyCount(): number {
    return this.bodyRecords.size;
  }

  step(dt: number): void {
    if (this.disposed) return;
    // A NaN/absurd delta would poison every body in the world; drop it instead.
    if (!Number.isFinite(dt) || dt <= 0) return;
    this.world.Step(Math.min(dt, 0.25), 1);
  }

  // ---------------------------------------------------------------------------
  // Arena
  // ---------------------------------------------------------------------------

  /**
   * Rebuilds the static arena shell: floor plus four invisible walls and a
   * ceiling. Called again safely when the arena size changes.
   */
  addArenaColliders(halfX: number, halfZ: number): void {
    if (this.disposed) return;
    this.clearArenaColliders();

    const hx = Math.max(1, Math.abs(halfX));
    const hz = Math.max(1, Math.abs(halfZ));
    const thickness = 1;
    const height = 8.4;

    // Floor top surface sits exactly at y = 0 to match ARENA.floorY. The shell
    // is deliberately thick so fast debris/ragdoll parts cannot tunnel out.
    this.arenaBodies.push(
      this.createStaticBox(hx, thickness, hz, { x: 0, y: -thickness, z: 0 }, 0.92),
      this.createStaticBox(thickness, height / 2, hz + thickness, { x: hx + thickness, y: height / 2, z: 0 }, 0.35),
      this.createStaticBox(thickness, height / 2, hz + thickness, { x: -hx - thickness, y: height / 2, z: 0 }, 0.35),
      this.createStaticBox(hx + thickness, height / 2, thickness, { x: 0, y: height / 2, z: hz + thickness }, 0.35),
      this.createStaticBox(hx + thickness, height / 2, thickness, { x: 0, y: height / 2, z: -hz - thickness }, 0.35),
      this.createStaticBox(hx + thickness, thickness / 2, hz + thickness, { x: 0, y: height + thickness, z: 0 }, 0.2),
    );

    this.system.OptimizeBroadPhase();
  }

  clearArenaColliders(): void {
    if (this.disposed) return;
    for (const handle of this.arenaBodies) this.removeBody(handle);
    this.arenaBodies.length = 0;
  }

  // ---------------------------------------------------------------------------
  // Dynamic bodies
  // ---------------------------------------------------------------------------

  createBox(
    halfExtents: Vec3Like,
    position: Vec3Like,
    rotation: QuatLike,
    options: BodySpawnOptions = {},
  ): number {
    if (this.disposed) return 0;
    if (!isFiniteVec3(halfExtents) || halfExtents.x <= 0 || halfExtents.y <= 0 || halfExtents.z <= 0) return 0;
    const half = new this.J.Vec3(halfExtents.x, halfExtents.y, halfExtents.z);
    // Jolt requires the convex radius to stay below the smallest half extent;
    // tiny debris chunks would otherwise build degenerate colliders.
    const minHalf = Math.min(halfExtents.x, halfExtents.y, halfExtents.z);
    const shape = new this.J.BoxShape(half, Math.min(0.02, minHalf * 0.45));
    this.J.destroy(half);
    return this.attachDynamicShape(shape, position, rotation, options);
  }

  createSphere(radius: number, position: Vec3Like, rotation: QuatLike, options: BodySpawnOptions = {}): number {
    if (this.disposed) return 0;
    if (!Number.isFinite(radius) || radius <= 0) return 0;
    const shape = new this.J.SphereShape(Math.max(0.01, radius));
    return this.attachDynamicShape(shape, position, rotation, options);
  }

  createCapsule(
    halfHeight: number,
    radius: number,
    position: Vec3Like,
    rotation: QuatLike,
    options: BodySpawnOptions = {},
  ): number {
    if (this.disposed) return 0;
    if (!Number.isFinite(halfHeight) || !Number.isFinite(radius) || radius <= 0) return 0;
    const shape = new this.J.CapsuleShape(Math.max(0.005, halfHeight), Math.max(0.01, radius));
    return this.attachDynamicShape(shape, position, rotation, options);
  }

  private attachDynamicShape(
    shape: JShape,
    position: Vec3Like,
    rotation: QuatLike,
    options: BodySpawnOptions,
  ): number {
    // Reject here: a NaN position would poison the whole world from inside Jolt.
    if (!isFiniteVec3(position)) {
      this.J.destroy(shape);
      return 0;
    }
    const safeRotation = sanitizeRotation(rotation);
    const bodyPosition = new this.J.RVec3(position.x, position.y, position.z);
    const bodyRotation = new this.J.Quat(safeRotation.x, safeRotation.y, safeRotation.z, safeRotation.w);
    const creation = new this.J.BodyCreationSettings(
      shape,
      bodyPosition,
      bodyRotation,
      this.J.EMotionType_Dynamic,
      OBJECT_LAYER_MOVING,
    );

    creation.mFriction = options.friction ?? 0.72;
    creation.mRestitution = options.restitution ?? 0.12;
    creation.mLinearDamping = options.linearDamping ?? 0.04;
    creation.mAngularDamping = options.angularDamping ?? 0.18;
    creation.mAllowSleeping = options.allowSleep ?? true;
    creation.mMaxLinearVelocity = 32;
    creation.mMaxAngularVelocity = 28;
    if (options.linearCast) creation.mMotionQuality = this.J.EMotionQuality_LinearCast;
    if (options.velocitySteps !== undefined) creation.mNumVelocityStepsOverride = options.velocitySteps;
    if (options.positionSteps !== undefined) creation.mNumPositionStepsOverride = options.positionSteps;

    if (options.collisionFilter !== undefined) {
      const filter = this.filterRecords.get(options.collisionFilter);
      if (filter) {
        creation.mCollisionGroup.SetGroupFilter(filter.filter);
        creation.mCollisionGroup.SetGroupID(0);
        creation.mCollisionGroup.SetSubGroupID(options.subGroup ?? 0);
      }
    }

    const body = this.bodies.CreateBody(creation);
    // Keep the Body pointer and a cached BodyID. CreateAndAddBody returns a
    // temporary BodyID wrapper that must not be stored across native calls.
    const id = body.GetID();
    this.bodies.AddBody(
      id,
      options.activate === false ? this.J.EActivation_DontActivate : this.J.EActivation_Activate,
    );
    this.J.destroy(creation);
    this.J.destroy(bodyPosition);
    this.J.destroy(bodyRotation);

    const handle = this.nextHandle++;
    this.bodyRecords.set(handle, { body, id });
    return handle;
  }

  private createStaticBox(
    halfX: number,
    halfY: number,
    halfZ: number,
    position: Vec3Like,
    friction: number,
  ): number {
    if (!isFiniteVec3(position) || ![halfX, halfY, halfZ].every(Number.isFinite)) return 0;
    const half = new this.J.Vec3(halfX, halfY, halfZ);
    const shape = new this.J.BoxShape(half, Math.min(0.02, Math.min(halfX, halfY, halfZ) * 0.45));
    this.J.destroy(half);

    const bodyPosition = new this.J.RVec3(position.x, position.y, position.z);
    const bodyRotation = new this.J.Quat(0, 0, 0, 1);
    const creation = new this.J.BodyCreationSettings(
      shape,
      bodyPosition,
      bodyRotation,
      this.J.EMotionType_Static,
      OBJECT_LAYER_STATIC,
    );
    creation.mFriction = friction;
    creation.mRestitution = 0;
    creation.mAllowSleeping = false;

    const body = this.bodies.CreateBody(creation);
    const id = body.GetID();
    this.bodies.AddBody(id, this.J.EActivation_DontActivate);
    this.J.destroy(creation);
    this.J.destroy(bodyPosition);
    this.J.destroy(bodyRotation);

    const handle = this.nextHandle++;
    this.bodyRecords.set(handle, { body, id });
    return handle;
  }

  removeBody(handle: number): void {
    if (this.disposed) return;
    const record = this.bodyRecords.get(handle);
    if (!record) return;
    try {
      if (this.bodies.IsAdded(record.id)) this.bodies.RemoveBody(record.id);
      this.bodies.DestroyBody(record.id);
    } catch (error) {
      console.warn('[physics] Failed to destroy a Jolt body.', error);
    }
    this.bodyRecords.delete(handle);
  }

  readBodyTransform(handle: number, out: BodyTransform): boolean {
    if (this.disposed) return false;
    const record = this.bodyRecords.get(handle);
    if (!record || !this.bodies.IsAdded(record.id)) return false;
    this.bodies.GetPositionAndRotation(record.id, this.tmpPosition, this.tmpRotation);
    out.px = this.tmpPosition.GetX();
    out.py = this.tmpPosition.GetY();
    out.pz = this.tmpPosition.GetZ();
    out.qx = this.tmpRotation.GetX();
    out.qy = this.tmpRotation.GetY();
    out.qz = this.tmpRotation.GetZ();
    out.qw = this.tmpRotation.GetW();
    // Never hand a poisoned transform to the presentation layer: callers would
    // write NaN into shared three.js matrices and corrupt the whole frame.
    if (![out.px, out.py, out.pz, out.qx, out.qy, out.qz, out.qw].every(Number.isFinite)) return false;
    return true;
  }

  addImpulse(handle: number, x: number, y: number, z: number): void {
    if (this.disposed) return;
    const record = this.bodyRecords.get(handle);
    if (!record) return;
    if (![x, y, z].every(Number.isFinite)) return;
    const impulse = new this.J.Vec3(x, y, z);
    record.body.AddImpulse(impulse);
    this.J.destroy(impulse);
  }

  addAngularImpulse(handle: number, x: number, y: number, z: number): void {
    if (this.disposed) return;
    const record = this.bodyRecords.get(handle);
    if (!record) return;
    if (![x, y, z].every(Number.isFinite)) return;
    const impulse = new this.J.Vec3(x, y, z);
    record.body.AddAngularImpulse(impulse);
    this.J.destroy(impulse);
  }

  // ---------------------------------------------------------------------------
  // Constraints and collision groups
  // ---------------------------------------------------------------------------

  /**
   * Creates a group filter whose subgroups can be selectively excluded. A
   * ragdoll uses this to stop its own capsules from pushing each other apart.
   */
  createCollisionFilter(subGroupCount: number): number {
    if (this.disposed) return 0;
    const filter = new this.J.GroupFilterTable(Math.max(2, subGroupCount));
    filter.AddRef(); // Own a reference until the ragdoll releases it.
    const handle = this.nextHandle++;
    this.filterRecords.set(handle, { filter });
    return handle;
  }

  disableCollision(filterHandle: number, subGroupA: number, subGroupB: number): void {
    const record = this.filterRecords.get(filterHandle);
    if (!record) return;
    record.filter.DisableCollision(subGroupA, subGroupB);
  }

  releaseCollisionFilter(handle: number): void {
    if (this.disposed) return;
    const record = this.filterRecords.get(handle);
    if (!record) return;
    this.filterRecords.delete(handle);
    record.filter.Release();
  }

  createPointConstraint(bodyA: number, bodyB: number, point: Vec3Like): number {
    if (this.disposed) return 0;
    const recordA = this.bodyRecords.get(bodyA);
    const recordB = this.bodyRecords.get(bodyB);
    if (!recordA || !recordB) return 0;
    if (!isFiniteVec3(point)) return 0;

    const worldPoint = new this.J.RVec3(point.x, point.y, point.z);
    const settings = new this.J.PointConstraintSettings();
    settings.mSpace = this.J.EConstraintSpace_WorldSpace;
    settings.mPoint1 = worldPoint;
    settings.mPoint2 = worldPoint;
    settings.mNumVelocityStepsOverride = 16;
    settings.mNumPositionStepsOverride = 8;

    const constraint = settings.Create(recordA.body, recordB.body);
    this.J.destroy(settings);
    this.J.destroy(worldPoint);

    constraint.AddRef(); // PhysicsSystem takes its own reference on AddConstraint.
    const handle = this.nextHandle++;
    this.constraintRecords.set(handle, { constraint });
    this.system.AddConstraint(constraint);
    return handle;
  }

  removeConstraint(handle: number): void {
    if (this.disposed) return;
    const record = this.constraintRecords.get(handle);
    if (!record) return;
    try {
      this.system.RemoveConstraint(record.constraint);
      record.constraint.Release();
    } catch (error) {
      console.warn('[physics] Failed to release a Jolt constraint.', error);
    }
    this.constraintRecords.delete(handle);
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  dispose(): void {
    if (this.disposed) return;

    // Keep the disposed flag false until the teardown helpers have run; they
    // guard against use-after-dispose on their own.
    try {
      for (const handle of Array.from(this.constraintRecords.keys())) this.removeConstraint(handle);
      for (const handle of Array.from(this.bodyRecords.keys())) this.removeBody(handle);
      for (const handle of Array.from(this.filterRecords.keys())) this.releaseCollisionFilter(handle);

      this.J.destroy(this.tmpPosition);
      this.J.destroy(this.tmpRotation);
      this.J.destroy(this.world);
      // The world was the last consumer of the native layer tables; release
      // them only now, otherwise the physics system would dangle mid-teardown.
      // ObjectLayerPairFilterTable is JS-managed in the current bindings and
      // must NOT go through J.destroy (traps with "table index out of bounds").
      this.J.destroy(this.objectVsBroadPhaseLayerFilter);
      this.J.destroy(this.broadPhaseLayerInterface);
    } catch (error) {
      console.warn('[physics] Jolt teardown encountered an error.', error);
    } finally {
      this.bodyRecords.clear();
      this.constraintRecords.clear();
      this.filterRecords.clear();
      this.arenaBodies.length = 0;
      this.disposed = true;
    }
  }
}

function isFiniteVec3(v: { readonly x: number; readonly y: number; readonly z: number }): boolean {
  return Number.isFinite(v.x) && Number.isFinite(v.y) && Number.isFinite(v.z);
}

/**
 * Returns a finite, unit-length rotation. Zero-length or NaN quaternions
 * collapse to identity instead of spawning a garbage orientation, because a
 * spawn should not fail over a presentation-only detail.
 */
function sanitizeRotation(q: QuatLike): QuatLike {
  if (![q.x, q.y, q.z, q.w].every(Number.isFinite)) return { x: 0, y: 0, z: 0, w: 1 };
  const lengthSq = q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w;
  if (lengthSq < 1e-8) return { x: 0, y: 0, z: 0, w: 1 };
  const inv = 1 / Math.sqrt(lengthSq);
  return { x: q.x * inv, y: q.y * inv, z: q.z * inv, w: q.w * inv };
}
