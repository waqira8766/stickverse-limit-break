import {
  BoxGeometry,
  Color,
  DoubleSide,
  DynamicDrawUsage,
  Group,
  InstancedMesh,
  Matrix4,
  NormalBlending,
  Quaternion,
  ShaderMaterial,
  Vector3,
  type InstancedBufferAttribute,
} from 'three';
import { BONE_NAMES, type BoneName } from '../animation/types';
import type { FighterView } from '../fighters/FighterView';
import { Rng } from '../core/Rng';
import { AFTERIMAGE_FRAGMENT, AFTERIMAGE_VERTEX } from './shaders';
import { instancedAttribute } from './common';

interface LimbSegment {
  a: BoneName;
  b: BoneName;
  width: number;
}

/**
 * A silhouette is a small set of tapered boxes between rig bones. Sixteen
 * limbs plus a head is enough to read as a fighter at fighting-game distance
 * while staying a single instanced draw call.
 */
const LIMB_SEGMENTS: readonly LimbSegment[] = [
  { a: 'hips', b: 'spine', width: 0.145 },
  { a: 'spine', b: 'chest', width: 0.155 },
  { a: 'chest', b: 'neck', width: 0.135 },
  { a: 'neck', b: 'head', width: 0.095 },
  { a: 'shoulderL', b: 'upperArmL', width: 0.085 },
  { a: 'upperArmL', b: 'lowerArmL', width: 0.065 },
  { a: 'lowerArmL', b: 'handL', width: 0.052 },
  { a: 'shoulderR', b: 'upperArmR', width: 0.085 },
  { a: 'upperArmR', b: 'lowerArmR', width: 0.065 },
  { a: 'lowerArmR', b: 'handR', width: 0.052 },
  { a: 'hips', b: 'thighL', width: 0.09 },
  { a: 'thighL', b: 'shinL', width: 0.085 },
  { a: 'shinL', b: 'footL', width: 0.07 },
  { a: 'hips', b: 'thighR', width: 0.09 },
  { a: 'thighR', b: 'shinR', width: 0.085 },
  { a: 'shinR', b: 'footR', width: 0.07 },
];

const HEAD_INDEX = LIMB_SEGMENTS.length;
const SEGMENT_COUNT = LIMB_SEGMENTS.length + 1;
const SLOT_CAPACITY = 14;
const UP = new Vector3(0, 1, 0);

export class AfterimageLayer {
  readonly mesh: InstancedMesh;

  private readonly material: ShaderMaterial;
  private readonly aColor: InstancedBufferAttribute;
  private readonly aBirth: InstancedBufferAttribute;
  private readonly aLife: InstancedBufferAttribute;
  private readonly slotColors: Color[] = [];
  private readonly slotBirth = new Float32Array(SLOT_CAPACITY);
  private readonly slotLife = new Float32Array(SLOT_CAPACITY);
  private readonly bonePositions = new Map<BoneName, Vector3>();
  private readonly rng = new Rng(0xb10c_5eed);
  private readonly tmpMid = new Vector3();
  private readonly tmpDir = new Vector3();
  private readonly tmpScale = new Vector3();
  private readonly tmpQuat = new Quaternion();
  private readonly tmpMatrix = new Matrix4();
  private nextSlot = 0;
  private maxSlots = SLOT_CAPACITY;
  private time = 0;

  constructor(root: Group) {
    const instanceCount = SLOT_CAPACITY * SEGMENT_COUNT;
    this.aColor = instancedAttribute(instanceCount, 3);
    this.aBirth = instancedAttribute(instanceCount, 1);
    this.aLife = instancedAttribute(instanceCount, 1);

    const geometry = new BoxGeometry(1, 1, 1);
    geometry.setAttribute('aColor', this.aColor);
    geometry.setAttribute('aBirth', this.aBirth);
    geometry.setAttribute('aLife', this.aLife);

    for (let i = 0; i < instanceCount; i++) {
      this.aBirth.array[i] = -999;
      this.aLife.array[i] = 1;
      this.aColor.array[i * 3] = 0.8;
      this.aColor.array[i * 3 + 1] = 0.8;
      this.aColor.array[i * 3 + 2] = 0.8;
    }
    this.aBirth.needsUpdate = true;
    this.aLife.needsUpdate = true;
    this.aColor.needsUpdate = true;

    this.material = new ShaderMaterial({
      uniforms: {
        uTime: { value: 0 },
      },
      vertexShader: AFTERIMAGE_VERTEX,
      fragmentShader: AFTERIMAGE_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: NormalBlending,
      side: DoubleSide,
      toneMapped: false,
    });
    this.material.name = 'vfx-afterimage-material';

    this.mesh = new InstancedMesh(geometry, this.material, instanceCount);
    this.mesh.name = 'vfx-afterimages';
    this.mesh.instanceMatrix.setUsage(DynamicDrawUsage);
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 2;
    this.mesh.visible = false;
    root.add(this.mesh);

    for (let i = 0; i < SLOT_CAPACITY; i++) {
      this.slotColors.push(new Color(1, 1, 1));
      this.slotBirth[i] = -999;
      this.slotLife[i] = 1;
    }
    for (const name of BONE_NAMES) this.bonePositions.set(name, new Vector3());
  }

