import {
  AdditiveBlending,
  Color,
  DoubleSide,
  Group,
  Mesh,
  NormalBlending,
  ShaderMaterial,
  type InstancedBufferAttribute,
} from 'three';
import {
  createQuadGeometry,
  easeOutCubicLocal,
  instancedAttribute,
} from './common';
import {
  DECAL_FRAGMENT,
  DECAL_VERTEX,
  RING_FRAGMENT,
  RING_VERTEX,
  SMEAR_FRAGMENT,
  SMEAR_VERTEX,
} from './shaders';

/* ------------------------------------------------------------------ */
/* Shockwave rings                                                      */
/* ------------------------------------------------------------------ */

interface RingItem {
  active: boolean;
  x: number;
  y: number;
  z: number;
  r: number;
  g: number;
  b: number;
  start: number;
  end: number;
  life: number;
  age: number;
  alpha: number;
  mode: number;
  seed: number;
}

export interface RingSpawn {
  x: number;
  y: number;
  z: number;
  color: Color;
  startRadius?: number;
  endRadius?: number;
  life?: number;
  alpha?: number;
  /** 0 = flat on the ground, 1 = vertical screen-facing ring. */
  mode?: 0 | 1;
}

export class RingLayer {
  readonly capacity: number;
  private readonly geometry = createQuadGeometry();
  private readonly material: ShaderMaterial;
  private readonly mesh: Mesh;
  private readonly items: RingItem[] = [];
  private readonly aCenter: InstancedBufferAttribute;
  private readonly aColor: InstancedBufferAttribute;
  private readonly aRadius: InstancedBufferAttribute;
  private readonly aAlpha: InstancedBufferAttribute;
  private readonly aProgress: InstancedBufferAttribute;
  private readonly aMode: InstancedBufferAttribute;
  private readonly aSeed: InstancedBufferAttribute;
  private cursor = 0;

  constructor(root: Group, capacity = 30) {
    this.capacity = capacity;
    this.aCenter = instancedAttribute(capacity, 3);
    this.aColor = instancedAttribute(capacity, 3);
    this.aRadius = instancedAttribute(capacity, 1);
    this.aAlpha = instancedAttribute(capacity, 1);
    this.aProgress = instancedAttribute(capacity, 1);
    this.aMode = instancedAttribute(capacity, 1);
    this.aSeed = instancedAttribute(capacity, 1);
    this.geometry.setAttribute('aCenter', this.aCenter);
    this.geometry.setAttribute('aColor', this.aColor);
    this.geometry.setAttribute('aRadius', this.aRadius);
    this.geometry.setAttribute('aAlpha', this.aAlpha);
    this.geometry.setAttribute('aProgress', this.aProgress);
    this.geometry.setAttribute('aMode', this.aMode);
    this.geometry.setAttribute('aSeed', this.aSeed);

    this.material = new ShaderMaterial({
      vertexShader: RING_VERTEX,
      fragmentShader: RING_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: AdditiveBlending,
      side: DoubleSide,
      toneMapped: false,
    });
    this.material.name = 'vfx-shockwave-material';
    this.mesh = new Mesh(this.geometry, this.material);
    this.mesh.name = 'vfx-shockwaves';
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 5;
    this.mesh.visible = false;
    root.add(this.mesh);

    for (let i = 0; i < capacity; i++) {
      this.items.push({
        active: false,
        x: 0,
        y: 0,
        z: 0,
        r: 1,
        g: 1,
        b: 1,
        start: 0.2,
        end: 1,
        life: 0.3,
        age: 0,
        alpha: 0.7,
        mode: 1,
        seed: 0,
      });
    }
  }

  spawn(options: RingSpawn): void {
    let item: RingItem | null = null;
    for (let i = 0; i < this.capacity; i++) {
      const index = (this.cursor + i) % this.capacity;
      if (!this.items[index].active) {
        item = this.items[index];
        this.cursor = (index + 1) % this.capacity;
        break;
      }
    }
    if (!item) item = this.items[this.cursor];
    item.active = true;
    item.x = options.x;
    item.y = options.y;
    item.z = options.z;
    item.r = options.color.r;
    item.g = options.color.g;
    item.b = options.color.b;
    item.start = options.startRadius ?? 0.25;
    item.end = options.endRadius ?? 1.4;
    item.life = Math.max(0.05, options.life ?? 0.32);
    item.age = 0;
    item.alpha = options.alpha ?? 0.7;
    item.mode = options.mode ?? 1;
    item.seed = (this.cursor * 0.37 + (options.startRadius ?? 0.25) * 0.11) % 1;
  }

