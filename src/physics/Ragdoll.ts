import {
  BackSide,
  BoxGeometry,
  BufferGeometry,
  CapsuleGeometry,
  CircleGeometry,
  Color,
  ConeGeometry,
  CylinderGeometry,
  Float32BufferAttribute,
  Group,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  RingGeometry,
  Scene,
  SphereGeometry,
  TorusGeometry,
  Vector3,
  Quaternion,
} from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import type { BoneName } from '../animation/types';
import type { QualityPreset } from '../core/Settings';
import type { Rng } from '../core/Rng';
import type { FighterRig, RigStyle } from '../fighters/Rig';
import { createBodyTransform, type BodyTransform, type RagdollHandle } from './types';
import type { JoltAdapter } from './JoltAdapter';

const LIFETIME = 6;
const FADE_TIME = 0.9;
/** Below this a ragdoll part has fallen out of the world; freeze its last pose. */
const KILL_PLANE_Y = -24;

type PartRole =
  | 'pelvis'
  | 'spine'
  | 'chest'
  | 'head'
  | 'upperArmL'
  | 'lowerArmL'
  | 'upperArmR'
  | 'lowerArmR'
  | 'thighL'
  | 'shinL'
  | 'thighR'
  | 'shinR';

type PartKind = 'torso' | 'head' | 'arm' | 'leg';

interface PartDefinition {
  role: PartRole;
  start: BoneName;
  end: BoneName | null;
  /** Radius in style-scale units. Multiplied by RigStyle.scale. */
  radius: number;
  kind: PartKind;
  color: string;
}

interface RagdollPart {
  role: PartRole;
  body: number;
  group: Group;
  transform: BodyTransform;
}

export interface RagdollOptions {
  adapter: JoltAdapter;
  scene: Scene;
  rig: FighterRig;
  style: RigStyle;
  impulse: Vector3;
  rng: Rng;
  quality?: QualityPreset;
}

const UP = new Vector3(0, 1, 0);
const ONE = new Vector3(1, 1, 1);

/**
 * Cosmetic KO ragdoll made from the live FighterRig pose.
 *
 * Every visual limb owns one Jolt capsule/sphere body. Point constraints at
 * the captured joint positions preserve the pose and let the body fold
 * naturally. All bodies in one ragdoll share a collision group with
 * self-collision disabled to prevent capsule-vs-capsule jitter.
 */
export class Ragdoll implements RagdollHandle {
  readonly root = new Group();

  private readonly adapter: JoltAdapter;
  private readonly scene: Scene;
  private readonly rig: FighterRig;
  private readonly style: RigStyle;
  private readonly rng: Rng;
  private readonly quality: QualityPreset | undefined;
  private readonly bodyMaterial: MeshStandardMaterial;
  private readonly outlineMaterial: MeshBasicMaterial;
  private readonly outlinesVisible: boolean;
  private readonly parts: RagdollPart[] = [];
  private readonly byRole = new Map<PartRole, RagdollPart>();
  private readonly constraintHandles: number[] = [];

  private filterHandle = 0;
  private age = 0;
  private activeState = true;
  private disposed = false;

  onDispose: ((ragdoll: Ragdoll) => void) | null = null;

  private constructor(options: RagdollOptions) {
    this.adapter = options.adapter;
    this.scene = options.scene;
    this.rig = options.rig;
    this.style = options.style;
    this.rng = options.rng;
    this.quality = options.quality;
    this.root.name = `ragdoll-${options.style.id}`;

    this.outlinesVisible = this.quality ? this.quality.outlines : true;
    this.bodyMaterial = new MeshStandardMaterial({
      vertexColors: true,
      roughness: 0.62,
      metalness: 0.02,
      emissive: new Color(options.style.aura),
      emissiveIntensity: 0.05,
      transparent: true,
      opacity: 1,
    });
    this.bodyMaterial.name = `ragdoll-${options.style.id}-body`;
    this.outlineMaterial = new MeshBasicMaterial({
      color: '#080810',
      side: BackSide,
      transparent: true,
      opacity: 1,
    });
    this.outlineMaterial.name = `ragdoll-${options.style.id}-outline`;
  }

  static create(options: RagdollOptions): Ragdoll | null {
    const ragdoll = new Ragdoll(options);
    try {
      ragdoll.build(options.impulse);
      options.scene.add(ragdoll.root);
      ragdoll.sync();
      return ragdoll;
    } catch (error) {
      console.warn('[physics] Ragdoll construction failed; skipping ragdoll.', error);
      ragdoll.dispose();
      return null;
    }
  }

