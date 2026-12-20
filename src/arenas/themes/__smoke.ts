import {
  ACESFilmicToneMapping,
  Color,
  PerspectiveCamera,
  Scene,
  ShaderMaterial,
  SRGBColorSpace,
  Vector3,
  WebGLRenderer,
} from 'three';
import { CelestialArena } from '../CelestialArena';
import { QUALITY_PRESETS } from '../../core/Settings';
import { ArenaThemeLayer, ARENA_THEME_IDS, type ArenaThemeId } from './index';

interface SkyLike {
  material: ShaderMaterial;
  colors: Record<'uTop' | 'uMid' | 'uHorizon' | 'uSunColor', string>;
}

function readSky(scene: Scene): SkyLike | null {
  const object = scene.getObjectByName('sky-dome') as { material?: unknown } | undefined;
  if (!object || !(object.material instanceof ShaderMaterial)) return null;
  const material = object.material;
  const colors = {} as SkyLike['colors'];
  for (const key of ['uTop', 'uMid', 'uHorizon', 'uSunColor'] as const) {
    const value = material.uniforms[key]?.value;
    if (value instanceof Color) colors[key] = `#${value.getHexString()}`;
  }
  return { material, colors };
}

const canvas = document.getElementById('c') as HTMLCanvasElement;
const renderer = new WebGLRenderer({ canvas, antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(1);
renderer.setSize(1280, 720, false);
renderer.outputColorSpace = SRGBColorSpace;
renderer.toneMapping = ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.08;
renderer.shadowMap.enabled = false;

const scene = new Scene();
const quality = QUALITY_PRESETS.low;
const arena = new CelestialArena(scene, quality);
const camera = new PerspectiveCamera(40, 1280 / 720, 0.1, 240);
camera.position.set(0, 3.2, 11);
camera.lookAt(new Vector3(0, 1.1, 0));

const originalFog = scene.fog;
const originalSky = readSky(scene);
const baselineLights = scene.children.filter((child) => (child as { isLight?: boolean }).isLight).length;

function draw(elapsed: number): void {
  arena.update(1 / 60, elapsed);
  arena.followCamera(camera.position);
  renderer.render(scene, camera);
  camera.lookAt(new Vector3(0, 1.1, 0));
}

draw(0);
const baselineCalls = renderer.info.render.calls;

const layer = new ArenaThemeLayer(scene, 'dragonball', quality);
let themeElapsed = 0;

function renderTheme(theme: ArenaThemeId, snapshot = false): Record<string, unknown> {
  layer.setTheme(theme);
  themeElapsed += 1 / 30;
  for (let i = 0; i < 2; i++) {
    themeElapsed += 1 / 60;
    arena.update(1 / 60, themeElapsed);
    layer.update(1 / 60, themeElapsed);
    arena.followCamera(camera.position);
    renderer.render(scene, camera);
  }
  const result: Record<string, unknown> = {
    theme: layer.theme,
    calls: renderer.info.render.calls,
    baselineCalls,
    addedCalls: renderer.info.render.calls - baselineCalls,
    triangles: renderer.info.render.triangles,
    lights: scene.children.filter((child) => (child as { isLight?: boolean }).isLight).length - baselineLights,
    programCount: renderer.info.programs?.length ?? 0,
    data: snapshot ? canvas.toDataURL('image/png') : null,
  };
  (window as unknown as { __shot?: string }).__shot = result.data as string;
  return result;
}

const api = {
  themes: ARENA_THEME_IDS,
  render(theme: ArenaThemeId): Record<string, unknown> {
    return renderTheme(theme, true);
  },
  renderNoShot(theme: ArenaThemeId): Record<string, unknown> {
    return renderTheme(theme, false);
  },
  inspect(): Record<string, unknown> {
    const sky = readSky(scene);
    return {
      theme: layer.theme,
      fogRestored: scene.fog === originalFog,
      fogIsLayer: scene.fog !== originalFog && scene.fog !== null,
      skyBefore: originalSky?.colors ?? null,
      skyNow: sky?.colors ?? null,
      lights: scene.children.filter((child) => (child as { isLight?: boolean }).isLight).length - baselineLights,
    };
  },
  dispose(): Record<string, unknown> {
    layer.dispose();
    const sky = readSky(scene);
    return {
      fogRestored: scene.fog === originalFog,
      skyBefore: originalSky?.colors ?? null,
      skyAfter: sky?.colors ?? null,
      lights: scene.children.filter((child) => (child as { isLight?: boolean }).isLight).length - baselineLights,
      rootInScene: scene.children.some((child) => child.name === 'arena-theme-layer'),
    };
  },
};

(window as unknown as { __themeSmoke?: typeof api }).__themeSmoke = api;
(window as unknown as { __ready?: boolean }).__ready = true;