  update(dt: number): void {
    const centers = this.aCenter.array as Float32Array;
    const colors = this.aColor.array as Float32Array;
    const radii = this.aRadius.array as Float32Array;
    const alphas = this.aAlpha.array as Float32Array;
    const progresses = this.aProgress.array as Float32Array;
    const modes = this.aMode.array as Float32Array;
    const seeds = this.aSeed.array as Float32Array;
    let write = 0;

    for (const item of this.items) {
      if (!item.active) continue;
      item.age += dt;
      const progress = Math.min(1, item.age / item.life);
      if (progress >= 1) {
        item.active = false;
        continue;
      }
      const radius = item.start + (item.end - item.start) * easeOutCubicLocal(progress);
      const o3 = write * 3;
      centers[o3] = item.x;
      centers[o3 + 1] = item.y;
      centers[o3 + 2] = item.z;
      colors[o3] = item.r;
      colors[o3 + 1] = item.g;
      colors[o3 + 2] = item.b;
      radii[write] = radius;
      alphas[write] = item.alpha * Math.pow(1 - progress, 1.3);
      progresses[write] = progress;
      modes[write] = item.mode;
      seeds[write] = item.seed;
      write++;
    }

    this.geometry.instanceCount = write;
    this.mesh.visible = write > 0;
    this.aCenter.needsUpdate = true;
    this.aColor.needsUpdate = true;
    this.aRadius.needsUpdate = true;
    this.aAlpha.needsUpdate = true;
    this.aProgress.needsUpdate = true;
    this.aMode.needsUpdate = true;
    this.aSeed.needsUpdate = true;
  }

  clear(): void {
    for (const item of this.items) item.active = false;
    this.geometry.instanceCount = 0;
    this.mesh.visible = false;
  }

  dispose(): void {
    this.mesh.removeFromParent();
    this.geometry.dispose();
    this.material.dispose();
  }
}

/* ------------------------------------------------------------------ */
/* Anime smear arcs                                                     */
/* ------------------------------------------------------------------ */

interface SmearItem {
  active: boolean;
  x: number;
  y: number;
  z: number;
  r: number;
  g: number;
  b: number;
  alpha: number;
  angle: number;
  span: number;
  thickness: number;
  radius: number;
  life: number;
  age: number;
  seed: number;
}

export interface SmearSpawn {
  x: number;
  y: number;
  z: number;
  color: Color;
  radius?: number;
  angle?: number;
  span?: number;
  thickness?: number;
  life?: number;
  alpha?: number;
}

export class SmearLayer {
  readonly capacity: number;
  private readonly geometry = createQuadGeometry();
  private readonly material: ShaderMaterial;
  private readonly mesh: Mesh;
  private readonly items: SmearItem[] = [];
  private readonly aCenter: InstancedBufferAttribute;
  private readonly aColor: InstancedBufferAttribute;
  private readonly aAlpha: InstancedBufferAttribute;
  private readonly aAngle: InstancedBufferAttribute;
  private readonly aSpan: InstancedBufferAttribute;
  private readonly aThickness: InstancedBufferAttribute;
  private readonly aRadius: InstancedBufferAttribute;
  private readonly aSeed: InstancedBufferAttribute;
  private cursor = 0;

  constructor(root: Group, capacity = 22) {
    this.capacity = capacity;
    this.aCenter = instancedAttribute(capacity, 3);
    this.aColor = instancedAttribute(capacity, 3);
    this.aAlpha = instancedAttribute(capacity, 1);
    this.aAngle = instancedAttribute(capacity, 1);
    this.aSpan = instancedAttribute(capacity, 1);
    this.aThickness = instancedAttribute(capacity, 1);
    this.aRadius = instancedAttribute(capacity, 1);
    this.aSeed = instancedAttribute(capacity, 1);
    this.geometry.setAttribute('aCenter', this.aCenter);
    this.geometry.setAttribute('aColor', this.aColor);
    this.geometry.setAttribute('aAlpha', this.aAlpha);
    this.geometry.setAttribute('aAngle', this.aAngle);
    this.geometry.setAttribute('aSpan', this.aSpan);
    this.geometry.setAttribute('aThickness', this.aThickness);
    this.geometry.setAttribute('aRadius', this.aRadius);
    this.geometry.setAttribute('aSeed', this.aSeed);

    this.material = new ShaderMaterial({
      vertexShader: SMEAR_VERTEX,
      fragmentShader: SMEAR_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: AdditiveBlending,
      side: DoubleSide,
      toneMapped: false,
    });
    this.material.name = 'vfx-smear-material';
    this.mesh = new Mesh(this.geometry, this.material);
    this.mesh.name = 'vfx-smears';
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 8;
    this.mesh.visible = false;
    root.add(this.mesh);

    for (let i = 0; i < capacity; i++) {
      this.items.push({
        active: false,
        x: 0,
        y: 0,
        z: 0,
        r: 1,
        g: 1,
        b: 1,
        alpha: 0.7,
        angle: 0,
        span: 1.4,
        thickness: 0.09,
        radius: 1,
        life: 0.18,
        age: 0,
        seed: 0,
      });
    }
  }

