import {
  BufferAttribute,
  BufferGeometry,
  CanvasTexture,
  type ColorRepresentation,
  DynamicDrawUsage,
  Euler,
  IcosahedronGeometry,
  type Material,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  type MeshBasicMaterialParameters,
  MeshStandardMaterial,
  type MeshStandardMaterialParameters,
  type Object3D,
  Points,
  type PointsMaterial,
  Quaternion,
  Shape,
  ShapeGeometry,
  SRGBColorSpace,
  type Texture,
  Vector3,
} from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';

/**
 * Owns every material and texture a single theme creates. Materials and
 * textures are shared by key so a theme rarely needs more than a handful of
 * shader programs, and disposal is a single call.
 */
export class ThemeResources {
  private readonly materials = new Map<string, Material>();
  private readonly textures = new Map<string, Texture>();

  material<T extends Material>(key: string, create: () => T): T {
    const existing = this.materials.get(key);
    if (existing) return existing as T;
    const material = create();
    this.materials.set(key, material);
    return material;
  }

  basic(key: string, color: ColorRepresentation, parameters: MeshBasicMaterialParameters = {}): MeshBasicMaterial {
    return this.material(key, () => new MeshBasicMaterial({ color, ...parameters }));
  }

  standard(key: string, color: ColorRepresentation, parameters: MeshStandardMaterialParameters = {}): MeshStandardMaterial {
    return this.material(key, () => new MeshStandardMaterial({ color, ...parameters }));
  }

  texture<T extends Texture>(key: string, create: () => T): T {
    const existing = this.textures.get(key);
    if (existing) return existing as T;
    const texture = create();
    this.textures.set(key, texture);
    return texture;
  }

  canvasTexture(
    key: string,
    width: number,
    height: number,
    draw: (context: CanvasRenderingContext2D, canvas: HTMLCanvasElement) => void,
  ): CanvasTexture {
    return this.texture(key, () => {
      const canvas = document.createElement('canvas');
      canvas.width = width;
      canvas.height = height;
      const context = canvas.getContext('2d');
      if (!context) throw new Error(`[ArenaTheme] Canvas 2D unavailable while creating "${key}"`);
      draw(context, canvas);
      const texture = new CanvasTexture(canvas);
      texture.colorSpace = SRGBColorSpace;
      texture.anisotropy = 4;
      texture.needsUpdate = true;
      return texture;
    });
  }

  dispose(): void {
    for (const material of this.materials.values()) material.dispose();
    for (const texture of this.textures.values()) texture.dispose();
    this.materials.clear();
    this.textures.clear();
  }
}

export type Vec3Tuple = readonly [number, number, number];

export interface BatchPart {
  /** Ownership transfers to the batch; create a fresh geometry per part. */
  geometry: BufferGeometry;
  material: Material;
  position?: Vec3Tuple;
  rotation?: Vec3Tuple;
  scale?: number | Vec3Tuple;
}

export interface StaticBatchResult {
  readonly meshes: readonly Mesh[];
  readonly byMaterial: ReadonlyMap<Material, Mesh>;
}

const _position = new Vector3();
const _quaternion = new Quaternion();
const _scale = new Vector3();
const _euler = new Euler();
const _matrix = new Matrix4();

function applyTransform(
  geometry: BufferGeometry,
  position?: Vec3Tuple,
  rotation?: Vec3Tuple,
  scale?: number | Vec3Tuple,
): void {
  if (!position && !rotation && scale === undefined) return;
  _position.set(position?.[0] ?? 0, position?.[1] ?? 0, position?.[2] ?? 0);
  if (rotation) _quaternion.setFromEuler(_euler.set(rotation[0], rotation[1], rotation[2]));
  else _quaternion.identity();
  if (typeof scale === 'number') _scale.setScalar(scale);
  else if (scale) _scale.set(scale[0], scale[1], scale[2]);
  else _scale.set(1, 1, 1);
  geometry.applyMatrix4(_matrix.compose(_position, _quaternion, _scale));
}

