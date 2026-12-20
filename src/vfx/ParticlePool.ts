import {
  Mesh,
  ShaderMaterial,
  type Blending,
  type Group,
  type InstancedBufferAttribute,
} from 'three';
import { PARTICLE_VERTEX } from './shaders';
import { createQuadGeometry, instancedAttribute } from './common';

export interface ParticleSpawn {
  x: number;
  y: number;
  z: number;
  vx?: number;
  vy?: number;
  vz?: number;
  life: number;
  gravity?: number;
  drag?: number;
  sizeX?: number;
  sizeY?: number;
  grow?: number;
  angle?: number;
  spin?: number;
  r?: number;
  g?: number;
  b?: number;
  fadeIn?: number;
  fadePower?: number;
  seed?: number;
}

interface Particle {
  alive: boolean;
  x: number;
  y: number;
  z: number;
  vx: number;
  vy: number;
  vz: number;
  gravity: number;
  drag: number;
  age: number;
  life: number;
  sizeX: number;
  sizeY: number;
  grow: number;
  angle: number;
  spin: number;
  r: number;
  g: number;
  b: number;
  fadeIn: number;
  fadePower: number;
  seed: number;
}

/**
 * One instanced quad pool. Two pools (additive sparks/embers and normal-blend
 * ink smoke) cover every particle in the game with two draw calls.
 *
 * Instances are written into compact attribute arrays every render frame; dead
 * particles never reach the GPU. Capacity is fixed at construction and quality
 * changes only alter the active budget, so `setQuality` never reallocates GL
 * buffers or leaks materials.
 */
export class ParticlePool {
  readonly mesh: Mesh;
  readonly capacity: number;

  private readonly geometry = createQuadGeometry();
  private readonly material: ShaderMaterial;
  private readonly particles: Particle[] = [];
  private readonly aCenter: InstancedBufferAttribute;
  private readonly aSize: InstancedBufferAttribute;
  private readonly aColor: InstancedBufferAttribute;
  private readonly aAlpha: InstancedBufferAttribute;
  private readonly aAngle: InstancedBufferAttribute;
  private readonly aSeed: InstancedBufferAttribute;
  private cursor = 0;
  private live = 0;
  private budget: number;

  constructor(
    root: Group,
    capacity: number,
    fragmentShader: string,
    blending: Blending,
    renderOrder: number,
    name: string,
  ) {
    this.capacity = capacity;
    this.budget = capacity;
    this.aCenter = instancedAttribute(capacity, 3);
    this.aSize = instancedAttribute(capacity, 2);
    this.aColor = instancedAttribute(capacity, 3);
    this.aAlpha = instancedAttribute(capacity, 1);
    this.aAngle = instancedAttribute(capacity, 1);
    this.aSeed = instancedAttribute(capacity, 1);

    this.geometry.setAttribute('aCenter', this.aCenter);
    this.geometry.setAttribute('aSize', this.aSize);
    this.geometry.setAttribute('aColor', this.aColor);
    this.geometry.setAttribute('aAlpha', this.aAlpha);
    this.geometry.setAttribute('aAngle', this.aAngle);
    this.geometry.setAttribute('aSeed', this.aSeed);

    this.material = new ShaderMaterial({
      uniforms: {
        uOpacity: { value: 1 },
      },
      vertexShader: PARTICLE_VERTEX,
      fragmentShader,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending,
      toneMapped: false,
    });
    this.material.name = `${name}-material`;

    this.mesh = new Mesh(this.geometry, this.material);
    this.mesh.name = name;
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = renderOrder;
    this.mesh.visible = false;
    root.add(this.mesh);

    for (let i = 0; i < capacity; i++) {
      this.particles.push({
        alive: false,
        x: 0,
        y: 0,
        z: 0,
        vx: 0,
        vy: 0,
        vz: 0,
        gravity: 0,
        drag: 0,
        age: 0,
        life: 0,
        sizeX: 0,
        sizeY: 0,
        grow: 0,
        angle: 0,
        spin: 0,
        r: 1,
        g: 1,
        b: 1,
        fadeIn: 0,
        fadePower: 1,
        seed: 0,
      });
    }
  }

  get active(): number {
    return this.live;
  }

  setBudget(activeBudget: number): void {
    this.budget = Math.max(0, Math.min(this.capacity, Math.round(activeBudget)));
    if (this.live <= this.budget) return;
    // Trim from the end of the pool. Older particles are less important than a
    // stable frame budget when the player switches to mobile quality mid-fight.
    for (let i = this.capacity - 1; i >= 0 && this.live > this.budget; i--) {
      const particle = this.particles[i];
      if (!particle.alive) continue;
      particle.alive = false;
      this.live--;
    }
  }