  spawn(options: SmearSpawn): void {
    let item: SmearItem | null = null;
    for (let i = 0; i < this.capacity; i++) {
      const index = (this.cursor + i) % this.capacity;
      if (!this.items[index].active) {
        item = this.items[index];
        this.cursor = (index + 1) % this.capacity;
        break;
      }
    }
    if (!item) item = this.items[this.cursor];
    item.active = true;
    item.x = options.x;
    item.y = options.y;
    item.z = options.z;
    item.r = options.color.r;
    item.g = options.color.g;
    item.b = options.color.b;
    item.alpha = options.alpha ?? 0.72;
    item.angle = options.angle ?? 0;
    item.span = options.span ?? 1.4;
    item.thickness = options.thickness ?? 0.09;
    item.radius = Math.max(0.1, options.radius ?? 1);
    item.life = Math.max(0.04, options.life ?? 0.18);
    item.age = 0;
    item.seed = (this.cursor * 0.61) % 1;
  }

  update(dt: number): void {
    const centers = this.aCenter.array as Float32Array;
    const colors = this.aColor.array as Float32Array;
    const alphas = this.aAlpha.array as Float32Array;
    const angles = this.aAngle.array as Float32Array;
    const spans = this.aSpan.array as Float32Array;
    const thicknesses = this.aThickness.array as Float32Array;
    const radii = this.aRadius.array as Float32Array;
    const seeds = this.aSeed.array as Float32Array;
    let write = 0;

    for (const item of this.items) {
      if (!item.active) continue;
      item.age += dt;
      const progress = Math.min(1, item.age / item.life);
      if (progress >= 1) {
        item.active = false;
        continue;
      }
      const o3 = write * 3;
      centers[o3] = item.x;
      centers[o3 + 1] = item.y;
      centers[o3 + 2] = item.z;
      colors[o3] = item.r;
      colors[o3 + 1] = item.g;
      colors[o3 + 2] = item.b;
      alphas[write] = item.alpha * Math.pow(1 - progress, 1.5);
      angles[write] = item.angle + progress * 0.35;
      spans[write] = item.span;
      thicknesses[write] = item.thickness;
      // The shader's arc lives at 0.55 of the normalized quad; the plane is
      // half a unit across, so scale by ~3.6 to make item.radius the arc radius.
      radii[write] = item.radius * (3.5 + progress * 0.8);
      seeds[write] = item.seed;
      write++;
    }

    this.geometry.instanceCount = write;
    this.mesh.visible = write > 0;
    this.aCenter.needsUpdate = true;
    this.aColor.needsUpdate = true;
    this.aAlpha.needsUpdate = true;
    this.aAngle.needsUpdate = true;
    this.aSpan.needsUpdate = true;
    this.aThickness.needsUpdate = true;
    this.aRadius.needsUpdate = true;
    this.aSeed.needsUpdate = true;
  }

  clear(): void {
    for (const item of this.items) item.active = false;
    this.geometry.instanceCount = 0;
    this.mesh.visible = false;
  }

  dispose(): void {
    this.mesh.removeFromParent();
    this.geometry.dispose();
    this.material.dispose();
  }
}

/* ------------------------------------------------------------------ */
/* Ground impact decals                                                 */
/* ------------------------------------------------------------------ */

interface DecalItem {
  active: boolean;
  x: number;
  y: number;
  z: number;
  r: number;
  g: number;
  b: number;
  radius: number;
  life: number;
  age: number;
  alpha: number;
  seed: number;
}

export interface DecalSpawn {
  x: number;
  y: number;
  z: number;
  color: Color;
  radius?: number;
  life?: number;
  alpha?: number;
}