/** Normalizes attribute layouts so indexed and non-indexed primitives merge. */
function prepareGeometry(source: BufferGeometry): BufferGeometry {
  let geometry = source;
  if (geometry.index) {
    const nonIndexed = geometry.toNonIndexed();
    geometry.dispose();
    geometry = nonIndexed;
  }
  for (const name of Object.keys(geometry.attributes)) {
    if (name !== 'position' && name !== 'normal' && name !== 'uv') geometry.deleteAttribute(name);
  }
  if (!geometry.getAttribute('normal')) geometry.computeVertexNormals();
  if (!geometry.getAttribute('uv')) {
    const count = geometry.getAttribute('position').count;
    geometry.setAttribute('uv', new BufferAttribute(new Float32Array(count * 2), 2));
  }
  return geometry;
}

/**
 * Merges static pieces by material, one draw call per material. Source
 * geometries are disposed after merging.
 */
export function addStaticBatch(parent: Object3D, parts: readonly BatchPart[]): StaticBatchResult {
  const buckets = new Map<Material, BufferGeometry[]>();
  for (const part of parts) {
    const geometry = prepareGeometry(part.geometry);
    applyTransform(geometry, part.position, part.rotation, part.scale);
    const bucket = buckets.get(part.material);
    if (bucket) bucket.push(geometry);
    else buckets.set(part.material, [geometry]);
  }

  const meshes: Mesh[] = [];
  const byMaterial = new Map<Material, Mesh>();
  for (const [material, geometries] of buckets) {
    let merged: BufferGeometry | null = null;
    if (geometries.length === 1) {
      merged = geometries[0];
    } else {
      merged = mergeGeometries(geometries, false);
      if (merged) for (const geometry of geometries) geometry.dispose();
    }
    if (!merged) {
      // Defensive fallback: keep the parts as individual draw calls rather
      // than losing the set dressing entirely.
      for (const geometry of geometries) {
        const mesh = new Mesh(geometry, material);
        mesh.frustumCulled = false;
        mesh.castShadow = false;
        mesh.receiveShadow = false;
        parent.add(mesh);
        meshes.push(mesh);
      }
      continue;
    }
    const mesh = new Mesh(merged, material);
    mesh.frustumCulled = false;
    mesh.castShadow = false;
    mesh.receiveShadow = false;
    parent.add(mesh);
    meshes.push(mesh);
    byMaterial.set(material, mesh);
  }
  return { meshes, byMaterial };
}

/** Disposes geometries beneath a theme root. Materials/textures are owned by ThemeResources. */
export function disposeRenderables(root: Object3D): void {
  root.traverse((object) => {
    const renderable = object as unknown as { geometry?: { dispose(): void } };
    renderable.geometry?.dispose();
  });
}

/** Soft radial sprite used for energy clouds, bulb glows and particle points. */
export function softDotTexture(resources: ThemeResources, key = 'soft-dot'): CanvasTexture {
  return resources.canvasTexture(key, 128, 128, (context) => {
    const gradient = context.createRadialGradient(64, 64, 0, 64, 64, 64);
    gradient.addColorStop(0, 'rgba(255,255,255,1)');
    gradient.addColorStop(0.35, 'rgba(255,255,255,0.75)');
    gradient.addColorStop(0.7, 'rgba(255,255,255,0.16)');
    gradient.addColorStop(1, 'rgba(255,255,255,0)');
    context.fillStyle = gradient;
    context.fillRect(0, 0, 128, 128);
  });
}

/** Pale moon disc with a soft halo and a few deterministic craters. */
export function moonTexture(resources: ThemeResources, key = 'moon'): CanvasTexture {
  return resources.canvasTexture(key, 256, 256, (context) => {
    context.clearRect(0, 0, 256, 256);
    const halo = context.createRadialGradient(128, 128, 34, 128, 128, 126);
    halo.addColorStop(0, 'rgba(210,230,255,0.55)');
    halo.addColorStop(0.45, 'rgba(180,210,255,0.14)');
    halo.addColorStop(1, 'rgba(180,210,255,0)');
    context.fillStyle = halo;
    context.fillRect(0, 0, 256, 256);

    const disc = context.createRadialGradient(112, 112, 8, 128, 128, 62);
    disc.addColorStop(0, 'rgba(255,255,255,1)');
    disc.addColorStop(0.75, 'rgba(226,238,255,0.98)');
    disc.addColorStop(1, 'rgba(196,216,246,0.9)');
    context.fillStyle = disc;
    context.beginPath();
    context.arc(128, 128, 60, 0, Math.PI * 2);
    context.fill();

    context.fillStyle = 'rgba(170,192,222,0.28)';
    const craters: readonly [number, number, number][] = [
      [105, 110, 9],
      [145, 100, 6],
      [132, 150, 12],
      [160, 138, 5],
      [94, 142, 5],
    ];
    for (const [x, y, radius] of craters) {
      context.beginPath();
      context.arc(x, y, radius, 0, Math.PI * 2);
      context.fill();
    }
  });
}

