import {
  AdditiveBlending,
  BackSide,
  BoxGeometry,
  BufferGeometry,
  CircleGeometry,
  Color,
  ConeGeometry,
  CylinderGeometry,
  DirectionalLight,
  DoubleSide,
  Fog,
  Group,
  HemisphereLight,
  IcosahedronGeometry,
  InstancedMesh,
  LatheGeometry,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  type Light,
  Euler,
  DynamicDrawUsage,
  IUniform,
  Object3D,
  PlaneGeometry,
  PointLight,
  Quaternion,
  RingGeometry,
  Scene,
  ShaderMaterial,
  SphereGeometry,
  Sprite,
  SpriteMaterial,
  SRGBColorSpace,
  TorusGeometry,
  TubeGeometry,
  Vector2,
  Vector3,
  type Texture,
} from 'three';
import { CatmullRomCurve3 } from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { applyInk, createBrushTexture, type InkBinding } from '@xymeow/three-anime-style';
import type { QualityPreset } from '../core/Settings';
import { Rng } from '../core/Rng';
import {
  createBannerTexture,
  createFloorTexture,
  createGlowTexture,
  createPetalTexture,
  createSigilTexture,
  createStoneTexture,
  createWoodTexture,
} from './textures';

export interface BreakableLantern {
  group: Group;
  x: number;
  z: number;
  radius: number;
  broken: boolean;
  height: number;
}

interface BannerCloth {
  mesh: Mesh;
  baseRotation: number;
  phase: number;
}

interface Petal {
  baseX: number;
  baseY: number;
  baseZ: number;
  speed: number;
  swing: number;
  phase: number;
  size: number;
}

const SKY_VERT = /* glsl */ `
  varying vec3 vDir;
  void main() {
    vDir = normalize(position);
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const SKY_FRAG = /* glsl */ `
  precision highp float;
  varying vec3 vDir;
  uniform float uTime;
  uniform vec3 uTop;
  uniform vec3 uMid;
  uniform vec3 uHorizon;
  uniform vec3 uSunColor;
  uniform vec3 uSunDir;

  float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
  float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
  }
  float fbm(vec2 p) {
    float v = 0.0; float a = 0.5;
    for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.03 + vec2(13.7, 7.1); a *= 0.5; }
    return v;
  }

  void main() {
    vec3 rd = normalize(vDir);
    float h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 col = mix(uHorizon, uMid, smoothstep(0.42, 0.68, h));
    col = mix(col, uTop, smoothstep(0.58, 0.98, h));

    // Low sun halo and disc, partially veiled by the cloud bands.
    float sd = dot(rd, normalize(uSunDir));
    float sunDisc = smoothstep(0.9985, 0.9996, sd);
    float sunHalo = pow(max(sd, 0.0), 48.0) * 0.6 + pow(max(sd, 0.0), 8.0) * 0.12;
    col += uSunColor * sunHalo;

    // Painterly, horizontally stretched cloud bands.
    vec2 skyUV = vec2(atan(rd.z, rd.x) * 1.35, rd.y * 4.2);
    float drift = uTime * 0.0035;
    float cloudA = fbm(skyUV * vec2(1.1, 2.6) + vec2(drift, 0.0));
    float cloudB = fbm(skyUV * vec2(2.2, 4.1) + vec2(drift * 1.7 + 8.2, 2.3));
    float cloudBand = smoothstep(0.48, 0.78, cloudA * 0.65 + cloudB * 0.45);
    cloudBand *= smoothstep(0.02, 0.18, rd.y) * (1.0 - smoothstep(0.58, 0.85, rd.y));
    vec3 cloudShadow = mix(vec3(0.22, 0.16, 0.29), vec3(0.72, 0.44, 0.48), smoothstep(0.0, 0.5, rd.y));
    vec3 cloudLight = mix(cloudShadow, vec3(1.0, 0.77, 0.58), pow(max(sd, 0.0), 3.0));
    col = mix(col, cloudLight, cloudBand * 0.66);

    // Thin high cirrus strokes.
    float cirrus = smoothstep(0.66, 0.9, fbm(skyUV * vec2(2.7, 8.0) + vec2(-drift * 0.6, 4.2)));
    cirrus *= smoothstep(0.42, 0.72, rd.y) * (1.0 - smoothstep(0.8, 0.98, rd.y));
    col = mix(col, vec3(1.0, 0.86, 0.74), cirrus * 0.16);

    // A few early stars.
    vec2 starUV = floor(vec2(atan(rd.z, rd.x) * 90.0, rd.y * 160.0));
    float star = step(0.9975, hash(starUV)) * smoothstep(0.45, 0.8, rd.y);
    star *= 0.5 + 0.5 * sin(uTime * 0.001 + hash(starUV) * 30.0);
    col += vec3(0.8, 0.86, 1.0) * star * 0.7;

    col += uSunColor * sunDisc * 1.5;
    col = mix(col, uHorizon, pow(1.0 - max(rd.y, 0.0), 12.0) * 0.25);
    gl_FragColor = vec4(col, 1.0);
  }
`;

const CLOUD_VERT = /* glsl */ `
  varying vec2 vUv;
  varying vec3 vWorld;
  void main() {
    vUv = uv;
    vec4 world = modelMatrix * vec4(position, 1.0);
    vWorld = world.xyz;
    gl_Position = projectionMatrix * viewMatrix * world;
  }