  get active(): boolean {
    return this.activeState;
  }

  get partCount(): number {
    return this.parts.length;
  }

  private build(impulse: Vector3): void {
    const style = this.style;
    const scale = clamp(style.scale, 0.5, 2);
    this.rig.root.updateMatrixWorld(true);

    const rootRotation = new Quaternion();
    this.rig.root.getWorldQuaternion(rootRotation);
    const forward = new Vector3(0, 0, 1).applyQuaternion(rootRotation).normalize();
    const right = new Vector3(1, 0, 0).applyQuaternion(rootRotation).normalize();

    const coat = style.outfit === 'coat';
    const armColor = coat ? style.primary : style.skin;
    const shinColor = coat ? style.primary : style.skin;

    const definitions: PartDefinition[] = [
      { role: 'pelvis', start: 'hips', end: 'spine', radius: 0.145, kind: 'torso', color: style.primary },
      { role: 'spine', start: 'spine', end: 'chest', radius: 0.152, kind: 'torso', color: style.primary },
      { role: 'chest', start: 'chest', end: 'neck', radius: 0.17, kind: 'torso', color: style.primary },
      { role: 'head', start: 'head', end: null, radius: 0.165, kind: 'head', color: style.skin },
      { role: 'upperArmL', start: 'upperArmL', end: 'lowerArmL', radius: 0.062, kind: 'arm', color: armColor },
      { role: 'lowerArmL', start: 'lowerArmL', end: 'handL', radius: 0.054, kind: 'arm', color: armColor },
      { role: 'upperArmR', start: 'upperArmR', end: 'lowerArmR', radius: 0.062, kind: 'arm', color: armColor },
      { role: 'lowerArmR', start: 'lowerArmR', end: 'handR', radius: 0.054, kind: 'arm', color: armColor },
      { role: 'thighL', start: 'thighL', end: 'shinL', radius: 0.08, kind: 'leg', color: style.primary },
      { role: 'shinL', start: 'shinL', end: 'footL', radius: 0.063, kind: 'leg', color: shinColor },
      { role: 'thighR', start: 'thighR', end: 'shinR', radius: 0.08, kind: 'leg', color: style.primary },
      { role: 'shinR', start: 'shinR', end: 'footR', radius: 0.063, kind: 'leg', color: shinColor },
    ];

    const required = new Set<BoneName>();
    for (const def of definitions) {
      required.add(def.start);
      if (def.end) required.add(def.end);
    }
    required.add('neck');

    const positions = new Map<BoneName, Vector3>();
    for (const name of required) {
      const bone = this.rig.bones.get(name);
      if (!bone) throw new Error(`FighterRig is missing bone "${name}"`);
      positions.set(name, bone.getWorldPosition(new Vector3()));
    }
    const headBone = this.rig.bones.get('head');
    if (!headBone) throw new Error('FighterRig is missing bone "head"');
    const headRotation = headBone.getWorldQuaternion(new Quaternion()).normalize();

    this.filterHandle = this.adapter.createCollisionFilter(definitions.length);
    for (let a = 0; a < definitions.length; a++) {
      for (let b = a + 1; b < definitions.length; b++) {
        this.adapter.disableCollision(this.filterHandle, a, b);
      }
    }

    for (let i = 0; i < definitions.length; i++) {
      const def = definitions[i];
      const start = positions.get(def.start)!;
      let bodyPosition: Vector3;
      let bodyRotation: Quaternion;
      let length: number;
      let radius = def.radius * scale;

      if (def.role === 'head') {
        length = radius * 2;
        bodyPosition = start.clone();
        bodyRotation = headRotation.clone();
      } else {
        const end = positions.get(def.end!)!;
        const direction = end.clone().sub(start);
        length = direction.length();
        if (length < 0.02) throw new Error(`Degenerate ragdoll bone segment "${def.role}"`);
        radius = Math.min(radius, length * 0.45);
        bodyPosition = start.clone().add(end).multiplyScalar(0.5);
        if (def.kind === 'torso') {
          // Torso bones point +Y at their child, so the live bone quaternion
          // already carries the authored chest twist and forward lean.
          const startBone = this.rig.bones.get(def.start);
          bodyRotation = startBone
            ? startBone.getWorldQuaternion(new Quaternion()).normalize()
            : orientationFromY(direction, forward, right);
        } else {
          bodyRotation = orientationFromY(direction, forward, right);
        }
      }

      const options = {
        friction: 0.86,
        restitution: 0.02,
        linearDamping: 0.03,
        angularDamping: 0.14,
        allowSleep: true,
        velocitySteps: 18,
        positionSteps: 10,
        collisionFilter: this.filterHandle,
        subGroup: i,
        linearCast: def.role === 'head',
      };

      let body: number;
      if (def.role === 'head') {
        body = this.adapter.createSphere(radius, bodyPosition, bodyRotation, options);
      } else {
        const halfHeight = Math.max(0.01, length * 0.5 - radius);
        body = this.adapter.createCapsule(halfHeight, radius, bodyPosition, bodyRotation, options);
      }
      if (!body) throw new Error(`Jolt refused ragdoll body "${def.role}"`);

      const group = new Group();
      group.name = `ragdoll-${def.role}`;
      group.position.copy(bodyPosition);
      group.quaternion.copy(bodyRotation);
      this.root.add(group);

      // Register the part before building visuals so a geometry failure still
      // destroys the Jolt body during the catch-and-dispose path.
      const part: RagdollPart = {
        role: def.role,
        body,
        group,
        transform: createBodyTransform(),
      };
      this.parts.push(part);
      this.byRole.set(def.role, part);

      const geometry = this.buildPartGeometry(def, length, radius);
      if (!geometry) throw new Error(`Failed to merge ragdoll geometry "${def.role}"`);
      const mesh = new Mesh(geometry, this.bodyMaterial);
      mesh.name = `ragdoll-${def.role}-mesh`;
      mesh.castShadow = this.quality ? this.quality.shadowMap > 0 : true;
      mesh.receiveShadow = false;
      group.add(mesh);

      const outline = new Mesh(geometry, this.outlineMaterial);
      outline.name = `ragdoll-${def.role}-ink`;
      outline.scale.setScalar(1.045);
      outline.visible = this.outlinesVisible;
      outline.castShadow = false;
      outline.receiveShadow = false;
      group.add(outline);
    }

    this.connect('pelvis', 'spine', 'spine', positions);
    this.connect('spine', 'chest', 'chest', positions);
    this.connect('chest', 'head', 'neck', positions);
    this.connect('chest', 'upperArmL', 'upperArmL', positions);
    this.connect('chest', 'upperArmR', 'upperArmR', positions);
    this.connect('upperArmL', 'lowerArmL', 'lowerArmL', positions);
    this.connect('upperArmR', 'lowerArmR', 'lowerArmR', positions);
    this.connect('pelvis', 'thighL', 'thighL', positions);
    this.connect('pelvis', 'thighR', 'thighR', positions);
    this.connect('thighL', 'shinL', 'shinL', positions);
    this.connect('thighR', 'shinR', 'shinR', positions);

    this.applyImpulse(impulse);
  }

