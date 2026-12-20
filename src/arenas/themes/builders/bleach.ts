import {
  AdditiveBlending,
  BoxGeometry,
  type BufferGeometry,
  ConeGeometry,
  CylinderGeometry,
  DoubleSide,
  DynamicDrawUsage,
  Euler,
  InstancedMesh,
  Matrix4,
  PlaneGeometry,
  PointsMaterial,
  Quaternion,
  Sprite,
  SpriteMaterial,
  TorusGeometry,
  Vector3,
} from 'three';
import type { ThemeContext, ThemeRuntime } from '../contract';
import {
  addStaticBatch,
  moonTexture,
  pointsFromPositions,
  softDotTexture,
  splitBannerTexture,
  type BatchPart,
} from '../shared';

interface BannerSeed {
  x: number;
  top: number;
  z: number;
  phase: number;
  tilt: number;
}

/**
 * Soul Society rooftops: white plaster and dark tiled roofs, distant towers,
 * split black/white banners, a cold moon and drifting reishi motes.
 */
export function buildBleach(context: ThemeContext): ThemeRuntime {
  const { root, resources, quality, rng } = context;

  const whiteMat = resources.standard('bleach-white', '#d5dde5', {
    roughness: 0.9,
    flatShading: true,
  });
  const darkMat = resources.standard('bleach-dark', '#19212e', {
    roughness: 0.95,
    flatShading: true,
  });
  const windowMat = resources.basic('bleach-window', '#a9c9e8', {
    toneMapped: false,
    transparent: true,
    opacity: 0.85,
  });

  const whiteParts: BatchPart[] = [];
  const darkParts: BatchPart[] = [];
  const windowParts: BatchPart[] = [];

  const building = (x: number, z: number, width: number, height: number, depth: number): void => {
    const base = -8;
    const top = base + height;
    whiteParts.push({
      geometry: new BoxGeometry(width, height, depth),
      material: whiteMat,
      position: [x, base + height * 0.5, z],
    });
    darkParts.push({
      geometry: new BoxGeometry(width * 1.12, 0.22, depth * 1.12),
      material: darkMat,
      position: [x, top + 0.08, z],
    });
    darkParts.push({
      geometry: new ConeGeometry(width * 0.76, 2.3, 4),
      material: darkMat,
      position: [x, top + 1.2, z],
      rotation: [0, Math.PI / 4, 0],
      scale: [1, 1, depth / width],
    });
    darkParts.push({
      geometry: new BoxGeometry(width * 0.05, 0.5, 0.05),
      material: darkMat,
      position: [x, top + 2.6, z],
    });

    for (let i = -1; i <= 1; i++) {
      windowParts.push({
        geometry: new BoxGeometry(width * 0.13, height * 0.16, 0.06),
        material: windowMat,
        position: [x + i * width * 0.28, top - height * 0.34, z + depth * 0.5 + 0.04],
      });
    }
  };

  building(-30, -34, 16, 7, 10);
  building(-14, -40, 14, 9, 10);
  building(2, -30, 10, 6, 8);
  building(18, -42, 18, 8, 11);
  building(32, -30, 14, 10, 9);
  building(-21, -22, 14, 7, 10);
  building(23, -24, 15, 8, 11);

  const tower = (x: number, z: number, height: number, radius: number): void => {
    const base = -10;
    whiteParts.push({
      geometry: new CylinderGeometry(radius * 0.72, radius, height, 8),
      material: whiteMat,
      position: [x, base + height * 0.5, z],
    });
    whiteParts.push({
      geometry: new CylinderGeometry(radius * 1.05, radius * 1.05, 0.5, 8),
      material: whiteMat,
      position: [x, base + height * 0.72, z],
    });
    whiteParts.push({
      geometry: new TorusGeometry(radius * 0.88, 0.14, 4, 12),
      material: whiteMat,
      position: [x, base + height * 0.9, z],
      rotation: [Math.PI / 2, 0, 0],
    });
    darkParts.push({
      geometry: new ConeGeometry(radius * 0.9, 3.2, 4),
      material: darkMat,
      position: [x, base + height + 1.3, z],
      rotation: [0, Math.PI / 4, 0],
    });
  };

  tower(-38, -72, 30, 3.4);
  tower(6, -84, 36, 4.2);
  tower(36, -66, 26, 3);
  addStaticBatch(root, whiteParts);
  addStaticBatch(root, darkParts);
  addStaticBatch(root, windowParts);

  const bannerSeeds: BannerSeed[] = [
    { x: -18, top: 7.2, z: -21, phase: 0.4, tilt: 0.03 },
    { x: -13, top: 6.6, z: -22, phase: 1.3, tilt: -0.02 },
    { x: -7, top: 7.6, z: -20, phase: 2.2, tilt: 0.025 },
    { x: 7, top: 7.4, z: -20, phase: 0.8, tilt: -0.03 },
    { x: 13, top: 6.8, z: -22, phase: 3.1, tilt: 0.02 },
    { x: 18, top: 7.3, z: -21, phase: 4.4, tilt: -0.025 },
  ];
  const bannerPoleParts: BatchPart[] = [];
  for (const seed of bannerSeeds) {
    bannerPoleParts.push({
      geometry: new CylinderGeometry(0.06, 0.06, 2.0, 5),
      material: darkMat,
      position: [seed.x, seed.top + 0.1, seed.z],
      rotation: [0, 0, Math.PI / 2],
    });
  }
  addStaticBatch(root, bannerPoleParts);

  const bannerTexture = splitBannerTexture(resources, 'bleach-banner');
  const bannerMat = resources.standard('bleach-banner-mat', '#ffffff', {
    map: bannerTexture,
    side: DoubleSide,
    roughness: 0.9,
    alphaTest: 0.3,
  });
  const banners = new InstancedMesh(new PlaneGeometry(1.35, 3.6), bannerMat, bannerSeeds.length);
  banners.instanceMatrix.setUsage(DynamicDrawUsage);
  banners.frustumCulled = false;
  root.add(banners);

  const moonSpriteMat = resources.material(
    'bleach-moon-mat',
    () =>
      new SpriteMaterial({
        map: moonTexture(resources, 'bleach-moon'),
        color: '#e8f2ff',
        transparent: true,
        depthWrite: false,
        toneMapped: false,
        fog: false,
      }),
  );
  const moon = new Sprite(moonSpriteMat);
  moon.position.set(-44, 19, -108);
  moon.scale.set(16, 16, 1);
  root.add(moon);

  const moteCount = Math.max(36, Math.round(96 * quality.particleScale));
  const motePositions = new Float32Array(moteCount * 3);
  const moteSeeds: Array<{ x: number; y: number; z: number; phase: number; speed: number; sway: number }> = [];
  for (let i = 0; i < moteCount; i++) {
    moteSeeds.push({
      x: rng.range(-18, 18),
      y: rng.range(0, 10),
      z: rng.range(-18, 4),
      phase: rng.next(),
      speed: rng.range(0.04, 0.12),
      sway: rng.range(0.3, 1.2),
    });
  }
  const glowTexture = softDotTexture(resources, 'bleach-glow');
  const moteMat = resources.material(
    'bleach-motes',
    () =>
      new PointsMaterial({
        map: glowTexture,
        color: '#cfe6ff',
        size: 0.4,
        transparent: true,
        opacity: 0.8,
        blending: AdditiveBlending,
        depthWrite: false,
        toneMapped: false,
        sizeAttenuation: true,
      }),
  );
  const motes = pointsFromPositions(motePositions, moteMat);
  root.add(motes);

  const matrix = new Matrix4();
  const quaternion = new Quaternion();
  const euler = new Euler();
  const position = new Vector3();
  const scaleVector = new Vector3(1, 1, 1);

  return {
    update(_dt, elapsed) {
      for (let i = 0; i < bannerSeeds.length; i++) {
        const seed = bannerSeeds[i];
        position.set(seed.x, seed.top - 1.8, seed.z);
        euler.set(
          0,
          Math.sin(elapsed * 0.4 + seed.phase) * 0.08,
          seed.tilt + Math.sin(elapsed * 0.9 + seed.phase) * 0.05,
        );
        quaternion.setFromEuler(euler);
        matrix.compose(position, quaternion, scaleVector);
        banners.setMatrixAt(i, matrix);
      }
      banners.instanceMatrix.needsUpdate = true;

      for (let i = 0; i < moteCount; i++) {
        const seed = moteSeeds[i];
        const cycle = (seed.phase + elapsed * seed.speed) % 1;
        motePositions[i * 3] = seed.x + Math.sin(elapsed * 0.5 + seed.phase * 7.3) * seed.sway;
        motePositions[i * 3 + 1] = seed.y + cycle * 6.5;
        motePositions[i * 3 + 2] = seed.z + Math.cos(elapsed * 0.4 + seed.phase * 5.7) * seed.sway * 0.6;
      }
      motes.geometry.getAttribute('position').needsUpdate = true;
      moonSpriteMat.opacity = 0.9 + (Math.sin(elapsed * 0.4) * 0.5 + 0.5) * 0.1;
    },
  };
}
