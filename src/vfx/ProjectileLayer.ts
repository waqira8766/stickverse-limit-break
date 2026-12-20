import {
  AdditiveBlending,
  Color,
  DoubleSide,
  Group,
  Mesh,
  NormalBlending,
  PlaneGeometry,
  ShaderMaterial,
} from 'three';
import type { Projectile, SpaceZone } from '../abilities/types';
import { PROJECTILE_FRAGMENT, QUAD_VERTEX, ZONE_FRAGMENT } from './shaders';
import { vfxColor } from './common';

interface ProjectileVisual {
  id: number;
  active: boolean;
  mode: number;
  mesh: Mesh;
  material: ShaderMaterial;
}

/**
 * Projectile visuals mirror Battle.projectiles. Each projectile is one
 * procedural quad: a solar spear or a void orb with a held seam. No trail
 * geometry is allocated; the tail is drawn in the fragment shader.
 */
export class ProjectileLayer {
  readonly capacity: number;
  private readonly geometry = new PlaneGeometry(1, 1);
  private readonly slots: ProjectileVisual[] = [];
  private readonly root: Group;
  // Reused across sync calls: allocating a Set per frame churns the GC.
  private readonly seen = new Set<number>();

  constructor(root: Group, capacity = 8) {
    this.root = root;
    this.capacity = capacity;
    this.geometry.name = 'vfx-projectile-quad';
  }

  sync(projectiles: readonly Projectile[], time: number): void {
    const seen = this.seen;
    seen.clear();
    for (const projectile of projectiles) {
      if (projectile.consumed) continue;
      seen.add(projectile.id);
      const mode = projectile.kind === 'solar_lance' ? 0 : 1;
      let visual = this.slots.find((slot) => slot.active && slot.id === projectile.id) ?? null;
      if (!visual) {
        visual = this.acquire(mode);
        if (!visual) continue;
        visual.id = projectile.id;
        visual.active = true;
        visual.mesh.visible = true;
      }
      if (visual.mode !== mode) {
        this.attachMaterial(visual, mode);
      }

      const material = visual.material;
      // vfxColor validates the string; an unvalidated Color.set would spam the
      // console every frame for a malformed mod colour.
      (material.uniforms.uColor.value as Color).copy(vfxColor(projectile.color, '#ffd34d'));
      material.uniforms.uTime.value = time;
      const ratio = projectile.life / Math.max(1, projectile.maxLife);
      material.uniforms.uAlpha.value = Math.min(1, Math.max(0.08, ratio * 9));

      const radius = Math.max(0.12, projectile.radius);
      if (mode === 0) {
        visual.mesh.scale.set(radius * 5.2, radius * 1.75, 1);
      } else if (projectile.kind === 'void_shard') {
        visual.mesh.scale.set(radius * 1.9, radius * 1.9, 1);
      } else {
        visual.mesh.scale.set(radius * 2.45, radius * 2.45, 1);
      }
      visual.mesh.position.set(projectile.x, projectile.y, projectile.z);
      if (Math.abs(projectile.vx) + Math.abs(projectile.vy) > 0.001) {
        visual.mesh.rotation.z = Math.atan2(projectile.vy, projectile.vx);
      } else {
        visual.mesh.rotation.z = 0;
      }
    }

    for (const visual of this.slots) {
      if (!visual.active) continue;
      if (seen.has(visual.id)) continue;
      visual.active = false;
      visual.mesh.visible = false;
    }
  }

  private acquire(mode: number): ProjectileVisual | null {
    const free = this.slots.find((slot) => !slot.active);
    if (free) return free;
    if (this.slots.length >= this.capacity) return null;
    const material = this.makeMaterial(mode);
    const mesh = new Mesh(this.geometry, material);
    mesh.name = `vfx-projectile-${this.slots.length}`;
    mesh.frustumCulled = false;
    mesh.renderOrder = 9;
    mesh.visible = false;
    this.root.add(mesh);
    const visual: ProjectileVisual = { id: -1, active: false, mode, mesh, material };
    this.slots.push(visual);
    return visual;
  }

  private attachMaterial(visual: ProjectileVisual, mode: number): void {
    visual.material.dispose();
    visual.material = this.makeMaterial(mode);
    visual.mesh.material = visual.material;
    visual.mode = mode;
  }

