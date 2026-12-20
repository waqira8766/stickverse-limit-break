import {
  BufferAttribute,
  BufferGeometry,
  Color,
  DoubleSide,
  DynamicDrawUsage,
  Group,
  Mesh,
  NormalBlending,
  ShaderMaterial,
} from 'three';
import { RIBBON_FRAGMENT, RIBBON_VERTEX } from './shaders';
import { clampNumber } from './common';

interface RibbonPoint {
  x: number;
  y: number;
  z: number;
  life: number;
  maxLife: number;
}

/**
 * One world-space ribbon per hand/foot. Points are sampled from rig bones while
 * the limb is driving an attack or dash; the strip is rebuilt on the CPU into a
 * fixed dynamic buffer, so no geometry is created during a match.
 */
export class RibbonTrail {
  readonly mesh: Mesh;

  private readonly geometry = new BufferGeometry();
  private readonly material: ShaderMaterial;
  private readonly positions: Float32Array;
  private readonly uvs: Float32Array;
  private readonly alphas: Float32Array;
  private readonly points: RibbonPoint[] = [];
  private readonly freePoints: RibbonPoint[] = [];
  private readonly maxPoints: number;
  private width: number;
  private sampleTimer = 0;
  private visiblePoints = 0;

  constructor(root: Group, name: string, maxPoints = 14, width = 0.14, color = '#ffffff') {
    this.maxPoints = Math.max(4, Math.round(maxPoints));
    this.width = width;
    const vertexCount = this.maxPoints * 2;
    this.positions = new Float32Array(vertexCount * 3);
    this.uvs = new Float32Array(vertexCount * 2);
    this.alphas = new Float32Array(vertexCount);

    const indices: number[] = [];
    for (let i = 0; i < this.maxPoints - 1; i++) {
      const a = i * 2;
      indices.push(a, a + 1, a + 2, a + 2, a + 1, a + 3);
    }

    const positionAttribute = new BufferAttribute(this.positions, 3);
    positionAttribute.setUsage(DynamicDrawUsage);
    const alphaAttribute = new BufferAttribute(this.alphas, 1);
    alphaAttribute.setUsage(DynamicDrawUsage);
    this.geometry.setAttribute('position', positionAttribute);
    this.geometry.setAttribute('uv', new BufferAttribute(this.uvs, 2));
    this.geometry.setAttribute('aAlpha', alphaAttribute);
    this.geometry.setIndex(indices);
    this.geometry.setDrawRange(0, 0);

    this.material = new ShaderMaterial({
      uniforms: {
        uColor: { value: new Color(color) },
        uOpacity: { value: 0.6 },
      },
      vertexShader: RIBBON_VERTEX,
      fragmentShader: RIBBON_FRAGMENT,
      transparent: true,
      depthWrite: false,
      depthTest: true,
      blending: NormalBlending,
      side: DoubleSide,
      toneMapped: false,
    });
    this.material.name = `${name}-material`;

    this.mesh = new Mesh(this.geometry, this.material);
    this.mesh.name = name;
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 6;
    this.mesh.visible = false;
    root.add(this.mesh);

    for (let i = 0; i < this.maxPoints; i++) {
      this.freePoints.push({ x: 0, y: 0, z: 0, life: 0, maxLife: 1 });
    }
  }

  setColor(color: Color): void {
    (this.material.uniforms.uColor.value as Color).copy(color);
  }

  setWidth(width: number): void {
    this.width = width;
  }

  clear(): void {
    while (this.points.length > 0) {
      const point = this.points.pop();
      if (point) this.freePoints.push(point);
    }
    this.sampleTimer = 0;
    this.visiblePoints = 0;
    this.mesh.visible = false;
    this.geometry.setDrawRange(0, 0);
  }

  update(
    dt: number,
    active: boolean,
    x: number,
    y: number,
    z: number,
    strength: number,
  ): void {
    const scale = clampNumber(strength, 0, 1.4);
    for (const point of this.points) point.life -= dt;
    while (this.points.length > 0 && this.points[0].life <= 0) {
      const expired = this.points.shift();
      if (expired) this.freePoints.push(expired);
    }

    if (active && scale > 0.02) {
      // Hitstop freezes the rig for several frames. Do not stack identical
      // samples into a solid vertical bar; let the existing trail age out.
      const last = this.points[this.points.length - 1];
      const moved = !last
        || (x - last.x) * (x - last.x) + (y - last.y) * (y - last.y) + (z - last.z) * (z - last.z) > 0.000016;
      if (moved) {
        this.sampleTimer += dt;
        const interval = 0.018;
        if (this.sampleTimer >= interval) {
          this.sampleTimer = Math.min(this.sampleTimer - interval, interval);
          this.sample(x, y, z, scale);
        }
      } else {
        this.sampleTimer = 0;
      }
    } else {
      this.sampleTimer = 0;
    }

    this.build(scale);
  }

  private sample(x: number, y: number, z: number, strength: number): void {
    let point = this.freePoints.pop();
    if (!point) {
      const oldest = this.points.shift();
      if (!oldest) return;
      point = oldest;
    }
    point.x = x;
    point.y = y;
    point.z = z;
    point.maxLife = 0.14 + 0.08 * strength;
    point.life = point.maxLife;
    this.points.push(point);
    if (this.points.length > this.maxPoints) {
      const overflow = this.points.shift();
      if (overflow) this.freePoints.push(overflow);
    }
  }

  private build(strength: number): void {
    const count = this.points.length;
    this.visiblePoints = count;
    if (count < 2) {
      this.mesh.visible = false;
      this.geometry.setDrawRange(0, 0);
      return;
    }

    const positions = this.positions;
    const uvs = this.uvs;
    const alphas = this.alphas;
    for (let i = 0; i < count; i++) {
      const point = this.points[i];
      const prev = this.points[Math.max(0, i - 1)];
      const next = this.points[Math.min(count - 1, i + 1)];
      let dx = next.x - prev.x;
      let dy = next.y - prev.y;
      const length = Math.hypot(dx, dy);
      if (length < 0.0001) {
        dx = 0;
        dy = 1;
      } else {
        dx /= length;
        dy /= length;
      }
      const sideX = -dy;
      const sideY = dx;
      const t = i / (count - 1);
      const width = this.width * (0.18 + 0.82 * t) * (0.55 + 0.45 * strength);
      const lifeRatio = clampNumber(point.life / Math.max(0.001, point.maxLife), 0, 1);
      const alpha = lifeRatio * (0.12 + 0.88 * t) * clampNumber(strength, 0, 1.4);

      const v = i * 2;
      const p = v * 3;
      positions[p] = point.x + sideX * width;
      positions[p + 1] = point.y + sideY * width;
      positions[p + 2] = point.z;
      positions[p + 3] = point.x - sideX * width;
      positions[p + 4] = point.y - sideY * width;
      positions[p + 5] = point.z;

      const u = v * 2;
      uvs[u] = 0;
      uvs[u + 1] = t;
      uvs[u + 2] = 1;
      uvs[u + 3] = t;

      alphas[v] = alpha;
      alphas[v + 1] = alpha;
    }

    (this.geometry.getAttribute('position') as BufferAttribute).needsUpdate = true;
    (this.geometry.getAttribute('aAlpha') as BufferAttribute).needsUpdate = true;
    this.geometry.setDrawRange(0, (count - 1) * 6);
    this.mesh.visible = true;
  }

  dispose(): void {
    this.mesh.removeFromParent();
    this.geometry.dispose();
    this.material.dispose();
  }
}
