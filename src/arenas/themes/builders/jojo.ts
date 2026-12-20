import {
  AdditiveBlending,
  BoxGeometry,
  BufferAttribute,
  CatmullRomCurve3,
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
  TorusGeometry,
  TubeGeometry,
  Vector3,
} from 'three';
import type { ThemeContext, ThemeRuntime } from '../contract';
import {
  addStaticBatch,
  confettiTexture,
  halftonePanelTexture,
  pointsFromPositions,
  softDotTexture,
  starGeometry,
  type BatchPart,
} from '../shared';

interface PanelSeed {
  x: number;
  y: number;
  z: number;
  rotY: number;
  rotZ: number;
  phase: number;
  scale: number;
}

interface ConfettiSeed {
  x: number;
  y: number;
  z: number;
  phase: number;
  speed: number;
  sway: number;
}

/**
 * Morioh night carnival: a Ferris wheel silhouette, street lamps and string
 * bulbs, floating halftone manga panels, stars and confetti against a
 * purple-pink sky.
 */
export function buildJoJo(context: ThemeContext): ThemeRuntime {
  const { root, resources, quality, rng } = context;

  const silhouetteMat = resources.standard('jojo-silhouette', '#221530', {
    roughness: 0.95,
    flatShading: true,
  });
  const goldMat = resources.basic('jojo-gold', '#ffd76a', {
    transparent: true,
    opacity: 0.92,
    blending: AdditiveBlending,
    depthWrite: false,
    side: DoubleSide,
    toneMapped: false,
    fog: false,
  });
  const glowTexture = softDotTexture(resources, 'jojo-glow');
  const silhouetteParts: BatchPart[] = [];
  const goldParts: BatchPart[] = [];

  const wheelX = -23;
  const wheelY = 1.8;
  const wheelZ = -38;
  const wheelRadius = 9.5;
  silhouetteParts.push({
    geometry: new TorusGeometry(wheelRadius, 0.22, 6, 36),
    material: silhouetteMat,
    position: [wheelX, wheelY, wheelZ],
  });
  silhouetteParts.push({
    geometry: new TorusGeometry(wheelRadius - 2.4, 0.12, 4, 28),
    material: silhouetteMat,
    position: [wheelX, wheelY, wheelZ],
  });
  for (let i = 0; i < 6; i++) {
    silhouetteParts.push({
      geometry: new BoxGeometry(wheelRadius * 2, 0.11, 0.1),
      material: silhouetteMat,
      position: [wheelX, wheelY, wheelZ - 0.05],
      rotation: [0, 0, (i / 6) * Math.PI],
    });
  }
  silhouetteParts.push({
    geometry: new CylinderGeometry(0.55, 0.55, 0.9, 10),
    material: silhouetteMat,
    position: [wheelX, wheelY, wheelZ],
    rotation: [Math.PI / 2, 0, 0],
  });
  for (const sx of [-1, 1]) {
    silhouetteParts.push({
      geometry: new BoxGeometry(0.36, 13, 0.36),
      material: silhouetteMat,
      position: [wheelX + sx * 4.6, wheelY - 6.4, wheelZ + 0.8],
      rotation: [0, 0, sx * 0.32],
    });
  }
  silhouetteParts.push({
    geometry: new BoxGeometry(12, 0.42, 0.8),
    material: silhouetteMat,
    position: [wheelX, wheelY - 12.5, wheelZ + 0.8],
  });

  const bulbPositions: number[] = [];
  for (let i = 0; i < 16; i++) {
    const angle = (i / 16) * Math.PI * 2;
    bulbPositions.push(
      wheelX + Math.cos(angle) * wheelRadius,
      wheelY + Math.sin(angle) * wheelRadius,
      wheelZ + 0.1,
    );
  }
  const lampGlowPositions: number[] = [];

  const addLamp = (x: number, z: number, baseY: number, height: number): void => {
    const top = baseY + height;
    silhouetteParts.push({
      geometry: new CylinderGeometry(0.2, 0.32, 0.4, 8),
      material: silhouetteMat,
      position: [x, baseY + 0.2, z],
    });
    silhouetteParts.push({
      geometry: new CylinderGeometry(0.13, 0.2, height, 6),
      material: silhouetteMat,
      position: [x, baseY + height * 0.5, z],
    });
    silhouetteParts.push({
      geometry: new BoxGeometry(1.5, 0.14, 0.14),
      material: silhouetteMat,
      position: [x + 0.35, top - 0.2, z],
    });
    silhouetteParts.push({
      geometry: new BoxGeometry(0.72, 1.0, 0.72),
      material: silhouetteMat,
      position: [x + 0.9, top + 0.15, z],
    });
    silhouetteParts.push({
      geometry: new ConeGeometry(0.62, 0.42, 4),
      material: silhouetteMat,
      position: [x + 0.9, top + 0.86, z],
      rotation: [0, Math.PI / 4, 0],
    });
    lampGlowPositions.push(x + 0.9, top + 0.18, z);
  };

  addLamp(-13, -12, -3, 8.4);
  addLamp(14.5, -13, -4, 9.2);
  addLamp(-10, -17, -5, 10.2);

  // String light wire and bulbs across the back of the stage.
  const wirePoints: Vector3[] = [];
  for (let i = 0; i <= 12; i++) {
    const t = i / 12;
    wirePoints.push(new Vector3(-22 + 44 * t, 8.4 - Math.sin(t * Math.PI) * 1.1, -19));
  }
  const wireCurve = new CatmullRomCurve3(wirePoints);
  silhouetteParts.push({
    geometry: new TubeGeometry(wireCurve, 32, 0.02, 4, false),
    material: silhouetteMat,
  });
  for (let i = 0; i < 14; i++) {
    const t = (i + 0.5) / 14;
    bulbPositions.push(-22 + 44 * t, 8.4 - Math.sin(t * Math.PI) * 1.1 - 0.15, -19);
  }

  // Big top silhouette on the opposite side from the wheel.
  silhouetteParts.push({
    geometry: new BoxGeometry(16, 6, 10),
    material: silhouetteMat,
    position: [25, -5, -36],
  });
  silhouetteParts.push({
    geometry: new ConeGeometry(11, 6, 8),
    material: resources.standard('jojo-tent-roof', '#b23a83', {
      roughness: 0.8,
      flatShading: true,
      emissive: '#4a1237',
      emissiveIntensity: 0.6,
    }),
    position: [25, 1, -36],
  });
  goldParts.push({
    geometry: new TorusGeometry(10.6, 0.12, 4, 8),
    material: goldMat,
    position: [25, -1.9, -36],
    rotation: [Math.PI / 2, 0, 0],
  });
  goldParts.push({
    geometry: starGeometry(1.4, 0.6, 5),
    material: goldMat,
    position: [25, 4.8, -36],
  });

  // Floating stars balance the panel clusters.
  const stars: readonly [number, number, number, number][] = [
    [-12, 11, -26, 1.1],
    [11, 12, -30, 0.9],
    [-8, 3.2, -18, 0.65],
    [9, 5.5, -14, 0.55],
  ];
  for (const [x, y, z, scale] of stars) {
    goldParts.push({
      geometry: starGeometry(1.5, 0.62, 5),
      material: goldMat,
      position: [x, y, z],
      rotation: [0, 0, 0.3],
      scale,
    });
  }

  // Tram wires and lamps merge into one silhouette draw call.
  addStaticBatch(root, silhouetteParts);
  addStaticBatch(root, goldParts);

  const bulbs = pointsFromPositions(
    new Float32Array(bulbPositions),
    resources.material(
      'jojo-bulb',
      () =>
        new PointsMaterial({
          map: glowTexture,
          color: '#ffd98a',
          size: 0.4,
          transparent: true,
          opacity: 0.9,
          blending: AdditiveBlending,
          depthWrite: false,
          toneMapped: false,
          sizeAttenuation: true,
        }),
    ),
  );
  root.add(bulbs);
  const lampGlows = pointsFromPositions(
    new Float32Array(lampGlowPositions),
    resources.material(
      'jojo-lamp',
      () =>
        new PointsMaterial({
          map: glowTexture,
          color: '#ffb45f',
          size: 1.1,
          transparent: true,
          opacity: 0.9,
          blending: AdditiveBlending,
          depthWrite: false,
          toneMapped: false,
          sizeAttenuation: true,
        }),
    ),
  );
  root.add(lampGlows);

  const panelTexture = halftonePanelTexture(resources, 'jojo-panel');
  const panelMat = resources.basic('jojo-panel-mat', '#ffffff', {
    map: panelTexture,
    transparent: true,
    alphaTest: 0.05,
    side: DoubleSide,
    toneMapped: false,
  });
  const panelSeeds: PanelSeed[] = [
    { x: -17, y: 6.5, z: -15, rotY: 0.3, rotZ: 0.06, phase: 0.4, scale: 1.15 },
    { x: -21, y: 9.5, z: -26, rotY: 0.45, rotZ: -0.08, phase: 1.9, scale: 1.4 },
    { x: -12.5, y: 3.4, z: -11, rotY: 0.2, rotZ: 0.04, phase: 3.1, scale: 0.8 },
    { x: 17, y: 7, z: -18, rotY: -0.35, rotZ: 0.05, phase: 0.9, scale: 1.2 },
    { x: 21, y: 4.8, z: -28, rotY: -0.5, rotZ: -0.06, phase: 2.5, scale: 1.5 },
    { x: 13, y: 10, z: -23, rotY: -0.25, rotZ: 0.08, phase: 4.2, scale: 0.95 },
    { x: 15.5, y: 2.8, z: -12, rotY: -0.18, rotZ: -0.03, phase: 5.4, scale: 0.75 },
  ];
  const panels = new InstancedMesh(new PlaneGeometry(2.7, 3.4), panelMat, panelSeeds.length);
  panels.instanceMatrix.setUsage(DynamicDrawUsage);
  panels.frustumCulled = false;
  root.add(panels);
  const panelTints = ['#fff1dc', '#ffd9e8', '#e9ddff', '#ffe9c9'];
  for (let i = 0; i < panelSeeds.length; i++) {
    panels.setColorAt(i, new Color(panelTints[i % panelTints.length]));
  }
  if (panels.instanceColor) panels.instanceColor.needsUpdate = true;

  const confettiCount = Math.max(80, Math.round(156 * quality.particleScale));
  const confettiPositions = new Float32Array(confettiCount * 3);
  const confettiColors = new Float32Array(confettiCount * 3);
  const confettiSeeds: ConfettiSeed[] = [];
  const palette = ['#ff4f9a', '#ffd76a', '#fff1dc', '#a56bff', '#63d8ff'];
  const temporaryColor = new Color();
  for (let i = 0; i < confettiCount; i++) {
    confettiSeeds.push({
      x: rng.range(-24, 24),
      y: rng.range(0, 14),
      z: rng.range(-22, 8),
      phase: rng.range(0, Math.PI * 2),
      speed: rng.range(0.27, 0.75),
      sway: rng.range(0.4, 1.6),
    });
    temporaryColor.set(palette[i % palette.length]);
    confettiColors[i * 3] = temporaryColor.r;
    confettiColors[i * 3 + 1] = temporaryColor.g;
    confettiColors[i * 3 + 2] = temporaryColor.b;
  }
  const confettiMat = resources.material(
    'jojo-confetti',
    () =>
      new PointsMaterial({
        map: confettiTexture(resources, 'jojo-confetti-tex'),
        size: 0.48,
        vertexColors: true,
        transparent: true,
        opacity: 0.92,
        depthWrite: false,
        toneMapped: false,
        sizeAttenuation: true,
      }),
  );
  const confetti = pointsFromPositions(confettiPositions, confettiMat);
  confetti.geometry.setAttribute('color', new BufferAttribute(confettiColors, 3));
  root.add(confetti);

  const matrix = new Matrix4();
  const quaternion = new Quaternion();
  const euler = new Euler();
  const position = new Vector3();
  const scaleVector = new Vector3();

  return {
    update(_dt, elapsed) {
      for (let i = 0; i < panelSeeds.length; i++) {
        const seed = panelSeeds[i];
        position.set(seed.x, seed.y + Math.sin(elapsed * 0.5 + seed.phase) * 0.38, seed.z);
        euler.set(0, seed.rotY + Math.sin(elapsed * 0.35 + seed.phase) * 0.06, seed.rotZ + Math.sin(elapsed * 0.7 + seed.phase) * 0.05);
        quaternion.setFromEuler(euler);
        scaleVector.setScalar(seed.scale);
        matrix.compose(position, quaternion, scaleVector);
        panels.setMatrixAt(i, matrix);
      }
      panels.instanceMatrix.needsUpdate = true;

      for (let i = 0; i < confettiCount; i++) {
        const seed = confettiSeeds[i];
        const y = ((seed.y - elapsed * seed.speed) % 14 + 14) % 14 - 1;
        confettiPositions[i * 3] = seed.x + Math.sin(elapsed * 0.9 + seed.phase) * seed.sway;
        confettiPositions[i * 3 + 1] = y;
        confettiPositions[i * 3 + 2] = seed.z + Math.cos(elapsed * 0.6 + seed.phase) * seed.sway * 0.5;
      }
      confetti.geometry.getAttribute('position').needsUpdate = true;

      const bulbMat = bulbs.material as PointsMaterial;
      const lampMat = lampGlows.material as PointsMaterial;
      bulbMat.opacity = 0.78 + (Math.sin(elapsed * 2.1) * 0.5 + 0.5) * 0.18;
      lampMat.opacity = 0.72 + (Math.sin(elapsed * 1.7 + 2.2) * 0.5 + 0.5) * 0.2;
    },
  };
}