  private makeMaterial(mode: number): ShaderMaterial {
    const material = new ShaderMaterial({
      uniforms: {
        uColor: { value: new Color('#ffd34d') },
        uTime: { value: 0 },
        uAlpha: { value: 1 },
        uMode: { value: mode },
      },
      vertexShader: QUAD_VERTEX,
      fragmentShader: PROJECTILE_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: mode === 0 ? AdditiveBlending : NormalBlending,
      side: DoubleSide,
      toneMapped: false,
    });
    material.name = mode === 0 ? 'vfx-projectile-solar' : 'vfx-projectile-void';
    return material;
  }

  clear(): void {
    for (const visual of this.slots) {
      visual.active = false;
      visual.mesh.visible = false;
    }
  }

  dispose(): void {
    for (const visual of this.slots) {
      visual.mesh.removeFromParent();
      visual.material.dispose();
    }
    this.slots.length = 0;
    this.geometry.dispose();
  }
}

interface ZoneVisual {
  id: number;
  active: boolean;
  mesh: Mesh;
  material: ShaderMaterial;
}

/**
 * Collapsed-space zones: one dark ground plane with a procedural ring and
 * spiral. The shader also draws the rising distortion around the rim.
 */
export class ZoneLayer {
  readonly capacity: number;
  private readonly geometry = new PlaneGeometry(1, 1);
  private readonly slots: ZoneVisual[] = [];
  private readonly root: Group;
  // Reused across sync calls to avoid a per-frame allocation.
  private readonly seen = new Set<number>();

  constructor(root: Group, capacity = 4) {
    this.root = root;
    this.capacity = capacity;
    this.geometry.name = 'vfx-zone-quad';
  }

  sync(zones: readonly SpaceZone[], time: number): void {
    const seen = this.seen;
    seen.clear();
    for (const zone of zones) {
      seen.add(zone.id);
      let visual = this.slots.find((slot) => slot.active && slot.id === zone.id) ?? null;
      if (!visual) {
        visual = this.acquire();
        if (!visual) continue;
        visual.id = zone.id;
        visual.active = true;
        visual.mesh.visible = true;
      }
      const material = visual.material;
      (material.uniforms.uColor.value as Color).copy(vfxColor(zone.color, '#a99cff'));
      material.uniforms.uTime.value = time;
      material.uniforms.uProgress.value = Math.min(1, zone.age / Math.max(1, zone.delay));
      const fade = zone.exploded ? 0.5 : Math.min(1, 0.35 + zone.age / 5);
      material.uniforms.uAlpha.value = fade;
      visual.mesh.position.set(zone.x, zone.y + 0.03, zone.z);
      visual.mesh.scale.setScalar(zone.radius * 2.25);
    }

    for (const visual of this.slots) {
      if (!visual.active) continue;
      if (seen.has(visual.id)) continue;
      visual.active = false;
      visual.mesh.visible = false;
    }
  }

  private acquire(): ZoneVisual | null {
    const free = this.slots.find((slot) => !slot.active);
    if (free) return free;
    if (this.slots.length >= this.capacity) return null;
    const material = new ShaderMaterial({
      uniforms: {
        uColor: { value: new Color('#a99cff') },
        uTime: { value: 0 },
        uAlpha: { value: 1 },
        uProgress: { value: 0 },
      },
      vertexShader: QUAD_VERTEX,
      fragmentShader: ZONE_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: NormalBlending,
      side: DoubleSide,
      toneMapped: false,
    });
    material.name = 'vfx-void-zone';
    const mesh = new Mesh(this.geometry, material);
    mesh.name = `vfx-zone-${this.slots.length}`;
    mesh.rotation.x = -Math.PI / 2;
    mesh.frustumCulled = false;
    mesh.renderOrder = 2;
    mesh.visible = false;
    this.root.add(mesh);
    const visual: ZoneVisual = { id: -1, active: false, mesh, material };
    this.slots.push(visual);
    return visual;
  }

  clear(): void {
    for (const visual of this.slots) {
      visual.active = false;
      visual.mesh.visible = false;
    }
  }

  dispose(): void {
    for (const visual of this.slots) {
      visual.mesh.removeFromParent();
      visual.material.dispose();
    }
    this.slots.length = 0;
    this.geometry.dispose();
  }
}