  private connect(a: PartRole, b: PartRole, jointBone: BoneName, positions: Map<BoneName, Vector3>): void {
    const partA = this.byRole.get(a);
    const partB = this.byRole.get(b);
    const joint = positions.get(jointBone);
    if (!partA || !partB || !joint) return;
    const handle = this.adapter.createPointConstraint(partA.body, partB.body, joint);
    if (handle) this.constraintHandles.push(handle);
  }

  private applyImpulse(impulse: Vector3): void {
    if (!Number.isFinite(impulse.x) || !Number.isFinite(impulse.y) || !Number.isFinite(impulse.z)) return;
    const rng = this.rng;
    const power = 7.2;
    const magnitude = Math.hypot(impulse.x, impulse.y, impulse.z);

    const chest = this.byRole.get('chest');
    const pelvis = this.byRole.get('pelvis');
    const head = this.byRole.get('head');

    if (chest) {
      this.adapter.addImpulse(
        chest.body,
        impulse.x * power * 1.15,
        (impulse.y + 1.9) * power * 1.15,
        impulse.z * power * 1.15,
      );
      this.adapter.addAngularImpulse(
        chest.body,
        rng.range(-1, 1) * (2 + magnitude * 0.35),
        rng.range(-1, 1) * (1.5 + magnitude * 0.25),
        rng.range(-1, 1) * (2 + magnitude * 0.35),
      );
    }
    if (pelvis) {
      this.adapter.addImpulse(
        pelvis.body,
        impulse.x * power * 0.55,
        (impulse.y + 0.6) * power * 0.55,
        impulse.z * power * 0.55,
      );
    }
    if (head) {
      this.adapter.addImpulse(
        head.body,
        impulse.x * power * 0.35 + rng.range(-0.7, 0.7),
        (impulse.y + 0.8) * power * 0.35,
        impulse.z * power * 0.35 + rng.range(-0.7, 0.7),
      );
      this.adapter.addAngularImpulse(
        head.body,
        rng.range(-1, 1) * (1.4 + magnitude * 0.2),
        rng.range(-1, 1) * (1.4 + magnitude * 0.2),
        rng.range(-1, 1) * (1.4 + magnitude * 0.2),
      );
    }

    for (const role of ['upperArmL', 'lowerArmL', 'upperArmR', 'lowerArmR', 'thighL', 'shinL', 'thighR', 'shinR'] as const) {
      const part = this.byRole.get(role);
      if (!part) continue;
      const factor = 0.15;
      this.adapter.addImpulse(
        part.body,
        impulse.x * power * factor + rng.range(-1.1, 1.1),
        (impulse.y + 0.5) * power * factor + rng.range(0, 0.9),
        impulse.z * power * factor + rng.range(-1.1, 1.1),
      );
      this.adapter.addAngularImpulse(
        part.body,
        rng.range(-1.4, 1.4),
        rng.range(-1.4, 1.4),
        rng.range(-1.4, 1.4),
      );
    }
  }

