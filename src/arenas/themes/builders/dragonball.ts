import {
  AdditiveBlending,
  Color,
  ConeGeometry,
  DoubleSide,
  DynamicDrawUsage,
  Euler,
  InstancedMesh,
  Matrix4,
  PlaneGeometry,
  PointsMaterial,
  Quaternion,
  RingGeometry,
  TorusGeometry,
  Vector3,
} from 'three';
import type { ThemeContext, ThemeRuntime } from '../contract';
import {
  addStaticBatch,
  jitterGeometry,
  pointsFromPositions,
  rockGeometry,
  softDotTexture,
  type BatchPart,
} from '../shared';

interface DebrisSeed {
  x: number;
  y: number;
  z: number;
  phase: number;
  spin: number;
  scale: number;
  tilt: readonly [number, number, number];
}

interface SparkSeed {
  x: number;
  y: number;
  z: number;
  phase: number;
  speed: number;
  sway: number;
}

/**
 * Shattered planet mood: a broken rock rim, molten crater light, floating
 * rubble and orange-gold energy clouds. All geometry is procedural.
 */
export function buildDragonBall(context: ThemeContext): ThemeRuntime {
  const { root, resources, quality, rng } = context;

  const spireMat = resources.standard('db-spire', '#462936', { roughness: 1, flatShading: true });
  const shardMat = resources.standard('db-shard', '#ffffff', { roughness: 1, flatShading: true });
  const energyMat = resources.basic('db-energy', '#ffd15c', {
    transparent: true,
    opacity: 0.64,
    blending: AdditiveBlending,
    depthWrite: false,
    side: DoubleSide,
    toneMapped: false,
    fog: false,
  });
  const glowTexture = softDotTexture(resources, 'db-glow');

  const craterParts: BatchPart[] = [];
  const spireCount = Math.max(11, Math.round(19 * (0.72 + quality.terrainDetail * 0.28)));
  for (let i = 0; i < spireCount; i++) {
    const t = spireCount <= 1 ? 0.5 : i / (spireCount - 1);
    const angle = Math.PI * (1.02 + t * 0.96);
    const radiusX = rng.range(20, 27);
    const radiusZ = rng.range(12, 17);
    const x = Math.cos(angle) * radiusX;
    const z = Math.sin(angle) * radiusZ - 25;
    const height = rng.range(7, 16) * (0.8 + Math.sin(t * Math.PI) * 0.38);
    const radius = rng.range(1.8, 3.6);
    const spire = new ConeGeometry(radius, height, 4, 1);
    jitterGeometry(spire, 0.4, 0xdb01 + i);
    craterParts.push({
      geometry: spire,
      material: spireMat,
      position: [x, -9 + height * 0.5, z],
      rotation: [0, rng.range(0, Math.PI), Math.cos(angle) * 0.2],
      scale: [rng.range(0.85, 1.3), 1, rng.range(0.7, 1.2)],
    });
    craterParts.push({
      geometry: rockGeometry(rng.range(2.2, 4.4), 0, 0.34, 0xdb40 + i),
      material: spireMat,
      position: [x + rng.range(-1.4, 1.4), -8.7, z + rng.range(-1, 1)],
      scale: [1, 0.78, 1],
    });
  }

  // Flattened plates read as the shattered lip of the ring rather than more
  // mountain peaks.
  for (let i = 0; i < 8; i++) {
    const t = (i + 0.5) / 8;
    const angle = Math.PI * (1.06 + t * 0.88);
    craterParts.push({
      geometry: rockGeometry(rng.range(2.4, 4.2), 0, 0.5, 0xdb70 + i),
      material: spireMat,
      position: [
        Math.cos(angle) * rng.range(15, 23),
        rng.range(1, 7.5),
        Math.sin(angle) * rng.range(10, 16) - 23,
      ],
      rotation: [rng.range(-0.4, 0.4), rng.range(0, Math.PI), rng.range(-0.5, 0.5)],
      scale: [rng.range(1.0, 1.5), rng.range(0.75, 1.05), rng.range(0.9, 1.4)],
    });
  }

  // Low shard clusters frame the stage edges without covering the fighters.
  for (const side of [-1, 1]) {
    for (let i = 0; i < 3; i++) {
      const height = rng.range(5, 10);
      const shard = new ConeGeometry(rng.range(1.4, 2.6), height, 5, 1);
      jitterGeometry(shard, 0.26, 0xdb90 + i + (side > 0 ? 10 : 0));
      craterParts.push({
        geometry: shard,
        material: spireMat,
        position: [side * rng.range(15, 19), -9 + height * 0.5, rng.range(-20, -12)],
        rotation: [rng.range(-0.2, 0.2), rng.range(0, Math.PI), side * 0.18],
      });
    }
  }
  addStaticBatch(root, craterParts);

  // A molten ring under the broken stage plus a distant broken halo.
  addStaticBatch(root, [
    {
      geometry: new RingGeometry(22, 29, 64, 1),
      material: energyMat,
      position: [0, -8.2, -16],
      rotation: [-Math.PI / 2, 0, 0],
    },
    {
      geometry: new RingGeometry(14.6, 15.5, 64, 1),
      material: energyMat,
      position: [0, -7.9, -16],
      rotation: [-Math.PI / 2, 0, 0],
    },
    {
      geometry: new TorusGeometry(19, 0.42, 4, 80, Math.PI * 0.94),
      material: energyMat,
      position: [0, -1.6, -23],
      rotation: [-Math.PI / 2, 0, 0],
    },
    {
      geometry: new TorusGeometry(17.4, 0.16, 4, 64, Math.PI * 0.86),
      material: energyMat,
      position: [0, -1.1, -23],
      rotation: [-Math.PI / 2, 0, Math.PI * 0.06],
    },
    {
      geometry: new TorusGeometry(12, 0.24, 4, 48, Math.PI * 0.55),
      material: energyMat,
      position: [3, 6.5, -33],
      rotation: [0.22, 0.35, 0.15],
    },
  ]);

  const cloudMat = resources.basic('db-cloud', '#ff9f45', {
    map: glowTexture,
    transparent: true,
    opacity: 0.3,
    blending: AdditiveBlending,
    depthWrite: false,
    side: DoubleSide,
    toneMapped: false,
    fog: false,
  });
  addStaticBatch(root, [
    { geometry: new PlaneGeometry(30, 17), material: cloudMat, position: [-25, 11, -58] },
    { geometry: new PlaneGeometry(38, 19), material: cloudMat, position: [2, 15, -64] },
    { geometry: new PlaneGeometry(24, 13), material: cloudMat, position: [25, 9, -55] },
  ]);

  const debrisCount = Math.max(9, Math.round(23 * (0.55 + quality.particleScale * 0.45)));
  const debris = new InstancedMesh(rockGeometry(0.8, 1, 0.26, 0xdb10), shardMat, debrisCount);
  debris.instanceMatrix.setUsage(DynamicDrawUsage);
  debris.frustumCulled = false;
  root.add(debris);
  const debrisSeeds: DebrisSeed[] = [];
  const debrisColors = ['#6b3d43', '#81504f', '#55313d', '#7c4746'];
  for (let i = 0; i < debrisCount; i++) {
    const flank = i % 3 === 0 ? (rng.chance(0.5) ? -1 : 1) : 0;
    debrisSeeds.push({
      x: flank === 0 ? rng.range(-21, 21) : flank * rng.range(12, 20),
      y: rng.range(1, 13),
      z: flank === 0 ? rng.range(-30, -8) : rng.range(-20, -5),
      phase: rng.range(0, Math.PI * 2),
      spin: rng.range(0.12, 0.4),
      scale: flank === 0 ? rng.range(0.55, 1.7) : rng.range(1.1, 2.3),
      tilt: [rng.range(0, Math.PI), rng.range(0, Math.PI), rng.range(0, Math.PI)],
    });
    debris.setColorAt(i, new Color(debrisColors[i % debrisColors.length]));
  }
  if (debris.instanceColor) debris.instanceColor.needsUpdate = true;

  const sparkCount = Math.max(26, Math.round(72 * quality.particleScale));
  const sparkPositions = new Float32Array(sparkCount * 3);
  const sparkSeeds: SparkSeed[] = [];
  for (let i = 0; i < sparkCount; i++) {
    sparkSeeds.push({
      x: rng.range(-20, 20),
      y: rng.range(0, 8),
      z: rng.range(-28, -6),
      phase: rng.next(),
      speed: rng.range(0.045, 0.13),
      sway: rng.range(0.3, 1.2),
    });
  }
  const sparkMat = resources.material(
    'db-spark',
    () =>
      new PointsMaterial({
        map: glowTexture,
        color: '#ffc06a',
        size: 0.42,
        transparent: true,
        opacity: 0.85,
        blending: AdditiveBlending,
        depthWrite: false,
        toneMapped: false,
        sizeAttenuation: true,
        fog: false,
      }),
  );
  const sparks = pointsFromPositions(sparkPositions, sparkMat);
  root.add(sparks);

  const matrix = new Matrix4();
  const quaternion = new Quaternion();
  const euler = new Euler();
  const position = new Vector3();
  const scale = new Vector3();

  return {
    update(_dt, elapsed) {
      for (let i = 0; i < debrisCount; i++) {
        const seed = debrisSeeds[i];
        const t = elapsed * seed.spin + seed.phase;
        position.set(
          seed.x + Math.sin(t * 0.9) * 0.7,
          seed.y + Math.sin(t * 0.6 + 1.3) * 0.85,
          seed.z + Math.cos(t * 0.7) * 0.5,
        );
        euler.set(seed.tilt[0] + t, seed.tilt[1] + t * 0.7, seed.tilt[2] + t * 0.4);
        quaternion.setFromEuler(euler);
        scale.setScalar(seed.scale);
        matrix.compose(position, quaternion, scale);
        debris.setMatrixAt(i, matrix);
      }
      debris.instanceMatrix.needsUpdate = true;

      for (let i = 0; i < sparkCount; i++) {
        const seed = sparkSeeds[i];
        const cycle = (seed.phase + elapsed * seed.speed) % 1;
        sparkPositions[i * 3] = seed.x + Math.sin(elapsed * 0.7 + seed.phase * 6.2) * seed.sway;
        sparkPositions[i * 3 + 1] = seed.y + cycle * 7.5;
        sparkPositions[i * 3 + 2] = seed.z + Math.cos(elapsed * 0.5 + seed.phase * 4.1) * seed.sway * 0.6;
      }
      sparks.geometry.getAttribute('position').needsUpdate = true;

      energyMat.opacity = 0.4 + (Math.sin(elapsed * 1.6) * 0.5 + 0.5) * 0.24;
      cloudMat.opacity = 0.24 + (Math.sin(elapsed * 0.45 + 1.2) * 0.5 + 0.5) * 0.1;
    },
  };
}