`;

const CLOUD_FRAG = /* glsl */ `
  precision highp float;
  varying vec2 vUv;
  varying vec3 vWorld;
  uniform float uTime;
  uniform vec3 uSunDir;
  uniform vec3 uWarm;
  uniform vec3 uCool;
  uniform vec3 uDeep;

  float hash(vec2 p) { return fract(sin(dot(p, vec2(269.5, 183.3))) * 43758.5453); }
  float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
  }
  float fbm(vec2 p) {
    float v = 0.0; float a = 0.52;
    for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.04 + vec2(11.7, 3.1); a *= 0.5; }
    return v;
  }
  void main() {
    vec2 p = vWorld.xz * 0.035;
    float t = uTime * 0.004;
    float n = fbm(p + vec2(t, t * 0.35));
    float n2 = fbm(p * 2.3 - vec2(t * 1.4, -t * 0.2));
    float cloud = smoothstep(0.38, 0.72, n * 0.7 + n2 * 0.4);
    float distanceFade = smoothstep(170.0, 10.0, length(vWorld.xz));
    float sun = pow(max(dot(normalize(vec3(vWorld.x - 0.0, 7.0, vWorld.z + 20.0)), normalize(uSunDir)), 0.0), 5.0);
    vec3 col = mix(uCool, uWarm, cloud * 0.8 + sun * 0.25);
    col = mix(col, uDeep, (1.0 - cloud) * 0.6);
    col += uWarm * sun * 0.5;
    // Broad ink contour strokes in the cloud valleys.
    float contour = smoothstep(0.94, 1.0, 1.0 - abs(n2 - 0.52) * 14.0);
    col = mix(col, uDeep * 0.7, contour * 0.16);
    gl_FragColor = vec4(col, 1.0);
  }