  spawn(options: ParticleSpawn): boolean {
    if (this.live >= this.budget) return false;
    let particle: Particle | null = null;
    for (let tries = 0; tries < this.capacity; tries++) {
      const index = this.cursor;
      this.cursor = (this.cursor + 1) % this.capacity;
      const candidate = this.particles[index];
      if (!candidate.alive) {
        particle = candidate;
        break;
      }
    }
    if (!particle) return false;

    particle.alive = true;
    particle.x = options.x;
    particle.y = options.y;
    particle.z = options.z;
    particle.vx = options.vx ?? 0;
    particle.vy = options.vy ?? 0;
    particle.vz = options.vz ?? 0;
    particle.gravity = options.gravity ?? 0;
    particle.drag = options.drag ?? 0;
    particle.age = 0;
    particle.life = Math.max(0.02, options.life);
    particle.sizeX = options.sizeX ?? 0.05;
    particle.sizeY = options.sizeY ?? 0.05;
    particle.grow = options.grow ?? 0;
    particle.angle = options.angle ?? 0;
    particle.spin = options.spin ?? 0;
    particle.r = options.r ?? 1;
    particle.g = options.g ?? 1;
    particle.b = options.b ?? 1;
    particle.fadeIn = options.fadeIn ?? 0;
    particle.fadePower = options.fadePower ?? 1;
    particle.seed = options.seed ?? 0;
    this.live++;
    return true;
  }

  update(dt: number): void {
    if (this.live <= 0) {
      if (this.mesh.visible) {
        this.mesh.visible = false;
        this.geometry.instanceCount = 0;
      }
      return;
    }

    const center = this.aCenter.array as Float32Array;
    const size = this.aSize.array as Float32Array;
    const color = this.aColor.array as Float32Array;
    const alpha = this.aAlpha.array as Float32Array;
    const angle = this.aAngle.array as Float32Array;
    const seed = this.aSeed.array as Float32Array;

    let write = 0;
    for (let i = 0; i < this.capacity; i++) {
      const particle = this.particles[i];
      if (!particle.alive) continue;

      particle.age += dt;
      if (particle.age >= particle.life) {
        particle.alive = false;
        this.live = Math.max(0, this.live - 1);
        continue;
      }

      particle.vy += particle.gravity * dt;
      if (particle.drag > 0) {
        const drag = Math.exp(-particle.drag * dt);
        particle.vx *= drag;
        particle.vy *= drag;
        particle.vz *= drag;
      }
      particle.x += particle.vx * dt;
      particle.y += particle.vy * dt;
      particle.z += particle.vz * dt;
      if (particle.grow !== 0) {
        particle.sizeX += particle.grow * dt;
        particle.sizeY += particle.grow * dt;
      }
      if (particle.spin !== 0) particle.angle += particle.spin * dt;

      const t = particle.age / particle.life;
      let fade = Math.pow(1 - t, particle.fadePower);
      if (particle.fadeIn > 0) fade *= Math.min(1, particle.age / particle.fadeIn);

      const o3 = write * 3;
      const o2 = write * 2;
      center[o3] = particle.x;
      center[o3 + 1] = particle.y;
      center[o3 + 2] = particle.z;
      size[o2] = particle.sizeX;
      size[o2 + 1] = particle.sizeY;
      color[o3] = particle.r;
      color[o3 + 1] = particle.g;
      color[o3 + 2] = particle.b;
      alpha[write] = Math.max(0, fade);
      angle[write] = particle.angle;
      seed[write] = particle.seed;
      write++;
    }

    this.geometry.instanceCount = write;
    this.mesh.visible = write > 0;
    this.aCenter.needsUpdate = true;
    this.aSize.needsUpdate = true;
    this.aColor.needsUpdate = true;
    this.aAlpha.needsUpdate = true;
    this.aAngle.needsUpdate = true;
    this.aSeed.needsUpdate = true;
  }

  /** Kill every live particle without reallocating buffers. */
  clear(): void {
    for (const particle of this.particles) particle.alive = false;
    this.live = 0;
    this.geometry.instanceCount = 0;
    this.mesh.visible = false;
  }

  dispose(): void {
    this.mesh.removeFromParent();
    this.geometry.dispose();
    this.material.dispose();
  }
}