  /** Copy all body transforms into their presentation groups. */
  sync(): void {
    if (this.disposed) return;
    for (const part of this.parts) {
      if (!this.adapter.readBodyTransform(part.body, part.transform)) continue;
      // A part that tunneled out of the arena can never return; keep its last
      // on-stage pose instead of showing it falling forever into the void.
      if (part.transform.py < KILL_PLANE_Y) continue;
      part.group.position.set(part.transform.px, part.transform.py, part.transform.pz);
      part.group.quaternion.set(part.transform.qx, part.transform.qy, part.transform.qz, part.transform.qw);
    }
  }

  /** Ages the ragdoll and fades/removes it after its short presentation life. */
  tick(dt: number): void {
    if (this.disposed) return;
    this.age += clamp(dt, 0, 0.1);
    this.sync();

    if (this.age >= LIFETIME) {
      this.dispose();
      return;
    }
    const fade = this.age <= LIFETIME - FADE_TIME ? 1 : clamp((LIFETIME - this.age) / FADE_TIME, 0, 1);
    this.bodyMaterial.opacity = fade;
    this.bodyMaterial.depthWrite = fade > 0.55;
    this.outlineMaterial.opacity = fade;
    this.outlineMaterial.depthWrite = fade > 0.55;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.activeState = false;

    for (const handle of this.constraintHandles) this.adapter.removeConstraint(handle);
    this.constraintHandles.length = 0;
    for (const part of this.parts) this.adapter.removeBody(part.body);
    this.parts.length = 0;
    this.byRole.clear();
    if (this.filterHandle) {
      this.adapter.releaseCollisionFilter(this.filterHandle);
      this.filterHandle = 0;
    }

    this.scene.remove(this.root);
    const geometries = new Set<BufferGeometry>();
    this.root.traverse((child) => {
      const mesh = child as Mesh;
      if (mesh.isMesh) geometries.add(mesh.geometry);
    });
    this.root.clear();
    for (const geometry of geometries) geometry.dispose();
    this.bodyMaterial.dispose();
    this.outlineMaterial.dispose();

    this.onDispose?.(this);
    this.onDispose = null;
  }

  // ---------------------------------------------------------------------------
  // Presentation geometry
  // ---------------------------------------------------------------------------

  private buildPartGeometry(def: PartDefinition, length: number, radius: number): BufferGeometry | null {
    let parts: BufferGeometry[];
    switch (def.role) {
      case 'head':
        parts = this.buildHeadGeometry(radius);
        break;
      case 'pelvis':
      case 'spine':
      case 'chest':
        parts = this.buildTorsoGeometry(def.role, length, radius);
        break;
      case 'upperArmL':
      case 'lowerArmL':
      case 'upperArmR':
      case 'lowerArmR':
        parts = this.buildArmGeometry(def, length, radius);
        break;
      case 'thighL':
      case 'shinL':
      case 'thighR':
      case 'shinR':
        parts = this.buildLegGeometry(def, length, radius);
        break;
      default:
        parts = [];
    }

    if (parts.length === 0) return null;
    const merged = mergeGeometries(parts, false);
    for (const part of parts) part.dispose();
    if (merged) merged.computeBoundingSphere();
    return merged;
  }