  get activeSlots(): number {
    return this.maxSlots;
  }

  setMaxSlots(maxSlots: number): void {
    this.maxSlots = Math.max(1, Math.min(SLOT_CAPACITY, Math.round(maxSlots)));
  }

  /**
   * Snapshot the current rig pose. Multiple copies are offset backwards along
   * the fighter's facing so a dash reads as a smear of ink silhouettes.
   */
  spawn(view: FighterView, color: Color, count = 1, facing: 1 | -1 = 1): void {
    const sim = view.currentSim;
    if (!sim || this.maxSlots <= 0) return;
    view.group.updateMatrixWorld(true);
    for (const [name, out] of this.bonePositions) {
      if (!view.rig.bones.has(name)) {
        out.set(0, 0, 0);
        continue;
      }
      view.rig.getBonePosition(name, out);
    }

    const styleScale = view.definition.style.scale;
    const usableSlots = Math.max(1, Math.min(this.maxSlots, SLOT_CAPACITY));
    const copies = Math.max(1, Math.min(3, Math.round(count)));
    for (let n = 0; n < copies; n++) {
      const slot = this.nextSlot % usableSlots;
      this.nextSlot = (this.nextSlot + 1) % usableSlots;
      const birth = this.time - n * 0.035;
      const life = 0.26 + this.rng.range(0, 0.1);
      this.slotBirth[slot] = birth;
      this.slotLife[slot] = life;
      this.slotColors[slot].copy(color);
      const offsetX = -facing * (n + 0.55) * 0.1 * styleScale;
      this.writeSlot(slot, offsetX, styleScale, this.slotColors[slot], birth, life);
    }

    this.mesh.instanceMatrix.needsUpdate = true;
    this.aColor.needsUpdate = true;
    this.aBirth.needsUpdate = true;
    this.aLife.needsUpdate = true;
    this.mesh.visible = true;
  }

  update(_dt: number, time: number): void {
    this.time = time;
    this.material.uniforms.uTime.value = time;
    if (!this.mesh.visible) return;
    let alive = false;
    for (let slot = 0; slot < SLOT_CAPACITY; slot++) {
      if (this.slotBirth[slot] + this.slotLife[slot] > time) {
        alive = true;
        break;
      }
    }
    if (!alive) this.mesh.visible = false;
  }

  clear(): void {
    for (let i = 0; i < this.slotBirth.length; i++) {
      this.slotBirth[i] = -999;
      this.slotLife[i] = 1;
    }
    for (let i = 0; i < this.aBirth.count; i++) this.aBirth.array[i] = -999;
    this.aBirth.needsUpdate = true;
    this.mesh.visible = false;
  }

  private writeSlot(slot: number, offsetX: number, styleScale: number, color: Color, birth: number, life: number): void {
    const base = slot * SEGMENT_COUNT;
    for (let i = 0; i < LIMB_SEGMENTS.length; i++) {
      const segment = LIMB_SEGMENTS[i];
      const a = this.bonePositions.get(segment.a);
      const b = this.bonePositions.get(segment.b);
      if (!a || !b) continue;
      this.writeSegment(base + i, a, b, segment.width, styleScale, offsetX);
      this.writeInstanceAttributes(base + i, color, birth, life);
    }

    const head = this.bonePositions.get('head');
    if (head) {
      this.tmpQuat.identity();
      this.tmpScale.set(0.23 * styleScale, 0.27 * styleScale, 0.22 * styleScale);
      this.tmpMid.set(head.x + offsetX, head.y, head.z);
      this.tmpMatrix.compose(this.tmpMid, this.tmpQuat, this.tmpScale);
      this.mesh.setMatrixAt(base + HEAD_INDEX, this.tmpMatrix);
      this.writeInstanceAttributes(base + HEAD_INDEX, color, birth, life);
    }
  }

  private writeSegment(
    index: number,
    a: Vector3,
    b: Vector3,
    width: number,
    styleScale: number,
    offsetX: number,
  ): void {
    this.tmpDir.set(b.x - a.x, b.y - a.y, b.z - a.z);
    const length = this.tmpDir.length();
    if (length < 0.0001) {
      this.tmpMatrix.makeScale(0, 0, 0);
      this.mesh.setMatrixAt(index, this.tmpMatrix);
      return;
    }
    this.tmpDir.multiplyScalar(1 / length);
    this.tmpQuat.setFromUnitVectors(UP, this.tmpDir);
    this.tmpScale.set(width * styleScale, length, width * styleScale);
    this.tmpMid.set((a.x + b.x) * 0.5 + offsetX, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5);
    this.tmpMatrix.compose(this.tmpMid, this.tmpQuat, this.tmpScale);
    this.mesh.setMatrixAt(index, this.tmpMatrix);
  }

  private writeInstanceAttributes(index: number, color: Color, birth: number, life: number): void {
    const c = index * 3;
    this.aColor.array[c] = color.r;
    this.aColor.array[c + 1] = color.g;
    this.aColor.array[c + 2] = color.b;
    this.aBirth.array[index] = birth;
    this.aLife.array[index] = life;
  }

  dispose(): void {
    this.mesh.removeFromParent();
    this.mesh.dispose();
    this.mesh.geometry.dispose();
    this.material.dispose();
  }
}