function traceStar(
  context: CanvasRenderingContext2D,
  cx: number,
  cy: number,
  outer: number,
  inner: number,
  points: number,
): void {
  context.beginPath();
  for (let i = 0; i < points * 2; i++) {
    const angle = (i / (points * 2)) * Math.PI * 2 - Math.PI / 2;
    const radius = i % 2 === 0 ? outer : inner;
    const x = cx + Math.cos(angle) * radius;
    const y = cy + Math.sin(angle) * radius;
    if (i === 0) context.moveTo(x, y);
    else context.lineTo(x, y);
  }
  context.closePath();
}

/** Ink-dot manga panel used as floating set dressing. */
export function halftonePanelTexture(resources: ThemeResources, key = 'halftone-panel'): CanvasTexture {
  return resources.canvasTexture(key, 256, 256, (context) => {
    const size = 256;
    context.clearRect(0, 0, size, size);
    context.beginPath();
    context.roundRect(6, 6, size - 12, size - 12, 18);
    context.fillStyle = '#f6ecd8';
    context.fill();

    context.save();
    context.clip();
    for (let y = 20; y < size - 10; y += 13) {
      for (let x = 18; x < size - 10; x += 13) {
        const towardDense = Math.max(0, 1 - Math.hypot(x - 40, y - 220) / 240);
        context.beginPath();
        context.arc(x, y, 1.1 + towardDense * 5.2, 0, Math.PI * 2);
        context.fillStyle = '#241c30';
        context.fill();
      }
    }
    // Clear diagonal gutter keeps the dots reading as a print pattern instead
    // of a flat halftone texture.
    context.globalCompositeOperation = 'destination-out';
    context.strokeStyle = '#000000';
    context.lineWidth = 14;
    context.beginPath();
    context.moveTo(18, 222);
    context.lineTo(232, 32);
    context.stroke();
    context.globalCompositeOperation = 'source-over';
    context.restore();

    context.strokeStyle = '#171222';
    context.lineWidth = 12;
    context.beginPath();
    context.roundRect(6, 6, size - 12, size - 12, 18);
    context.stroke();

    context.fillStyle = '#171222';
    traceStar(context, 184, 64, 28, 12, 5);
    context.fill();
  });
}

/** Black/white split banner with a tattered hem. */
export function splitBannerTexture(resources: ThemeResources, key = 'split-banner'): CanvasTexture {
  return resources.canvasTexture(key, 128, 256, (context) => {
    context.clearRect(0, 0, 128, 256);
    context.beginPath();
    context.moveTo(8, 4);
    context.lineTo(120, 4);
    context.lineTo(120, 238);
    context.lineTo(104, 226);
    context.lineTo(92, 246);
    context.lineTo(76, 228);
    context.lineTo(60, 248);
    context.lineTo(44, 226);
    context.lineTo(28, 242);
    context.lineTo(16, 228);
    context.lineTo(8, 238);
    context.closePath();
    context.fillStyle = '#e9e6dd';
    context.fill();

    context.save();
    context.clip();
    context.fillStyle = '#141821';
    context.fillRect(0, 0, 128, 116);
    context.fillStyle = 'rgba(210,208,198,0.35)';
    context.fillRect(0, 114, 128, 3);

    context.save();
    context.translate(64, 124);
    context.rotate(Math.PI / 4);
    context.fillStyle = '#e9e6dd';
    context.fillRect(-18, -18, 36, 36);
    context.strokeStyle = '#141821';
    context.lineWidth = 5;
    context.strokeRect(-18, -18, 36, 36);
    context.restore();

    context.strokeStyle = 'rgba(20,24,33,0.5)';
    context.lineWidth = 2;
    context.strokeRect(10, 6, 108, 228);
    context.restore();
  });
}