  private buildTorsoGeometry(role: 'pelvis' | 'spine' | 'chest', length: number, radius: number): BufferGeometry[] {
    const style = this.style;
    const parts: BufferGeometry[] = [];
    const body = new CylinderGeometry(radius * 0.9, radius * 1.08, length, 12, 1);
    paint(body, style.primary, 0.84, 1.08);
    parts.push(body);

    const topCap = new SphereGeometry(radius * 0.96, 12, 9);
    topCap.translate(0, length * 0.5, 0);
    paint(topCap, style.primary, 0.86, 1.06);
    parts.push(topCap);

    const bottomCap = new SphereGeometry(radius * 0.9, 10, 8);
    bottomCap.translate(0, -length * 0.5, 0);
    paint(bottomCap, style.primary, 0.82, 1.02);
    parts.push(bottomCap);

    if (role === 'pelvis') {
      addTorus(parts, radius * 1.03, radius * 0.14, 5, 16, style.accent, 0, -length * 0.22, 0);
      if (style.outfit === 'gi') {
        addBox(parts, 0.075 * style.scale, 0.34 * style.scale, 0.018 * style.scale, style.secondary, 0.04 * style.scale, -length * 0.62, -radius * 0.82, -0.14);
        addBox(parts, 0.07 * style.scale, 0.05 * style.scale, 0.02 * style.scale, style.accent, 0.04 * style.scale, -length * 0.83, -radius * 0.82, -0.14);
      } else {
        for (const side of [-1, 1]) {
          addBox(
            parts,
            0.115 * style.scale,
            0.54 * style.scale,
            0.022 * style.scale,
            side > 0 ? style.primary : style.secondary,
            side * 0.115 * style.scale,
            -length * 0.74,
            -radius * 0.82,
            side * 0.16,
          );
          addBox(
            parts,
            0.02 * style.scale,
            0.5 * style.scale,
            0.024 * style.scale,
            style.trim,
            side * 0.115 * style.scale,
            -length * 0.74,
            -radius * 0.8,
            side * 0.16,
          );
        }
      }
    }

    if (role === 'chest') {
      addTorus(parts, radius * 0.66, radius * 0.115, 5, 18, style.secondary, 0, length * 0.44, 0);
      // Broad shoulder caps bridge the chest capsule and the upper-arm bodies,
      // which sit slightly outside the torso silhouette in the source rig.
      for (const side of [-1, 1]) {
        const pad = new SphereGeometry(radius * 0.55, 10, 8);
        pad.scale(1.2, 0.92, 1);
        pad.translate(side * 0.25 * style.scale, length * 0.33, 0);
        paint(pad, style.primary, 0.86, 1.08);
        parts.push(pad);
      }
      if (style.outfit === 'gi') {
        addBox(parts, radius * 0.27, length * 0.7, radius * 0.075, style.secondary, -radius * 0.48, length * 0.08, radius * 0.82, -0.3);
        addBox(parts, radius * 0.27, length * 0.7, radius * 0.075, style.secondary, radius * 0.48, length * 0.08, radius * 0.82, 0.3);
        const emblem = new CircleGeometry(radius * 0.3, 14);
        emblem.translate(0, length * 0.02, radius * 0.98);
        paint(emblem, style.accent, 0.95, 1.12);
        parts.push(emblem);
      } else {
        addBox(parts, radius * 0.09, length * 0.72, radius * 0.06, style.trim, -radius * 0.58, length * 0.05, radius * 0.8, -0.14);
        addBox(parts, radius * 0.09, length * 0.72, radius * 0.06, style.trim, radius * 0.58, length * 0.05, radius * 0.8, 0.14);
        const sigil = new RingGeometry(radius * 0.24, radius * 0.33, 16);
        sigil.translate(0, length * 0.04, radius * 0.98);
        paint(sigil, style.accent, 0.95, 1.12);
        parts.push(sigil);
      }
      if (style.id === 'ryujin') {
        const core = new SphereGeometry(radius * 0.2, 8, 6);
        core.translate(0, length * 0.12, radius * 0.96);
        paint(core, style.energy, 1, 1.2);
        parts.push(core);
      }
    }

    return parts;
  }