`;

export class CelestialArena {
  readonly root = new Group();
  readonly scenery = new Group();
  readonly fx = new Group();
  readonly skyGroup = new Group();
  readonly breakables: BreakableLantern[] = [];
  readonly light: DirectionalLight;
  readonly hemi: HemisphereLight;
  readonly quality: QualityPreset;
  readonly scene: Scene;
  readonly particleBudget: number;
  private ink: InkBinding | null = null;
  private sky: Mesh;
  private skyUniforms: Record<string, IUniform>;
  private cloudUniforms: Record<string, IUniform>;
  private cloudSea: Mesh;
  private secondCloud: Mesh;
  private petals!: InstancedMesh;
  private petalData: Petal[] = [];
  private banners: BannerCloth[] = [];
  private birds!: Group;
  private embers: Sprite[] = [];
  private lanternGlows: Sprite[] = [];
  private bellGroup!: Group;
  private bellSwing = 0;
  private bellVelocity = 0;
  private elapsed = 0;
  private readonly rng = new Rng(0xa2e7_5011);
  private readonly textures: Texture[] = [];
  private materialCache = new Map<string, MeshStandardMaterial>();
  private readonly dust: Sprite[] = [];
  private animationScale = 1;
  /** Scene-level lights this arena installed; removed again on dispose. */
  private readonly sceneLights: Light[] = [];
  /** Fog this arena installed, so dispose can restore whatever it replaced. */
  private readonly ownFog: Fog;
  private readonly savedFog: Scene['fog'];

  constructor(scene: Scene, quality: QualityPreset, budget = 1) {
    this.scene = scene;
    this.quality = quality;
    this.particleBudget = budget;
    this.root.name = 'celestial-torii';
    scene.add(this.root);
    this.savedFog = scene.fog;
    this.ownFog = new Fog(new Color('#3a304f'), 38, 128);
    scene.fog = this.ownFog;
    this.root.add(this.scenery, this.fx, this.skyGroup);

    this.hemi = new HemisphereLight(0xaab8ff, 0x4c3040, 0.85);
    scene.add(this.hemi);
    this.sceneLights.push(this.hemi);
    this.light = new DirectionalLight(0xffd0a3, 2.6);
    this.light.position.set(8, 16, 9);
    this.light.castShadow = quality.shadowMap > 0;
    this.light.shadow.mapSize.set(quality.shadowMap || 512, quality.shadowMap || 512);
    this.light.shadow.camera.left = -20;
    this.light.shadow.camera.right = 20;
    this.light.shadow.camera.top = 22;
    this.light.shadow.camera.bottom = -10;
    this.light.shadow.camera.near = 1;
    this.light.shadow.camera.far = 55;
    this.light.shadow.bias = -0.0004;
    this.light.shadow.normalBias = 0.035;
    scene.add(this.light);
    this.sceneLights.push(this.light);
    const fill = new DirectionalLight(0x7a88ff, 0.85);
    fill.position.set(-10, 8, -8);
    scene.add(fill);
    this.sceneLights.push(fill);
    const rim = new DirectionalLight(0xff8c5a, 0.55);
    rim.position.set(-2, 3, 14);
    scene.add(rim);
    this.sceneLights.push(rim);

    this.skyUniforms = {
      uTime: { value: 0 },
      uTop: { value: new Color('#1a1938') },
      uMid: { value: new Color('#5a466f') },
      uHorizon: { value: new Color('#f3a466') },
      uSunColor: { value: new Color('#fff0c3') },
      uSunDir: { value: new Vector3(-0.12, 0.12, -1).normalize() },
    };
    const skyGeo = new SphereGeometry(180, 40, 24);
    this.sky = new Mesh(
      skyGeo,
      new ShaderMaterial({
        vertexShader: SKY_VERT,
        fragmentShader: SKY_FRAG,
        uniforms: this.skyUniforms,
        side: BackSide,
        depthWrite: false,
        fog: false,
      }),
    );
    this.sky.name = 'sky-dome';
    this.sky.renderOrder = -1000;
    this.sky.frustumCulled = false;
    this.skyGroup.add(this.sky);

    this.cloudUniforms = {
      uTime: { value: 0 },
      uSunDir: { value: this.skyUniforms.uSunDir.value },
      uWarm: { value: new Color('#ffd9b7') },
      uCool: { value: new Color('#b6a4c8') },
      uDeep: { value: new Color('#55466d') },
    };
    const cloudMat = new ShaderMaterial({
      vertexShader: CLOUD_VERT,
      fragmentShader: CLOUD_FRAG,
      uniforms: this.cloudUniforms,
      fog: false,
    });
    this.cloudSea = new Mesh(new PlaneGeometry(520, 520, 1, 1), cloudMat);
    this.cloudSea.rotation.x = -Math.PI / 2;
    this.cloudSea.position.y = -19;
    this.cloudSea.frustumCulled = false;
    this.root.add(this.cloudSea);
    this.secondCloud = new Mesh(new PlaneGeometry(420, 420, 1, 1), cloudMat);
    this.secondCloud.rotation.x = -Math.PI / 2;
    this.secondCloud.position.y = -14;
    this.root.add(this.secondCloud);

    this.buildLightingProps();
    this.buildStage();
    this.buildTorii();
    this.buildShrines();
    this.buildLanterns();
    this.buildBanners();
    this.buildFloatingRocks();
    this.buildBell();
    this.buildParticles();

    try {
      const brush = createBrushTexture(0x51c7);
      this.textures.push(brush);
      this.ink = applyInk(this.scenery, {
        thresholds: [0.38, 0.74],
        shadow: '#40355b',
        mid: '#a394b4',
        light: '#ffe9cb',
        paint: {
          map: brush,
          strength: 0.5,
          scale: 0.22,
          select: (mesh) => mesh.userData.painted === true,
        },
      });
    } catch (error) {
      console.warn('[Arena] Ink conversion skipped', error);
    }

    this.root.traverse((child) => {
      const mesh = child as Mesh;
      if (mesh.isMesh) {
        mesh.castShadow = quality.shadowMap > 0 && (mesh.userData.castShadow ?? true);
        mesh.receiveShadow = true;
      }
    });
    this.sky.castShadow = false;
    this.cloudSea.castShadow = false;
    this.secondCloud.castShadow = false;

    this.animationScale = quality.terrainDetail < 0.6 ? 0.5 : 1;
  }

  private material(key: 'stone' | 'wood' | 'vermillion' | 'roof' | 'gold' | 'dark' | 'moss'): MeshStandardMaterial {
    let mat = this.materialCache.get(key);
    if (mat) return mat;
    if (key === 'stone') {
      const texture = createStoneTexture();
      this.textures.push(texture);
      mat = new MeshStandardMaterial({ map: texture, color: '#b4a8b0', roughness: 0.94, metalness: 0 });
    } else if (key === 'wood') {
      const texture = createWoodTexture();
      this.textures.push(texture);
      mat = new MeshStandardMaterial({ map: texture, color: '#c47b55', roughness: 0.82 });
    } else if (key === 'vermillion') {
      mat = new MeshStandardMaterial({ color: '#b9492f', roughness: 0.7 });
    } else if (key === 'roof') {
      mat = new MeshStandardMaterial({ color: '#283f45', roughness: 0.78 });
    } else if (key === 'gold') {
      mat = new MeshStandardMaterial({ color: '#d5a44a', roughness: 0.42, metalness: 0.55 });
    } else if (key === 'moss') {
      mat = new MeshStandardMaterial({ color: '#577052', roughness: 0.95 });
    } else {
      mat = new MeshStandardMaterial({ color: '#2c2839', roughness: 0.92 });
    }
    mat.userData.painted = key === 'stone' || key === 'wood' || key === 'roof';
    this.materialCache.set(key, mat);
    return mat;
  }

  private add(
    parent: Object3D,
    geometry: BufferGeometry,
    material: MeshStandardMaterial | MeshBasicMaterial,
    position?: [number, number, number],
    rotation?: [number, number, number],
    scale?: [number, number, number],
  ): Mesh {
    const mesh = new Mesh(geometry, material);
    if (position) mesh.position.set(...position);
    if (rotation) mesh.rotation.set(...rotation);
    if (scale) mesh.scale.set(...scale);
    parent.add(mesh);
    return mesh;
  }

  private buildLightingProps(): void {
    const warm = new PointLight('#ffbd7a', 2.2, 18, 2);
    warm.position.set(0, 4.5, -7);
    this.root.add(warm);
    const front = new PointLight('#ffd7b0', 2.2, 30, 2);
    front.position.set(0, 4.2, 9.5);
    this.root.add(front);
  }

  private buildStage(): void {
    const stage = new Group();
    stage.name = 'stage';
    this.scenery.add(stage);
    const floorTex = createFloorTexture(1024);
    this.textures.push(floorTex);
    const floorMat = new MeshStandardMaterial({ map: floorTex, color: '#b9a8ad', roughness: 0.88 });
    floorMat.userData.painted = true;
    const top = this.add(
      stage,
      new CircleGeometry(1, 72),
      floorMat,
      [0, 0.015, 0],
      [-Math.PI / 2, 0, 0],
      [14.4, 7.2, 1],
    );
    top.receiveShadow = true;
    top.userData.painted = true;

    const sideMat = this.material('stone');
    const side = this.add(stage, new CylinderGeometry(14.5, 12.8, 2.1, 56, 1, false), sideMat, [0, -1.06, 0], [0, 0, 0], [1, 1, 0.52]);
    side.castShadow = false;
    // Heavy cliff underside made of faceted strata.
    for (let i = 0; i < 10; i++) {
      const a = (i / 10) * Math.PI * 2 + this.rng.range(-0.14, 0.14);
      const r = this.rng.range(7.8, 12.5);
      const geo = new IcosahedronGeometry(this.rng.range(1.7, 3.2), 0);
      distort(geo, this.rng, 0.35);
      const mesh = this.add(
        stage,
        geo,
        this.material(i % 3 === 0 ? 'dark' : 'stone'),
        [Math.cos(a) * r, -2.1 - this.rng.range(0.4, 1.8), Math.sin(a) * r * 0.56],
        [this.rng.range(0, 3.14), this.rng.range(0, 3.14), 0],
        [1.2, this.rng.range(0.6, 1.2), 1],
      );
      mesh.castShadow = false;
      mesh.userData.painted = true;
    }

    const rim = this.add(
      stage,
      new TorusGeometry(14.42, 0.2, 8, 80),
      this.material('dark'),
      [0, 0.08, 0],
      [-Math.PI / 2, 0, 0],
      [1, 0.5, 1],
    );
    rim.castShadow = false;

    // Inlaid solar seals and radial tick marks.
    const inlayGold = new MeshBasicMaterial({ color: '#e8b963', transparent: true, opacity: 0.5, depthWrite: false, toneMapped: false });
    const ringGeo = new RingGeometry(5.25, 5.34, 80);
    this.add(stage, ringGeo, inlayGold, [0, 0.025, 0], [-Math.PI / 2, 0, 0], [1, 0.5, 1]);
    const ring2 = new RingGeometry(7.6, 7.66, 80);
    this.add(stage, ring2, inlayGold, [0, 0.024, 0], [-Math.PI / 2, 0, 0], [1, 0.5, 1]);
    const sigilTex = createSigilTexture('sun', '#f0c575');
    this.textures.push(sigilTex);
    const sigil = new MeshBasicMaterial({ map: sigilTex, transparent: true, opacity: 0.17, depthWrite: false, toneMapped: false, side: DoubleSide });
    this.add(stage, new PlaneGeometry(7, 7), sigil, [0, 0.03, 0], [-Math.PI / 2, 0, 0]);
    for (let i = 0; i < 16; i++) {
      const angle = (i / 16) * Math.PI * 2;
      const tick = new BoxGeometry(0.035, 0.012, 0.32);
      this.add(stage, tick, inlayGold, [Math.cos(angle) * 8.35, 0.028, Math.sin(angle) * 8.35 * 0.5], [0, -angle, 0]);
    }

    // Edge moss and grass.
    const grassParts: BufferGeometry[] = [];
    for (let i = 0; i < 26; i++) {
      const a = (i / 26) * Math.PI * 2 + this.rng.range(-0.1, 0.1);
      const px = Math.cos(a) * this.rng.range(11.6, 13.8);
      const pz = Math.sin(a) * this.rng.range(5.8, 6.9);
      for (let j = 0; j < 3; j++) {
        const geo = new ConeGeometry(0.03, this.rng.range(0.18, 0.38), 3);
        geo.translate(px + this.rng.range(-0.2, 0.2), 0.1, pz + this.rng.range(-0.2, 0.2));
        grassParts.push(geo);
      }
    }
    const grassGeo = mergeGeometries(grassParts, false);
    if (grassGeo) this.add(stage, grassGeo, this.material('moss'), [0, 0, 0]);
    for (const geo of grassParts) geo.dispose();

    // Stone procession steps off the back.
    for (let i = 0; i < 4; i++) {
      this.add(stage, new BoxGeometry(6.6 - i * 0.3, 0.28, 1.1), this.material('stone'), [0, -0.2 - i * 0.25, -8.3 - i * 1.05]);
    }
  }

  private buildTorii(): void {
    const torii = new Group();
    torii.position.set(0, -0.8, -10.2);
    torii.name = 'grand-torii';
    this.scenery.add(torii);
    const red = this.material('vermillion');
    const dark = this.material('dark');
    const gold = this.material('gold');
    for (const sx of [-1, 1]) {
      const pillar = this.add(torii, new CylinderGeometry(0.34, 0.46, 8.2, 12), red, [sx * 2.6, 4.1, 0]);
      pillar.rotation.z = sx * 0.03;
      this.add(torii, new CylinderGeometry(0.55, 0.62, 0.5, 12), dark, [sx * 2.6, 0.25, 0]);
      this.add(torii, new TorusGeometry(0.47, 0.07, 6, 14), gold, [sx * 2.6, 5.3, 0], [Math.PI / 2, 0, 0]);
    }
    this.add(torii, new BoxGeometry(6.8, 0.4, 0.55), red, [0, 5.6, 0]);
    this.add(torii, new BoxGeometry(8.4, 0.45, 0.8), red, [0, 7.8, 0]);
    this.add(torii, new BoxGeometry(9.2, 0.28, 1.05), dark, [0, 8.15, 0]);
    for (const sx of [-1, 1]) {
      const tip = this.add(torii, new BoxGeometry(1.4, 0.24, 0.95), dark, [sx * 4.7, 8.38, 0]);
      tip.rotation.z = sx * 0.16;
    }
    // Plaque with an original solar sigil.
    this.add(torii, new BoxGeometry(1.3, 1.15, 0.2), dark, [0, 6.62, 0.38]);
    const sigilTex = createSigilTexture('sun', '#e6bd6a');
    this.textures.push(sigilTex);
    const sigilMat = new MeshBasicMaterial({ map: sigilTex, transparent: true, toneMapped: false, depthWrite: false });
    this.add(torii, new PlaneGeometry(1.0, 1.0), sigilMat, [0, 6.62, 0.495]);

    // Shimenawa rope with folded paper.
    const ropePoints: Vector3[] = [];
    for (let i = 0; i <= 16; i++) {
      const t = i / 16;
      ropePoints.push(new Vector3(-3.1 + t * 6.2, 5.15 - Math.sin(t * Math.PI) * 0.5, 0.35));
    }
    const ropeCurve = new CatmullRomCurve3(ropePoints);
    const rope = this.add(torii, new TubeGeometry(ropeCurve, 24, 0.055, 5, false), this.material('gold'));
    rope.userData.painted = false;
    const paperMat = new MeshBasicMaterial({ color: '#f5eedc', side: DoubleSide });
    for (let i = 0; i < 5; i++) {
      const x = -2.4 + i * 1.2;
      const y = 5.15 - Math.sin(((x + 3.1) / 6.2) * Math.PI) * 0.5 - 0.38;
      const paper = this.add(torii, new PlaneGeometry(0.22, 0.5), paperMat, [x, y, 0.37], [0, 0, (i % 2 === 0 ? 1 : -1) * 0.06]);
      paper.userData.castShadow = false;
    }

    // A second, smaller gate for depth.
    const small = new Group();
    small.position.set(17, -2.2, -17);
    small.scale.setScalar(0.72);
    small.rotation.y = -0.16;
    this.scenery.add(small);
    for (const sx of [-1, 1]) {
      this.add(small, new CylinderGeometry(0.28, 0.34, 5.4, 10), red, [sx * 2.2, 2.7, 0]);
    }
    this.add(small, new BoxGeometry(6.1, 0.36, 0.4), red, [0, 4.4, 0]);
    this.add(small, new BoxGeometry(6.8, 0.3, 0.6), dark, [0, 5.25, 0]);
  }

  private buildShrines(): void {
    const buildPagoda = (x: number, z: number, scale: number, rotation: number) => {
      const g = new Group();
      g.position.set(x, -3.6, z);
      g.rotation.y = rotation;
      g.scale.setScalar(scale);
      this.scenery.add(g);
      const wood = this.material('wood');
      const roof = this.material('roof');
      const dark = this.material('dark');
      const gold = this.material('gold');
      this.add(g, new BoxGeometry(8, 1.8, 6), this.material('stone'), [0, -0.6, 0]);
      for (let tier = 0; tier < 3; tier++) {
        const y = 1.0 + tier * 3.2;
        const width = 6.2 - tier * 0.9;
        this.add(g, new BoxGeometry(width, 2.1, width * 0.72), wood, [0, y, 0]);
        // Curved eaves approximated with a shallow cone and lifted tips.
        const roofMesh = this.add(g, new CylinderGeometry(0.1, width * 0.95, 1.05, 4, 1, false), roof, [0, y + 1.55, 0], [0, Math.PI / 4, 0], [1, 1, 0.74]);
        roofMesh.rotation.y = Math.PI / 4;
        this.add(g, new BoxGeometry(width * 1.25, 0.13, width * 0.94), dark, [0, y + 2.02, 0]);
        this.add(g, new BoxGeometry(width * 1.08, 0.07, width * 0.82), gold, [0, y + 1.98, 0]);
        const windowMat = new MeshBasicMaterial({ color: '#ffc177', transparent: true, opacity: 0.86, toneMapped: false });
        for (const sx of [-1, 1]) {
          this.add(g, new PlaneGeometry(0.5, 0.72), windowMat, [sx * (width * 0.32), y + 0.1, width * 0.365]);
        }
        this.add(g, new BoxGeometry(0.08, 0.02, 0.08), gold, [0, y + 2.15 + tier * 0.05, 0]);
      }
      // Top finial.
      this.add(g, new CylinderGeometry(0.08, 0.14, 3.2, 8), gold, [0, 10.3, 0]);
      for (let i = 0; i < 3; i++) {
        this.add(g, new TorusGeometry(0.55 - i * 0.12, 0.035, 5, 14), gold, [0, 9.4 + i * 0.4, 0], [Math.PI / 2, 0, 0]);
      }
      // Hanging lanterns.
      for (const sx of [-1, 1]) {
        const warm = new MeshBasicMaterial({ color: '#ffb45f', transparent: true, opacity: 0.9, toneMapped: false });
        this.add(g, new SphereGeometry(0.4, 10, 8), warm, [sx * 3.7, 2.2, 1.9]);
        this.add(g, new CylinderGeometry(0.012, 0.012, 2.1, 4), dark, [sx * 3.7, 3.4, 1.9]);
      }
      return g;
    };
    buildPagoda(-19, -23, 1.1, 0.22);
    buildPagoda(22, -28, 1.25, -0.32);

    // Remote mountain silhouettes, deliberately out of focus.
    const ridgeMat = new MeshStandardMaterial({ color: '#493d5d', roughness: 1 });
    for (let i = 0; i < 9; i++) {
      const x = -70 + i * 18 + this.rng.range(-4, 4);
      const z = -60 - this.rng.range(0, 25);
      const h = this.rng.range(14, 35);
      const ridge = new Mesh(new ConeGeometry(this.rng.range(11, 23), h, 5), ridgeMat);
      ridge.position.set(x, -20 + h * 0.4, z);
      ridge.rotation.y = this.rng.range(0, Math.PI);
      this.scenery.add(ridge);
      ridge.castShadow = false;
    }
  }

  private buildLanterns(): void {
    const placements: Array<[number, number, number]> = [
      [-7.2, -2.2, 1],
      [7.2, -2.2, 1],
      [-10.1, 1.2, 0.92],
      [10.1, 1.2, 0.92],
    ];
    const glowTex = createGlowTexture('#ffc983');
    this.textures.push(glowTex);
    for (const [x, z, scale] of placements) {
      const group = new Group();
      group.position.set(x, 0, z);
      group.scale.setScalar(scale);
      group.name = `stone-lantern-${this.breakables.length + 1}`;
      this.scenery.add(group);
      const stone = this.material('stone');
      const dark = this.material('dark');
      this.add(group, new CylinderGeometry(0.42, 0.5, 0.28, 8), dark, [0, 0.14, 0]);
      this.add(group, new CylinderGeometry(0.22, 0.28, 1.45, 8), stone, [0, 1.0, 0]);
      this.add(group, new TorusGeometry(0.3, 0.055, 5, 10), dark, [0, 1.72, 0], [Math.PI / 2, 0, 0]);
      this.add(group, new BoxGeometry(0.8, 0.62, 0.8), stone, [0, 2.0, 0]);
      const windowMat = new MeshBasicMaterial({ color: '#ffd08a', transparent: true, opacity: 0.95, toneMapped: false });
      for (const sx of [-1, 1]) {
        this.add(group, new PlaneGeometry(0.34, 0.36), windowMat, [sx * 0.403, 2.01, 0], [0, Math.PI / 2, 0]);
        this.add(group, new PlaneGeometry(0.34, 0.36), windowMat, [0, 2.01, sx * 0.403], [0, sx > 0 ? 0 : Math.PI, 0]);
      }
      const roof = this.add(group, new ConeGeometry(0.72, 0.42, 4), dark, [0, 2.5, 0], [0, Math.PI / 4, 0]);
      roof.scale.z = 0.85;
      this.add(group, new SphereGeometry(0.09, 8, 6), this.material('gold'), [0, 2.77, 0]);
      const glow = new Sprite(new SpriteMaterial({ map: glowTex, color: '#ffb664', transparent: true, opacity: 0.4, blending: AdditiveBlending, depthWrite: false, toneMapped: false }));
      glow.position.set(0, 2.02, 0.43);
      glow.scale.setScalar(1.0);
      group.add(glow);
      this.lanternGlows.push(glow);
      this.breakables.push({ group, x, z, radius: 0.95, broken: false, height: 2.85 });
    }
  }

  private buildBanners(): void {
    const data: Array<{ x: number; z: number; side: 'sun' | 'void' }> = [
      { x: -11.6, z: -4.4, side: 'sun' },
      { x: 11.6, z: -4.2, side: 'void' },
    ];
    for (const item of data) {
      const pole = new Group();
      pole.position.set(item.x, 0, item.z);
      this.scenery.add(pole);
      this.add(pole, new CylinderGeometry(0.07, 0.09, 6.4, 8), this.material('dark'), [0, 3.2, 0]);
      this.add(pole, new BoxGeometry(1.6, 0.08, 0.08), this.material('dark'), [0.75, 6.2, 0]);
      const tex = createBannerTexture(item.side);
      this.textures.push(tex);
      const mat = new MeshStandardMaterial({ map: tex, side: DoubleSide, roughness: 0.9 });
      const banner = this.add(pole, new PlaneGeometry(1.35, 4.0, 1, 6), mat, [0.42, 4.05, 0.025], [0, 0, 0.02]);
      banner.castShadow = false;
      this.banners.push({ mesh: banner, baseRotation: 0.02, phase: this.rng.range(0, Math.PI * 2) });
    }
  }

  private buildFloatingRocks(): void {
    for (let i = 0; i < 8; i++) {
      const angle = (i / 8) * Math.PI * 2 + this.rng.range(-0.3, 0.3);
      const radius = this.rng.range(17, 29);
      const geo = new IcosahedronGeometry(this.rng.range(1.1, 3.0), 1);
      distort(geo, this.rng, 0.24);
      const rock = new Mesh(geo, this.material(i % 3 === 0 ? 'moss' : 'stone'));
      rock.position.set(Math.cos(angle) * radius, this.rng.range(-14, -5), Math.sin(angle) * radius * 0.75);
      rock.rotation.set(this.rng.range(0, 3.14), this.rng.range(0, 3.14), this.rng.range(0, 3.14));
      rock.castShadow = true;
      this.scenery.add(rock);
      this.add(rock, new ConeGeometry(0.12, 0.52, 3), this.material('moss'), [0, 0.15, 0]);
    }
    // Distant birds periodically cross the sun.
    this.birds = new Group();
    this.fx.add(this.birds);
    const birdMat = new MeshBasicMaterial({ color: '#1b1730', side: DoubleSide });
    for (let i = 0; i < 7; i++) {
      const bird = new Group();
      const wingA = new Mesh(new PlaneGeometry(0.8, 0.09), birdMat);
      const wingB = new Mesh(new PlaneGeometry(0.8, 0.09), birdMat);
      wingA.position.x = -0.38;
      wingB.position.x = 0.38;
      wingA.rotation.z = 0.24;
      wingB.rotation.z = -0.24;
      bird.add(wingA, wingB);
      bird.userData.phase = this.rng.range(0, Math.PI * 2);
      bird.userData.speed = this.rng.range(0.15, 0.35);
      bird.userData.radius = this.rng.range(20, 36);
      bird.userData.y = this.rng.range(12, 21);
      bird.scale.setScalar(this.rng.range(0.7, 1.3));
      this.birds.add(bird);
    }
  }

  private buildBell(): void {
    this.bellGroup = new Group();
    this.bellGroup.position.set(0, 4.0, -9.3);
    this.scenery.add(this.bellGroup);
    const profile: Vector2[] = [];
    for (let i = 0; i <= 10; i++) {
      const t = i / 10;
      profile.push(new Vector2(0.28 + t * 0.55 - Math.pow(t, 3) * 0.2, -t * 1.25));
    }
    this.add(this.bellGroup, new LatheGeometry(profile, 20), this.material('gold'), [0, 0, 0]);
    this.add(this.bellGroup, new TorusGeometry(0.66, 0.05, 5, 20), this.material('gold'), [0, -1.24, 0], [Math.PI / 2, 0, 0]);
    this.add(this.bellGroup, new CylinderGeometry(0.025, 0.025, 1.8, 4), this.material('dark'), [0, 1.1, 0]);
    this.add(this.bellGroup, new SphereGeometry(0.12, 8, 6), this.material('dark'), [0, -1.3, 0]);
  }

  private buildParticles(): void {
    // Petals.
    const count = Math.round(160 * this.quality.terrainDetail * (0.7 + this.particleBudget * 0.3));
    const geo = new PlaneGeometry(0.13, 0.055);
    const tex = createPetalTexture();
    this.textures.push(tex);
    const mat = new MeshBasicMaterial({ map: tex, transparent: true, alphaTest: 0.15, side: DoubleSide, depthWrite: false, toneMapped: false });
    this.petals = new InstancedMesh(geo, mat, count);
    this.petals.frustumCulled = false;
    this.petals.instanceMatrix.setUsage(DynamicDrawUsage);
    this.fx.add(this.petals);
    for (let i = 0; i < count; i++) {
      this.petalData.push({
        baseX: this.rng.range(-18, 18),
        baseY: this.rng.range(1, 13),
        baseZ: this.rng.range(-10, 8),
        speed: this.rng.range(0.12, 0.42),
        swing: this.rng.range(0.3, 1.4),
        phase: this.rng.range(0, Math.PI * 2),
        size: this.rng.range(0.65, 1.35),
      });
    }

    // Drifting embers near the shrine.
    const emberTex = createGlowTexture('#ffd29a');
    this.textures.push(emberTex);
    const emberCount = Math.round(24 * this.quality.terrainDetail);
    for (let i = 0; i < emberCount; i++) {
      const sprite = new Sprite(
        new SpriteMaterial({ map: emberTex, color: i % 2 ? '#ffbf74' : '#ffe8b3', transparent: true, opacity: this.rng.range(0.25, 0.7), blending: AdditiveBlending, depthWrite: false, toneMapped: false }),
      );
      sprite.position.set(this.rng.range(-13, 13), this.rng.range(0.2, 6.5), this.rng.range(-8, 2));
      sprite.scale.setScalar(this.rng.range(0.06, 0.2));
      sprite.userData.phase = this.rng.range(0, Math.PI * 2);
      sprite.userData.speed = this.rng.range(0.15, 0.5);
      sprite.userData.baseY = sprite.position.y;
      this.fx.add(sprite);
      this.embers.push(sprite);
    }
    const dustTex = createGlowTexture('#ffe0b6');
    this.textures.push(dustTex);
    for (let i = 0; i < 4; i++) {
      const sprite = new Sprite(new SpriteMaterial({ map: dustTex, color: '#ffe0b6', transparent: true, opacity: 0.18, blending: AdditiveBlending, depthWrite: false, toneMapped: false }));
      sprite.position.set(this.rng.range(-6, 6), this.rng.range(0.4, 2.4), this.rng.range(-6, 0));
      sprite.scale.setScalar(this.rng.range(2, 4.6));
      sprite.userData.phase = this.rng.range(0, Math.PI * 2);
      this.fx.add(sprite);
      this.dust.push(sprite);
    }
  }

  ringBell(strength = 1): void {
    this.bellVelocity += strength * 0.05;
  }

  breakLantern(index: number): BreakableLantern | null {
    const lantern = this.breakables[index];
    if (!lantern || lantern.broken) return null;
    lantern.broken = true;
    lantern.group.visible = false;
    return lantern;
  }

  nearestBreakable(x: number, z: number, radius = 2.4): number {
    let best = -1;
    let bestDist = radius;
    for (let i = 0; i < this.breakables.length; i++) {
      const l = this.breakables[i];
      if (l.broken) continue;
      const d = Math.hypot(l.x - x, l.z - z);
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  followCamera(cameraPosition: Vector3): void {
    this.sky.position.copy(cameraPosition);
    this.skyGroup.position.set(0, 0, 0);
  }

  update(dt: number, time: number): void {
    this.elapsed += dt;
    this.skyUniforms.uTime.value = time;
    this.cloudUniforms.uTime.value = time;
    this.cloudSea.position.x = Math.sin(time * 0.004) * 3;
    this.secondCloud.position.x = Math.cos(time * 0.0031) * 6;

    // Per-petal instanced motion.
    const matrix = new Matrix4();
    const quat = new Quaternion();
    const euler = new Euler();
    const position = new Vector3();
    const scale = new Vector3();
    const count = this.petalData.length;
    for (let i = 0; i < count; i++) {
      const p = this.petalData[i];
      const t = time * p.speed + p.phase;
      const x = p.baseX + Math.sin(t * 0.6) * p.swing + Math.sin(t * 1.7) * 0.2;
      const y = ((p.baseY - time * p.speed * 0.5) % 14 + 14) % 14 - 0.5;
      const z = p.baseZ + Math.cos(t * 0.4) * p.swing * 0.4;
      position.set(x, y, z);
      euler.set(t * 0.9, t * 0.7, t * 1.3, 'XYZ');
      quat.setFromEuler(euler);
      scale.setScalar(p.size);
      matrix.compose(position, quat, scale);
      this.petals.setMatrixAt(i, matrix);
    }
    this.petals.instanceMatrix.needsUpdate = true;

    for (const banner of this.banners) {
      banner.mesh.rotation.z = banner.baseRotation + Math.sin(time * 0.9 + banner.phase) * 0.035 + Math.sin(time * 2.3 + banner.phase) * 0.012;
      banner.mesh.rotation.x = Math.sin(time * 0.6 + banner.phase) * 0.02;
    }

    for (const sprite of this.embers) {
      const phase = sprite.userData.phase as number;
      const speed = sprite.userData.speed as number;
      const baseY = sprite.userData.baseY as number;
      sprite.position.y = baseY + Math.sin(time * speed + phase) * 0.9 + ((time * speed * 0.25) % 2);
      sprite.position.x += Math.sin(time * 0.2 + phase) * 0.001;
      (sprite.material as SpriteMaterial).opacity = 0.22 + (Math.sin(time * 2.1 + phase) * 0.5 + 0.5) * 0.4;
    }
    for (const sprite of this.dust) {
      const phase = sprite.userData.phase as number;
      (sprite.material as SpriteMaterial).opacity = 0.08 + (Math.sin(time * 0.3 + phase) * 0.5 + 0.5) * 0.1;
    }

    this.birds.children.forEach((bird) => {
      const phase = bird.userData.phase as number;
      const speed = bird.userData.speed as number;
      const radius = bird.userData.radius as number;
      const y = bird.userData.y as number;
      const a = time * speed + phase;
      bird.position.set(Math.cos(a) * radius, y + Math.sin(a * 2.1) * 0.7, -22 + Math.sin(a) * radius * 0.35);
      bird.rotation.y = -a + Math.PI / 2;
    });

    if (this.bellSwing !== 0 || this.bellVelocity !== 0) {
      this.bellVelocity += -this.bellSwing * 6 * dt - this.bellVelocity * 1.4 * dt;
      this.bellSwing += this.bellVelocity * dt;
      if (Math.abs(this.bellSwing) < 0.0005 && Math.abs(this.bellVelocity) < 0.0005) {
        this.bellSwing = 0;
        this.bellVelocity = 0;
      }
      this.bellGroup.rotation.z = this.bellSwing;
    }

    for (const glow of this.lanternGlows) {
      const material = glow.material as SpriteMaterial;
      material.opacity = 0.3 + Math.sin(time * 2.4 + glow.position.z) * 0.06;
    }
  }

  dispose(): void {
    this.ink?.dispose();
    this.root.traverse((object) => {
      const mesh = object as Mesh;
      if (mesh.geometry) mesh.geometry.dispose();
      const material = mesh.material as MeshStandardMaterial | MeshBasicMaterial | ShaderMaterial | SpriteMaterial | undefined;
      if (Array.isArray(material)) material.forEach((m) => m.dispose());
      else material?.dispose();
    });
    this.textures.forEach((tex) => tex.dispose());
    for (const light of this.sceneLights) this.scene.remove(light);
    this.sceneLights.length = 0;
    this.scene.remove(this.root);
    // Hand fog back only if nothing else has replaced ours in the meantime.
    if (this.scene.fog === this.ownFog) this.scene.fog = this.savedFog;
  }
}

function distort(geometry: BufferGeometry, rng: Rng, amount: number): void {
  const position = geometry.attributes.position;
  for (let i = 0; i < position.count; i++) {
    const x = position.getX(i);
    const y = position.getY(i);
    const z = position.getZ(i);
      const factor = 1 + (rng.next() - 0.5) * amount;
    position.setXYZ(i, x * factor, y * factor * 0.9, z * factor);
    }
  position.needsUpdate = true;
  geometry.computeVertexNormals();
}