/** Pale vertical water sheet with a soft alpha falloff at the sides. */
export function waterfallTexture(resources: ThemeResources, key = 'waterfall'): CanvasTexture {
  return resources.canvasTexture(key, 128, 256, (context) => {
    context.clearRect(0, 0, 128, 256);
    const gradient = context.createLinearGradient(0, 0, 0, 256);
    gradient.addColorStop(0, 'rgba(225,246,255,0.95)');
    gradient.addColorStop(0.55, 'rgba(170,218,233,0.7)');
    gradient.addColorStop(1, 'rgba(150,206,222,0.12)');
    context.fillStyle = gradient;
    context.fillRect(0, 0, 128, 256);

    for (let i = 0; i < 22; i++) {
      const x = 10 + ((i * 37) % 108);
      const width = 1 + (i % 3);
      context.fillStyle = `rgba(255,255,255,${0.08 + (i % 4) * 0.05})`;
      context.fillRect(x, 6 + ((i * 53) % 30), width, 190 + ((i * 29) % 60));
    }

    const fade = context.createLinearGradient(0, 0, 128, 0);
    fade.addColorStop(0, 'rgba(255,255,255,0)');
    fade.addColorStop(0.18, 'rgba(255,255,255,0.9)');
    fade.addColorStop(0.82, 'rgba(255,255,255,0.9)');
    fade.addColorStop(1, 'rgba(255,255,255,0)');
    context.globalCompositeOperation = 'destination-in';
    context.fillStyle = fade;
    context.fillRect(0, 0, 128, 256);
    context.globalCompositeOperation = 'source-over';
  });
}

/** Small white square used by confetti point sprites. */
export function confettiTexture(resources: ThemeResources, key = 'confetti'): CanvasTexture {
  return resources.canvasTexture(key, 64, 64, (context) => {
    context.clearRect(0, 0, 64, 64);
    context.fillStyle = '#ffffff';
    context.beginPath();
    context.roundRect(18, 16, 28, 32, 4);
    context.fill();
    context.fillStyle = 'rgba(0,0,0,0.12)';
    context.fillRect(18, 34, 28, 4);
  });
}

/** Position-only point cloud with a dynamic position buffer. */
export function pointsFromPositions(positions: Float32Array, material: PointsMaterial): Points {
  const geometry = new BufferGeometry();
  const attribute = new BufferAttribute(positions, 3);
  attribute.setUsage(DynamicDrawUsage);
  geometry.setAttribute('position', attribute);
  const points = new Points(geometry, material);
  points.frustumCulled = false;
  return points;
}

/** Downward-pointing triangular pennant, apex at (width/2, -height). */
export function pennantGeometry(width: number, height: number): BufferGeometry {
  const geometry = new BufferGeometry();
  geometry.setAttribute(
    'position',
    new BufferAttribute(
      new Float32Array([0, 0, 0, width, 0, 0, width * 0.5, -height, 0]),
      3,
    ),
  );
  geometry.computeVertexNormals();
  return geometry;
}

/** Flat five-point star in the XY plane. */
export function starGeometry(outerRadius: number, innerRadius: number, points = 5): BufferGeometry {
  const shape = new Shape();
  for (let i = 0; i < points * 2; i++) {
    const angle = (i / (points * 2)) * Math.PI * 2 - Math.PI / 2;
    const radius = i % 2 === 0 ? outerRadius : innerRadius;
    const x = Math.cos(angle) * radius;
    const y = Math.sin(angle) * radius;
    if (i === 0) shape.moveTo(x, y);
    else shape.lineTo(x, y);
  }
  shape.closePath();
  return new ShapeGeometry(shape);
}

/**
 * Radial, position-hashed vertex jitter. Shared vertices displace identically
 * so faceted rocks keep watertight silhouettes.
 */
export function jitterGeometry(geometry: BufferGeometry, amount: number, seed = 0): BufferGeometry {
  const position = geometry.getAttribute('position');
  for (let i = 0; i < position.count; i++) {
    const x = position.getX(i);
    const y = position.getY(i);
    const z = position.getZ(i);
    const hash = Math.sin(x * 12.9898 + y * 78.233 + z * 37.719 + seed) * 43758.5453;
    const noise = hash - Math.floor(hash);
    const factor = 1 + (noise - 0.5) * amount;
    position.setXYZ(i, x * factor, y * factor, z * factor);
  }
  position.needsUpdate = true;
  geometry.computeVertexNormals();
  return geometry;
}

/** Faceted boulder with a deterministic silhouette. */
export function rockGeometry(radius: number, detail: number, amount: number, seed: number): BufferGeometry {
  return jitterGeometry(new IcosahedronGeometry(radius, detail), amount, seed);
}