  private buildArmGeometry(def: PartDefinition, length: number, radius: number): BufferGeometry[] {
    const style = this.style;
    const parts: BufferGeometry[] = [];
    const isLower = def.role === 'lowerArmL' || def.role === 'lowerArmR';
    const limb = new CapsuleGeometry(radius, Math.max(0.012, length - radius * 2), 4, 10);
    paint(limb, def.color, 0.78, 1.03);
    parts.push(limb);

    const shoulder = new SphereGeometry(radius * 1.25, 10, 8);
    shoulder.translate(0, -length * 0.5, 0);
    paint(shoulder, isLower ? def.color : style.primary, 0.82, 1.04);
    parts.push(shoulder);

    if (isLower) {
      addCylinder(parts, radius * 1.08, radius * 1.08, 0.075 * style.scale, 9, style.trim, 0, length * 0.5 - radius * 0.8, 0);
      const hand = new SphereGeometry(radius * 1.32, 8, 7);
      hand.scale(1.05, 1.1, 1);
      hand.translate(0, length * 0.5 + radius * 0.22, 0);
      paint(hand, style.skin, 0.8, 1.02);
      parts.push(hand);
      const thumb = new SphereGeometry(radius * 0.42, 6, 5);
      thumb.translate(radius * 0.9, length * 0.5 + radius * 0.05, radius * 0.4);
      paint(thumb, style.skinShadow, 0.9, 1);
      parts.push(thumb);
    } else {
      const cuff = new CylinderGeometry(radius * 1.02, radius * 1.02, 0.06 * style.scale, 9);
      cuff.translate(0, -length * 0.5 + radius * 1.7, 0);
      paint(cuff, style.accent, 0.9, 1.08);
      parts.push(cuff);
    }
    return parts;
  }

  private buildLegGeometry(def: PartDefinition, length: number, radius: number): BufferGeometry[] {
    const style = this.style;
    const parts: BufferGeometry[] = [];
    const isShin = def.role === 'shinL' || def.role === 'shinR';
    const limb = new CapsuleGeometry(radius, Math.max(0.012, length - radius * 2), 4, 10);
    paint(limb, def.color, 0.78, 1.03);
    parts.push(limb);

    const hip = new SphereGeometry(radius * 1.18, 10, 8);
    hip.translate(0, -length * 0.5, 0);
    paint(hip, isShin ? def.color : style.primary, 0.8, 1.02);
    parts.push(hip);

    if (isShin) {
      const boot = new BoxGeometry(0.125 * style.scale, 0.105 * style.scale, 0.28 * style.scale);
      boot.translate(0.012 * style.scale, length * 0.5 - 0.01, 0.085 * style.scale);
      paint(boot, style.boots, 0.72, 0.92);
      parts.push(boot);
      const toe = new SphereGeometry(radius * 1.15, 8, 6);
      toe.scale(0.95, 0.55, 1.05);
      toe.translate(0, length * 0.5 - 0.045 * style.scale, 0.22 * style.scale);
      paint(toe, style.boots, 0.7, 0.9);
      parts.push(toe);
      addBox(parts, 0.02 * style.scale, 0.15 * style.scale, 0.07 * style.scale, style.accent, radius * 0.95, length * 0.2, 0.03);
    } else {
      const knee = new SphereGeometry(radius * 1.05, 8, 7);
      knee.translate(0, length * 0.5, 0);
      paint(knee, style.primary, 0.84, 1.04);
      parts.push(knee);
    }
    return parts;
  }

