import {
  Color,
  DirectionalLight,
  Fog,
  Mesh,
  Object3D,
  Scene,
  ShaderMaterial,
  SphereGeometry,
  Vector3,
} from 'three';
import { QUALITY_PRESETS } from '../../core/Settings';
import { ARENA_THEME_IDS, ArenaThemeLayer, THEME_ATMOSPHERES, type ArenaThemeId } from './index';

const gradient = { addColorStop: () => undefined };
const context = new Proxy<Record<string, unknown>>(
  {},
  {
    get: (target, property) => {
      if (property === 'createLinearGradient' || property === 'createRadialGradient') {
        return () => gradient;
      }
      if (property in target) return target[property as string];
      return () => undefined;
    },
    set: (target, property, value) => {
      target[property as string] = value;
      return true;
    },
  },
);

function fakeCanvas(): { width: number; height: number; getContext: () => unknown } {
  return { width: 0, height: 0, getContext: () => context };
}

const globals = globalThis as unknown as { document?: { createElement: (tag: string) => unknown } };
globals.document = {
  createElement: (tag: string) => (tag === 'canvas' ? fakeCanvas() : {}),
};

function drawables(object: Object3D): number {
  let count = 0;
  object.traverse((child) => {
    const renderable = child as unknown as { isMesh?: boolean; isPoints?: boolean; isSprite?: boolean };
    if (renderable.isMesh || renderable.isPoints || renderable.isSprite) count += 1;
  });
  return count;
}

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(message);
}

const scene = new Scene();
scene.fog = new Fog('#3a304f', 38, 128);

const skyMaterial = new ShaderMaterial({
  uniforms: {
    uTop: { value: new Color('#1a1938') },
    uMid: { value: new Color('#5a466f') },
    uHorizon: { value: new Color('#f3a466') },
    uSunColor: { value: new Color('#fff0c3') },
    uSunDir: { value: new Vector3(-0.12, 0.12, -1).normalize() },
  },
});
const sky = new Mesh(new SphereGeometry(10, 4, 3), skyMaterial);
sky.name = 'sky-dome';
scene.add(sky);
const sun = new DirectionalLight('#ffd0a3', 2.6);
scene.add(sun);

const originalFog = scene.fog;
const originalTop = (skyMaterial.uniforms.uTop.value as Color).clone();
const originalMid = (skyMaterial.uniforms.uMid.value as Color).clone();
const originalHorizon = (skyMaterial.uniforms.uHorizon.value as Color).clone();
const originalSunColor = (skyMaterial.uniforms.uSunColor.value as Color).clone();
const originalSunDir = (skyMaterial.uniforms.uSunDir.value as Vector3).clone();
const originalFogColor = originalFog.color.clone();
const originalFogNear = originalFog.near;
const originalFogFar = originalFog.far;

const results: Array<{ theme: ArenaThemeId; drawables: number; lights: number; fog: string }> = [];

const layer = new ArenaThemeLayer(scene, ARENA_THEME_IDS[0], QUALITY_PRESETS.high);
for (const theme of ARENA_THEME_IDS) {
  layer.setTheme(theme);
  assert(layer.theme === theme, `theme getter mismatch for ${theme}`);
  for (const elapsed of [0, 0.5, 2, 11]) {
    layer.update(1 / 60, elapsed);
  }
  const lightCount = scene.children.filter((child) => (child as unknown as { isLight?: boolean }).isLight).length;
  results.push({
    theme,
    drawables: drawables(layer.root),
    lights: lightCount,
    fog: `#${(scene.fog?.color.getHexString() ?? '')}`,
  });
  assert(drawables(layer.root) <= 25, `${theme} exceeded 25 added draw calls (${drawables(layer.root)})`);
  assert(scene.fog?.color.getHexString() === THEME_ATMOSPHERES[theme].fog.color.slice(1), `${theme} fog color mismatch`);
}

assert(scene.fog !== originalFog, 'layer did not take fog ownership');
layer.dispose();

assert(scene.fog === originalFog, 'original fog reference not restored');
assert((scene.fog.color as Color).equals(originalFogColor), 'fog color not restored');
assert(scene.fog.near === originalFogNear && scene.fog.far === originalFogFar, 'fog range not restored');
assert(!scene.children.includes(layer.root), 'theme root still in scene');
assert(
  (skyMaterial.uniforms.uTop.value as Color).equals(originalTop) &&
    (skyMaterial.uniforms.uMid.value as Color).equals(originalMid) &&
    (skyMaterial.uniforms.uHorizon.value as Color).equals(originalHorizon) &&
    (skyMaterial.uniforms.uSunColor.value as Color).equals(originalSunColor),
  'sky colors not restored',
);
assert((skyMaterial.uniforms.uSunDir.value as Vector3).equals(originalSunDir), 'sun direction not restored');
const lightsAfterDispose = scene.children.filter((child) => (child as unknown as { isLight?: boolean }).isLight).length;
assert(lightsAfterDispose === 1, `theme lights not disposed (${lightsAfterDispose} remain)`);

layer.dispose();
layer.setTheme('bleach');
layer.update(1 / 60, 1);

// Second layer: dispose while an external fog override exists; that fog wins.
const second = new ArenaThemeLayer(scene, 'jojo', QUALITY_PRESETS.medium);
const gameFog = new Fog('#010203', 10, 20);
scene.fog = gameFog;
second.setTheme('naruto');
assert(scene.fog !== gameFog, 'setTheme should reapply theme fog');
second.dispose();
assert(scene.fog === gameFog, 'external game fog should survive dispose');

console.log(JSON.stringify({ results, finalLights: lightsAfterDispose }, null, 2));
console.log('ARENA_THEME_NODE_CHECK_OK');