export class DecalLayer {
  readonly capacity: number;
  private readonly geometry = createQuadGeometry();
  private readonly material: ShaderMaterial;
  private readonly mesh: Mesh;
  private readonly items: DecalItem[] = [];
  private readonly aCenter: InstancedBufferAttribute;
  private readonly aColor: InstancedBufferAttribute;
  private readonly aAlpha: InstancedBufferAttribute;
  private readonly aRadius: InstancedBufferAttribute;
  private readonly aSeed: InstancedBufferAttribute;
  private cursor = 0;

  constructor(root: Group, capacity = 16) {
    this.capacity = capacity;
    this.aCenter = instancedAttribute(capacity, 3);
    this.aColor = instancedAttribute(capacity, 3);
    this.aAlpha = instancedAttribute(capacity, 1);
    this.aRadius = instancedAttribute(capacity, 1);
    this.aSeed = instancedAttribute(capacity, 1);
    this.geometry.setAttribute('aCenter', this.aCenter);
    this.geometry.setAttribute('aColor', this.aColor);
    this.geometry.setAttribute('aAlpha', this.aAlpha);
    this.geometry.setAttribute('aRadius', this.aRadius);
    this.geometry.setAttribute('aSeed', this.aSeed);

    this.material = new ShaderMaterial({
      vertexShader: DECAL_VERTEX,
      fragmentShader: DECAL_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: NormalBlending,
      side: DoubleSide,
      toneMapped: false,
      polygonOffset: true,
      polygonOffsetFactor: -2,
      polygonOffsetUnits: -2,
    });
    this.material.name = 'vfx-decal-material';
    this.mesh = new Mesh(this.geometry, this.material);
    this.mesh.name = 'vfx-impact-decals';
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 1;
    this.mesh.visible = false;
    root.add(this.mesh);

    for (let i = 0; i < capacity; i++) {
      this.items.push({
        active: false,
        x: 0,
        y: 0,
        z: 0,
        r: 1,
        g: 1,
        b: 1,
        radius: 1,
        life: 7,
        age: 0,
        alpha: 0.65,
        seed: 0,
      });
    }
  }

  spawn(options: DecalSpawn): void {
    let item: DecalItem | null = null;
    for (let i = 0; i < this.capacity; i++) {
      const index = (this.cursor + i) % this.capacity;
      if (!this.items[index].active) {
        item = this.items[index];
        this.cursor = (index + 1) % this.capacity;
        break;
      }
    }
    if (!item) item = this.items[this.cursor];
    item.active = true;
    item.x = options.x;
    item.y = options.y;
    item.z = options.z;
    item.r = options.color.r;
    item.g = options.color.g;
    item.b = options.color.b;
    item.radius = Math.max(0.2, options.radius ?? 1.2);
    item.life = Math.max(0.2, options.life ?? 7);
    item.age = 0;
    item.alpha = options.alpha ?? 0.65;
    item.seed = (this.cursor * 0.73 + (options.radius ?? 1.2) * 0.13) % 1;
  }

  update(dt: number): void {
    const centers = this.aCenter.array as Float32Array;
    const colors = this.aColor.array as Float32Array;
    const alphas = this.aAlpha.array as Float32Array;
    const radii = this.aRadius.array as Float32Array;
    const seeds = this.aSeed.array as Float32Array;
    let write = 0;

    for (const item of this.items) {
      if (!item.active) continue;
      item.age += dt;
      if (item.age >= item.life) {
        item.active = false;
        continue;
      }
      const fadeIn = Math.min(1, item.age / 0.09);
      const fadeOut = Math.min(1, (item.life - item.age) / 1.2);
      const grow = 0.82 + 0.18 * easeOutCubicLocal(Math.min(1, item.age / 0.2));
      const o3 = write * 3;
      centers[o3] = item.x;
      centers[o3 + 1] = item.y;
      centers[o3 + 2] = item.z;
      colors[o3] = item.r;
      colors[o3 + 1] = item.g;
      colors[o3 + 2] = item.b;
      alphas[write] = item.alpha * fadeIn * fadeOut;
      radii[write] = item.radius * grow;
      seeds[write] = item.seed;
      write++;
    }

    this.geometry.instanceCount = write;
    this.mesh.visible = write > 0;
    this.aCenter.needsUpdate = true;
    this.aColor.needsUpdate = true;
    this.aAlpha.needsUpdate = true;
    this.aRadius.needsUpdate = true;
    this.aSeed.needsUpdate = true;
  }

  clear(): void {
    for (const item of this.items) item.active = false;
    this.geometry.instanceCount = 0;
    this.mesh.visible = false;
  }

  dispose(): void {
    this.mesh.removeFromParent();
    this.geometry.dispose();
    this.material.dispose();
  }
}