  private buildHeadGeometry(radius: number): BufferGeometry[] {
    const style = this.style;
    const rng = this.rng;
    const parts: BufferGeometry[] = [];

    const skull = new SphereGeometry(radius, 16, 12);
    skull.scale(0.94, 1.06, 0.92);
    paint(skull, style.skin, 0.76, 1.02);
    parts.push(skull);

    for (const side of [-1, 1]) {
      const ear = new SphereGeometry(radius * 0.17, 7, 5);
      ear.translate(side * radius * 0.92, radius * 0.02, 0);
      paint(ear, style.skinShadow, 0.85, 1);
      parts.push(ear);
    }

    const nose = new ConeGeometry(radius * 0.085, radius * 0.2, 4);
    nose.rotateX(Math.PI / 2);
    nose.translate(0, -radius * 0.02, radius * 0.94);
    paint(nose, style.skinShadow, 0.8, 0.95);
    parts.push(nose);

    if (style.id === 'ryujin') {
      for (const side of [-1, 1]) {
        const eye = new BoxGeometry(radius * 0.27, radius * 0.075, radius * 0.02);
        eye.rotateZ(side * 0.18);
        eye.translate(side * radius * 0.33, radius * 0.05, radius * 0.86);
        paint(eye, style.eye, 1.05, 1.16);
        parts.push(eye);
        const brow = new BoxGeometry(radius * 0.34, radius * 0.055, radius * 0.02);
        brow.rotateZ(side * 0.26);
        brow.translate(side * radius * 0.35, radius * 0.17, radius * 0.84);
        paint(brow, style.hairShadow, 0.9, 1);
        parts.push(brow);
      }
    } else {
      const visor = new BoxGeometry(radius * 1.5, radius * 0.24, radius * 0.075);
      visor.translate(0, radius * 0.055, radius * 0.82);
      paint(visor, '#070811', 0.8, 1);
      parts.push(visor);
      const seam = new BoxGeometry(radius * 1.28, radius * 0.035, radius * 0.02);
      seam.translate(0, radius * 0.06, radius * 0.87);
      paint(seam, style.eye, 1.02, 1.2);
      parts.push(seam);
    }

    const spiky = style.hairType === 'spiky';
    const hairScale = radius / 0.165;
    const hairDirs: Array<[number, number, number, number, number]> = spiky
      ? [
          [0, 0.95, -0.32, 0.28, 0.055],
          [0.46, 0.78, -0.42, 0.25, 0.05],
          [-0.46, 0.78, -0.42, 0.25, 0.05],
          [0.22, 0.62, 0.58, 0.2, 0.045],
          [-0.22, 0.62, 0.58, 0.2, 0.045],
          [0.05, 0.45, -0.92, 0.3, 0.052],
          [0.62, 0.32, -0.65, 0.29, 0.045],
          [-0.62, 0.32, -0.65, 0.29, 0.045],
          [0, 0.24, -1, 0.32, 0.045],
        ]
      : [
          [0, 0.62, -0.9, 0.42, 0.06],
          [0.35, 0.42, -0.95, 0.38, 0.055],
          [-0.35, 0.42, -0.95, 0.38, 0.055],
          [0, 0.85, -0.55, 0.34, 0.05],
          [0.55, 0.12, -0.82, 0.34, 0.05],
          [-0.55, 0.12, -0.82, 0.34, 0.05],
          [0.68, 0.55, 0.18, 0.24, 0.045],
          [-0.68, 0.55, 0.18, 0.24, 0.045],
        ];

    for (const [dx, dy, dz, baseLength, baseRadius] of hairDirs) {
      const dir = new Vector3(dx, dy, dz).normalize();
      const base = dir.clone().multiplyScalar(radius * 0.74);
      base.y += radius * 0.12;
      const length = baseLength * hairScale * (0.9 + rng.next() * 0.22);
      const thickness = baseRadius * hairScale * (0.92 + rng.next() * 0.16);
      addCone(parts, base, dir, length * 0.42, thickness * 1.2, style.hairShadow, 0.8, 0.98);
      addCone(parts, base, dir, length, thickness, style.hair, 0.84, 1.14);
    }

    if (!spiky) {
      const tail = new Vector3(0, 0.12, -1).normalize();
      const tailBase = tail.clone().multiplyScalar(radius * 0.72);
      addCone(parts, tailBase, new Vector3(0, -0.42, -0.9).normalize(), radius * 0.7, radius * 0.24, style.hair, 0.78, 1.08);
    }

    if (style.id === 'ryujin') {
      addTorus(parts, radius * 1.0, radius * 0.12, 5, 18, style.accent, 0, radius * 0.31, 0, 1, 1, 0.92);
      for (let i = 0; i < 2; i++) {
        addBox(
          parts,
          radius * 0.16,
          radius * 0.72,
          radius * 0.045,
          i === 0 ? style.accent : style.secondary,
          (i === 0 ? -1 : 1) * radius * 0.12,
          -radius * 0.18,
          -radius * 0.94,
          -0.22,
        );
      }
    } else {
      addTorus(parts, radius * 0.99, radius * 0.13, 5, 18, '#080812', 0, radius * 0.29, 0, 1, 1, 0.94);
      addTorus(parts, radius * 1.0, radius * 0.015, 5, 20, style.accent, 0, radius * 0.14, 0, 1, 1, 1);
      addTorus(parts, radius * 1.34, radius * 0.02, 4, 22, style.accent, 0, radius * 0.04, 0);
    }

    return parts;
  }
}

