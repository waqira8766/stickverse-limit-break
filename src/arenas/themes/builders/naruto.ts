import {
  AdditiveBlending,
  BoxGeometry,
  type BufferGeometry,
  Color,
  ConeGeometry,
  CylinderGeometry,
  DoubleSide,
  DynamicDrawUsage,
  Euler,
  InstancedMesh,
  Matrix4,
  Mesh,
  PlaneGeometry,
  PointsMaterial,
  Quaternion,
  Vector3,
} from 'three';
import type { ThemeContext, ThemeRuntime } from '../contract';
import {
  addStaticBatch,
  pointsFromPositions,
  rockGeometry,
  softDotTexture,
  waterfallTexture,
  type BatchPart,
} from '../shared';

/**
 * Valley of the End mood: twin colossal guardian statues, a waterfall and
 * spray, autumn leaves and a bruised cyan-orange storm sky.
 */
export function buildNaruto(context: ThemeContext): ThemeRuntime {
  const { root, resources, quality, rng } = context;

  const stoneMat = resources.standard('naruto-stone', '#33444a', { roughness: 1, flatShading: true });
  const accentMat = resources.basic('naruto-accent', '#9fe0f2', { toneMapped: false });
  const statueParts: BatchPart[] = [];
  const accentParts: BatchPart[] = [];

  const statue = (side: -1 | 1, seedOffset: number): void => {
    const ox = side * 14.4;
    const oz = -25.5;
    const push = (
      geometry: BufferGeometry,
      lx: number,
      ly: number,
      lz: number,
      rotation: readonly [number, number, number] = [0, 0, 0],
      scale: number | readonly [number, number, number] = 1,
    ): void => {
      statueParts.push({
        geometry,
        material: stoneMat,
        position: [ox + lx, ly, oz + lz],
        rotation,
        scale,
      });
    };

    push(new BoxGeometry(8.6, 0.7, 6.2), 0, -9.4, 0);
    push(new BoxGeometry(7.4, 2.8, 5.2), 0, -7.7, 0);
    push(new BoxGeometry(6.4, 0.8, 4.6), 0, -5.9, 0);
    push(new CylinderGeometry(2.3, 3.2, 7.5, 4), 0, -2.4, 0, [0, Math.PI / 4, 0], [1, 1, 0.72]);
    push(new BoxGeometry(8.2, 1.4, 3.4), 0, 1.4, 0);
    push(new CylinderGeometry(1.1, 1.3, 1.4, 6), 0, 2.7, 0);
    push(rockGeometry(2.15, 1, 0.08, 0x0a01 + seedOffset), 0, 4.9, 0, [0, 0, 0], [1, 1.15, 0.95]);

    for (const sx of [-1, 1]) {
      push(new BoxGeometry(1.5, 5.4, 1.9), sx * 3.9, -2.1, 0, [0, 0, sx * 0.16]);
      push(new BoxGeometry(1.15, 1.2, 1.3), sx * 4.25, -4.9, 0.15);
    }
    for (let i = 0; i < 5; i++) {
      const angle = (i / 5) * Math.PI * 2;
      push(
        new ConeGeometry(0.45, 2.4, 4),
        Math.cos(angle) * 1.2,
        6.55,
        Math.sin(angle) * 1.2,
        [Math.cos(angle) * 0.35, 0, -Math.sin(angle) * 0.35],
      );
    }

    // Cool war-paint accents catch the storm light.
    accentParts.push({
      geometry: new BoxGeometry(1.8, 0.16, 0.12),
      material: accentMat,
      position: [ox, 5.15, oz + 2.12],
    });
    accentParts.push({
      geometry: new BoxGeometry(0.5, 0.5, 0.12),
      material: accentMat,
      position: [ox, 5.85, oz + 2.0],
      rotation: [0, 0, Math.PI / 4],
    });
    accentParts.push({
      geometry: new BoxGeometry(6.4, 0.12, 0.12),
      material: accentMat,
      position: [ox, 1.42, oz + 1.76],
    });
  };

  statue(-1, 1);
  statue(1, 2);
  addStaticBatch(root, statueParts);
  addStaticBatch(root, accentParts);

  const fallTexture = waterfallTexture(resources, 'naruto-waterfall');
  const fallMat = resources.basic('naruto-fall', '#c1e4ec', {
    map: fallTexture,
    transparent: true,
    opacity: 0.52,
    depthWrite: false,
    side: DoubleSide,
    toneMapped: false,
  });
  addStaticBatch(root, [
    { geometry: new PlaneGeometry(13, 30), material: fallMat, position: [0, 2.2, -56] },
    { geometry: new PlaneGeometry(5, 20), material: fallMat, position: [-11.5, -1.5, -55] },
    { geometry: new PlaneGeometry(5, 20), material: fallMat, position: [11.5, -1.5, -55] },
  ]);

  // A single painted storm wall guarantees the cyan-orange read even when the
  // camera stays low and the procedural sky is mostly horizon.
  const stormTexture = resources.canvasTexture('naruto-storm', 256, 256, (ctx) => {
    const gradient = ctx.createLinearGradient(0, 256, 0, 0);
    gradient.addColorStop(0, '#c97745');
    gradient.addColorStop(0.28, '#f0a25f');
    gradient.addColorStop(0.42, '#77a3a6');
    gradient.addColorStop(0.62, '#3d7783');
    gradient.addColorStop(1, '#102b38');
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, 256, 256);

    const glow = ctx.createRadialGradient(172, 150, 4, 172, 150, 80);
    glow.addColorStop(0, 'rgba(255,214,150,0.9)');
    glow.addColorStop(0.5, 'rgba(255,178,100,0.25)');
    glow.addColorStop(1, 'rgba(255,178,100,0)');
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, 256, 256);

    ctx.fillStyle = 'rgba(20,45,56,0.35)';
    for (let i = 0; i < 5; i++) {
      ctx.beginPath();
      ctx.ellipse(40 + i * 45, 42 + i * 17, 60, 14, -0.15, 0, Math.PI * 2);
      ctx.fill();
    }
  });
  const stormMat = resources.basic('naruto-storm-mat', '#ffffff', {
    map: stormTexture,
    transparent: true,
    opacity: 0.78,
    depthWrite: false,
    side: DoubleSide,
    toneMapped: false,
    fog: false,
  });
  const stormWall = new Mesh(new PlaneGeometry(190, 46), stormMat);
  stormWall.position.set(0, 8, -74);
  stormWall.frustumCulled = false;
  root.add(stormWall);

  const waterGeometry = new PlaneGeometry(180, 100);
  waterGeometry.rotateX(-Math.PI / 2);
  const water = new Mesh(
    waterGeometry,
    resources.standard('naruto-water', '#2d5963', { roughness: 0.42, metalness: 0.18 }),
  );
  water.position.set(0, -10.8, -46);
  water.frustumCulled = false;
  water.castShadow = false;
  water.receiveShadow = false;
  root.add(water);

  const sprayCount = Math.max(30, Math.round(80 * quality.particleScale));
  const sprayPositions = new Float32Array(sprayCount * 3);
  const spraySeeds: Array<{ x: number; y: number; z: number; phase: number; speed: number; sway: number }> = [];
  for (let i = 0; i < sprayCount; i++) {
    spraySeeds.push({
      x: rng.range(-18, 18),
      y: rng.range(-1, 3),
      z: rng.range(-24, -10),
      phase: rng.next(),
      speed: rng.range(0.055, 0.16),
      sway: rng.range(0.3, 1.1),
    });
  }
  const sprayMat = resources.material(
    'naruto-spray',
    () =>
      new PointsMaterial({
        map: softDotTexture(resources, 'naruto-spray-tex'),
        color: '#c9f0f5',
        size: 0.46,
        transparent: true,
        opacity: 0.55,
        blending: AdditiveBlending,
        depthWrite: false,
        toneMapped: false,
        sizeAttenuation: true,
      }),
  );
  const spray = pointsFromPositions(sprayPositions, sprayMat);
  root.add(spray);

  const leafCount = Math.max(44, Math.round(86 * (0.6 + quality.particleScale * 0.4)));
  const leafMat = resources.basic('naruto-leaf', '#ffffff', {
    side: DoubleSide,
    toneMapped: false,
  });
  const leaves = new InstancedMesh(new PlaneGeometry(0.42, 0.24), leafMat, leafCount);
  leaves.instanceMatrix.setUsage(DynamicDrawUsage);
  leaves.frustumCulled = false;
  root.add(leaves);
  const leafSeeds: Array<{
    x: number;
    y: number;
    z: number;
    phase: number;
    speed: number;
    sway: number;
    spin: number;
  }> = [];
  const leafColors = ['#e08c33', '#c35a2b', '#f0b64a', '#9e3b2b'];
  for (let i = 0; i < leafCount; i++) {
    leafSeeds.push({
      x: rng.range(-16, 16),
      y: rng.range(0, 11),
      z: rng.range(-14, 6),
      phase: rng.range(0, Math.PI * 2),
      speed: rng.range(0.22, 0.56),
      sway: rng.range(0.4, 1.7),
      spin: rng.range(0.6, 2.1),
    });
    leaves.setColorAt(i, new Color(leafColors[i % leafColors.length]));
  }
  if (leaves.instanceColor) leaves.instanceColor.needsUpdate = true;

  const cloudMat = resources.standard('naruto-cloud', '#21434e', { roughness: 1, flatShading: true });
  addStaticBatch(root, [
    { geometry: rockGeometry(1, 1, 0.2, 0x0a20), material: cloudMat, position: [-28, 13, -52], scale: [12, 2.5, 6] },
    { geometry: rockGeometry(1, 1, 0.2, 0x0a21), material: cloudMat, position: [-12, 15, -58], scale: [10, 2.2, 5] },
    { geometry: rockGeometry(1, 1, 0.2, 0x0a22), material: cloudMat, position: [2, 12.5, -52], scale: [13, 2.6, 6] },
    { geometry: rockGeometry(1, 1, 0.2, 0x0a23), material: cloudMat, position: [16, 16, -60], scale: [9, 2.1, 5] },
    { geometry: rockGeometry(1, 1, 0.2, 0x0a24), material: cloudMat, position: [30, 13.5, -54], scale: [11, 2.4, 5.5] },
    { geometry: rockGeometry(1, 1, 0.2, 0x0a25), material: cloudMat, position: [8, 17, -64], scale: [14, 2.8, 7] },
  ]);

  const matrix = new Matrix4();
  const quaternion = new Quaternion();
  const euler = new Euler();
  const position = new Vector3();
  const scaleVector = new Vector3(1, 1, 1);

  return {
    update(_dt, elapsed) {
      for (let i = 0; i < sprayCount; i++) {
        const seed = spraySeeds[i];
        const cycle = (seed.phase + elapsed * seed.speed) % 1;
        sprayPositions[i * 3] = seed.x + Math.sin(elapsed * 0.8 + seed.phase * 8.1) * seed.sway;
        sprayPositions[i * 3 + 1] = seed.y + cycle * 5.2;
        sprayPositions[i * 3 + 2] = seed.z + Math.cos(elapsed * 0.5 + seed.phase * 5.3) * seed.sway * 0.5;
      }
      spray.geometry.getAttribute('position').needsUpdate = true;

      for (let i = 0; i < leafCount; i++) {
        const seed = leafSeeds[i];
        const t = elapsed * 0.7 + seed.phase;
        const y = ((seed.y - elapsed * seed.speed) % 12 + 12) % 12 - 1;
        position.set(
          seed.x + Math.sin(t * 0.8) * seed.sway,
          y,
          seed.z + Math.cos(t * 0.55) * seed.sway * 0.6,
        );
        euler.set(t * seed.spin, t * seed.spin * 0.6, t * seed.spin * 0.35);
        quaternion.setFromEuler(euler);
        matrix.compose(position, quaternion, scaleVector);
        leaves.setMatrixAt(i, matrix);
      }
      leaves.instanceMatrix.needsUpdate = true;
      fallMat.opacity = 0.48 + (Math.sin(elapsed * 0.7) * 0.5 + 0.5) * 0.08;
    },
  };
}
