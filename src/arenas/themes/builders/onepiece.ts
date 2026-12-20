import {
  AdditiveBlending,
  BoxGeometry,
  type BufferGeometry,
  CatmullRomCurve3,
  Color,
  ConeGeometry,
  CylinderGeometry,
  DoubleSide,
  DynamicDrawUsage,
  Euler,
  InstancedMesh,
  LatheGeometry,
  Matrix4,
  Mesh,
  PlaneGeometry,
  Quaternion,
  TorusGeometry,
  TubeGeometry,
  Vector2,
  Vector3,
} from 'three';
import type { ThemeContext, ThemeRuntime } from '../contract';
import {
  addStaticBatch,
  pennantGeometry,
  rockGeometry,
  type BatchPart,
} from '../shared';

interface FlagSeed {
  x: number;
  y: number;
  z: number;
  phase: number;
  angle: number;
}

/**
 * Sunlit Grand Line harbour: a low-poly sea horizon, a masted ship silhouette,
 * festival pennants, barrels on the shrine deck and warm haze.
 */
export function buildOnePiece(context: ThemeContext): ThemeRuntime {
  const { root, resources, rng } = context;

  const oceanGeometry = new PlaneGeometry(190, 120, 28, 14);
  oceanGeometry.rotateX(-Math.PI / 2);
  const oceanPositions = oceanGeometry.getAttribute('position');
  for (let i = 0; i < oceanPositions.count; i++) {
    const x = oceanPositions.getX(i);
    const z = oceanPositions.getZ(i);
    oceanPositions.setY(i, Math.sin(x * 0.18) * 0.35 + Math.cos(z * 0.26) * 0.28);
  }
  oceanGeometry.computeVertexNormals();
  const ocean = new Mesh(
    oceanGeometry,
    resources.standard('op-ocean', '#2a7f9c', { roughness: 0.55, metalness: 0.12 }),
  );
  ocean.position.set(0, -11.2, -58);
  ocean.frustumCulled = false;
  ocean.castShadow = false;
  ocean.receiveShadow = false;
  root.add(ocean);

  const glitterTexture = resources.canvasTexture('op-glitter', 256, 64, (ctx) => {
    ctx.clearRect(0, 0, 256, 64);
    for (let i = 0; i < 30; i++) {
      const x = (i * 47) % 200;
      const y = 4 + ((i * 13) % 56);
      const width = 18 + ((i * 11) % 44);
      const gradient = ctx.createLinearGradient(x, 0, x + width, 0);
      gradient.addColorStop(0, 'rgba(255,255,255,0)');
      gradient.addColorStop(0.5, 'rgba(255,250,225,0.9)');
      gradient.addColorStop(1, 'rgba(255,255,255,0)');
      ctx.fillStyle = gradient;
      ctx.fillRect(x, y, width, 1.6);
    }
  });
  const glitterMat = resources.basic('op-glitter-mat', '#ffe9b0', {
    map: glitterTexture,
    transparent: true,
    opacity: 0.5,
    blending: AdditiveBlending,
    depthWrite: false,
    side: DoubleSide,
    toneMapped: false,
    fog: false,
  });
  addStaticBatch(root, [
    { geometry: new PlaneGeometry(110, 2.6), material: glitterMat, position: [0, -10.85, -78], rotation: [-Math.PI / 2, 0, 0] },
    { geometry: new PlaneGeometry(90, 2.1), material: glitterMat, position: [-8, -10.85, -66], rotation: [-Math.PI / 2, 0, 0] },
    { geometry: new PlaneGeometry(80, 1.8), material: glitterMat, position: [12, -10.85, -56], rotation: [-Math.PI / 2, 0, 0] },
  ]);

  const shipMat = resources.standard('op-ship', '#302726', {
    roughness: 0.95,
    flatShading: true,
    side: DoubleSide,
  });
  const flagMat = resources.basic('op-flag', '#c33a30', { side: DoubleSide, toneMapped: false });
  const shipParts: BatchPart[] = [];
  const flagParts: BatchPart[] = [];

  const addShip = (cx: number, cz: number, scale: number): void => {
    const baseY = -11.1;
    const add = (
      geometry: BufferGeometry,
      px: number,
      py: number,
      pz: number,
      rotation: readonly [number, number, number] = [0, 0, 0],
      sx = 1,
      sy = 1,
      sz = 1,
    ): void => {
      shipParts.push({
        geometry,
        material: shipMat,
        position: [cx + px * scale, baseY + py * scale, cz + pz * scale],
        rotation,
        scale: [sx * scale, sy * scale, sz * scale],
      });
    };

    add(new BoxGeometry(22, 3, 7), 0, 1.5, 0);
    add(new BoxGeometry(2.2, 3.6, 7), -11.6, 1.7, 0);
    add(new ConeGeometry(3.6, 7, 4), 12.5, 1.8, 0, [0, 0, -Math.PI / 2], 1, 1, 0.82);
    add(new BoxGeometry(8, 0.18, 0.18), 15.5, 3.6, 0, [0, 0, -0.18]);
    add(new BoxGeometry(16, 0.5, 5.8), 0, 3.3, 0);
    add(new BoxGeometry(6, 2.8, 4.4), 1.5, 4.7, 0);
    add(new BoxGeometry(7, 0.4, 5.2), 1.5, 6.2, 0);

    const masts: readonly [number, number][] = [
      [-5, 15],
      [1.5, 19],
      [7.5, 16],
    ];
    for (const [mx, height] of masts) {
      add(new CylinderGeometry(0.4, 0.5, height, 6), mx, 3.4 + height * 0.5, 0.5);
      add(new BoxGeometry(7.5, 0.34, 0.34), mx, 3.4 + height * 0.7, 0.55);
      add(new BoxGeometry(5.4, 8.8, 0.08), mx, 3.4 + height - 4.4, 0.3, [0, 0, -0.03]);
      flagParts.push({
        geometry: pennantGeometry(2.2, 1.4),
        material: flagMat,
        position: [cx + (mx + 0.1) * scale, baseY + (3.4 + height + 0.2) * scale, cz + 0.3 * scale],
        scale: [scale, scale, scale],
      });
    }
  };

  addShip(11.5, -33, 0.8);
  addShip(-13, -44, 0.6);
  const shipBatch = addStaticBatch(root, [...shipParts, ...flagParts]);
  const shipMesh = shipBatch.byMaterial.get(shipMat) ?? null;

  // Festival pennants: two short strings framing the torii rather than
  // crossing the fight line.
  const flagSeeds: FlagSeed[] = [];
  const wireParts: BatchPart[] = [];
  const wireMat = resources.standard('op-wire', '#3a2624', { roughness: 0.9 });
  const addString = (
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    z: number,
    sag: number,
  ): void => {
    const points: Vector3[] = [];
    const samples = 8;
    for (let i = 0; i <= samples; i++) {
      const t = i / samples;
      points.push(new Vector3(
        x0 + (x1 - x0) * t,
        y0 + (y1 - y0) * t - Math.sin(t * Math.PI) * sag,
        z + Math.sin(t * Math.PI) * 0.2,
      ));
    }
    const curve = new CatmullRomCurve3(points);
    wireParts.push({ geometry: new TubeGeometry(curve, 20, 0.026, 4, false), material: wireMat });

    const flags = 9;
    for (let i = 0; i < flags; i++) {
      const t = (i + 0.5) / flags;
      const x = x0 + (x1 - x0) * t;
      const y = y0 + (y1 - y0) * t - Math.sin(t * Math.PI) * sag;
      const dx = x1 - x0;
      const dy = (y1 - y0) - Math.PI * sag * Math.cos(t * Math.PI);
      flagSeeds.push({
        x,
        y,
        z: z + Math.sin(t * Math.PI) * 0.2,
        phase: rng.range(0, Math.PI * 2),
        angle: Math.atan2(dy, dx),
      });
    }
  };
  addString(-14.8, 7.1, -4.2, 6.4, -13.2, 0.8);
  addString(4.2, 6.4, 14.8, 7.1, -13.2, 0.8);
  addStaticBatch(root, wireParts);

  const pennantMat = resources.basic('op-pennant', '#ffffff', { side: DoubleSide, toneMapped: false });
  const pennants = new InstancedMesh(pennantGeometry(1.05, 0.8), pennantMat, flagSeeds.length);
  pennants.instanceMatrix.setUsage(DynamicDrawUsage);
  pennants.frustumCulled = false;
  root.add(pennants);
  const pennantColors = [new Color('#c8392f'), new Color('#f0b84a')];
  for (let i = 0; i < flagSeeds.length; i++) {
    pennants.setColorAt(i, pennantColors[i % pennantColors.length]);
  }
  if (pennants.instanceColor) pennants.instanceColor.needsUpdate = true;

  const barrelWood = resources.standard('op-barrel', '#6b4526', { roughness: 0.9, flatShading: true });
  const barrelBand = resources.standard('op-band', '#d3a34b', { roughness: 0.4, metalness: 0.55 });
  const barrelParts: BatchPart[] = [];
  const barrelPositions: readonly [number, number][] = [
    [-8.0, -4.5],
    [8.4, -4.6],
    [6.2, -5.0],
  ];
  for (const [bx, bz] of barrelPositions) {
    const profile: Vector2[] = [
      new Vector2(0.4, -0.6),
      new Vector2(0.56, -0.26),
      new Vector2(0.58, 0.04),
      new Vector2(0.52, 0.34),
      new Vector2(0.4, 0.6),
    ];
    barrelParts.push({
      geometry: new LatheGeometry(profile, 12),
      material: barrelWood,
      position: [bx, 0.62, bz],
    });
    barrelParts.push({
      geometry: new CylinderGeometry(0.39, 0.39, 0.06, 12),
      material: barrelWood,
      position: [bx, 1.24, bz],
    });
    for (const offset of [-0.28, 0.28]) {
      barrelParts.push({
        geometry: new TorusGeometry(0.555, 0.035, 4, 12),
        material: barrelBand,
        position: [bx, 0.62 + offset, bz],
        rotation: [Math.PI / 2, 0, 0],
      });
    }
  }
  addStaticBatch(root, barrelParts);

  const cloudMat = resources.standard('op-cloud', '#eef4ec', { roughness: 0.95, flatShading: true });
  const cloudParts: BatchPart[] = [];
  const cloudClusters: readonly (readonly [number, number, number])[] = [
    [-30, 2.8, -55],
    [-15, 5.2, -61],
    [0, 2.2, -57],
    [15, 5.8, -60],
    [30, 3.2, -54],
    [8, 1.2, -48],
  ];
  const puffs: readonly (readonly [number, number, number, number, number, number])[] = [
    [-2.2, 0, 0.4, 2.8, 2.1, 2.4],
    [0.3, 0.9, -0.3, 3.4, 2.6, 2.9],
    [2.5, -0.2, 0.2, 2.3, 1.8, 2.1],
  ];
  let cloudSeed = 0;
  for (const [cx, cy, cz] of cloudClusters) {
    for (const [ox, oy, oz, sx, sy, sz] of puffs) {
      cloudSeed += 1;
      cloudParts.push({
        geometry: rockGeometry(1, 1, 0.16, 0x0f00 + cloudSeed),
        material: cloudMat,
        position: [cx + ox, cy + oy, cz + oz],
        scale: [sx, sy, sz],
      });
    }
  }
  addStaticBatch(root, cloudParts);

  const matrix = new Matrix4();
  const quaternion = new Quaternion();
  const euler = new Euler();
  const position = new Vector3();
  const scaleVector = new Vector3(1, 1, 1);

  return {
    update(_dt, elapsed) {
      for (let i = 0; i < flagSeeds.length; i++) {
        const seed = flagSeeds[i];
        position.set(seed.x, seed.y + Math.sin(elapsed * 1.3 + seed.phase) * 0.05, seed.z);
        euler.set(0, 0, seed.angle + Math.sin(elapsed * 1.8 + seed.phase) * 0.12);
        quaternion.setFromEuler(euler);
        matrix.compose(position, quaternion, scaleVector);
        pennants.setMatrixAt(i, matrix);
      }
      pennants.instanceMatrix.needsUpdate = true;
      if (shipMesh) shipMesh.position.y = Math.sin(elapsed * 0.5) * 0.12;
      glitterMat.opacity = 0.36 + (Math.sin(elapsed * 0.8) * 0.5 + 0.5) * 0.2;
    },
  };
}