// -----------------------------------------------------------------------------
// Geometry helpers
// -----------------------------------------------------------------------------

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

/**
 * Builds a right-handed basis whose +Y follows the bone and whose +Z keeps the
 * fighter's forward axis. That keeps belts, emblems and coat tails facing the
 * opponent even after the rig has yawed to face sideways.
 */
function orientationFromY(direction: Vector3, forward: Vector3, right: Vector3): Quaternion {
  const y = direction.clone().normalize();
  let z = forward.clone().addScaledVector(y, -forward.dot(y));
  if (z.lengthSq() < 1e-5) z = right.clone().addScaledVector(y, -right.dot(y));
  if (z.lengthSq() < 1e-5) z = new Vector3(0, 0, 1).addScaledVector(y, -y.z);
  z.normalize();
  const x = new Vector3().crossVectors(y, z).normalize();
  z.crossVectors(x, y).normalize();
  const basis = new Matrix4().makeBasis(x, y, z);
  return new Quaternion().setFromRotationMatrix(basis).normalize();
}

function paint(geometry: BufferGeometry, colorHex: string, darken = 0.86, lighten = 1.06): void {
  const base = new Color(colorHex);
  const position = geometry.attributes.position;
  const count = position.count;
  const colors = new Float32Array(count * 3);
  let minY = Infinity;
  let maxY = -Infinity;
  for (let i = 0; i < count; i++) {
    const y = position.getY(i);
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }
  const span = Math.max(1e-5, maxY - minY);
  for (let i = 0; i < count; i++) {
    const t = (position.getY(i) - minY) / span;
    const shade = darken + (lighten - darken) * t;
    colors[i * 3] = base.r * shade;
    colors[i * 3 + 1] = base.g * shade;
    colors[i * 3 + 2] = base.b * shade;
  }
  geometry.setAttribute('color', new Float32BufferAttribute(colors, 3));
}

function addTorus(
  parts: BufferGeometry[],
  radius: number,
  tube: number,
  radialSegments: number,
  tubularSegments: number,
  color: string,
  x: number,
  y: number,
  z: number,
  sx = 1,
  sy = 1,
  sz = 1,
): void {
  const geometry = new TorusGeometry(radius, tube, radialSegments, tubularSegments);
  geometry.rotateX(Math.PI / 2);
  geometry.scale(sx, sy, sz);
  geometry.translate(x, y, z);
  paint(geometry, color, 0.9, 1.08);
  parts.push(geometry);
}

function addBox(
  parts: BufferGeometry[],
  width: number,
  height: number,
  depth: number,
  color: string,
  x: number,
  y: number,
  z: number,
  rotationZ = 0,
): void {
  const geometry = new BoxGeometry(width, height, depth);
  if (rotationZ) geometry.rotateZ(rotationZ);
  geometry.translate(x, y, z);
  paint(geometry, color, 0.82, 1.04);
  parts.push(geometry);
}

function addCylinder(
  parts: BufferGeometry[],
  topRadius: number,
  bottomRadius: number,
  height: number,
  radialSegments: number,
  color: string,
  x: number,
  y: number,
  z: number,
): void {
  const geometry = new CylinderGeometry(topRadius, bottomRadius, height, radialSegments, 1);
  geometry.translate(x, y, z);
  paint(geometry, color, 0.86, 1.06);
  parts.push(geometry);
}

function addCone(
  parts: BufferGeometry[],
  base: Vector3,
  direction: Vector3,
  length: number,
  radius: number,
  color: string,
  darken = 0.82,
  lighten = 1.1,
): void {
  const geometry = new ConeGeometry(radius, length, 5, 1);
  geometry.translate(0, length * 0.5, 0);
  const rotation = new Quaternion().setFromUnitVectors(UP, direction.clone().normalize());
  const matrix = new Matrix4().compose(base, rotation, ONE);
  geometry.applyMatrix4(matrix);
  paint(geometry, color, darken, lighten);
  parts.push(geometry);
}
