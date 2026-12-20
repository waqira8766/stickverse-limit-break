/**
 * Node smoke test for the arena stage system (no WebGL renderer needed).
 *
 * Bundled with esbuild and run under node; a fake document/canvas-2D mock
 * stands in for the browser so CelestialArena's procedural textures and the
 * five theme builders execute for real. Asserts:
 *
 * 1. StageManager builds the core Celestial Torii stage, updates it and
 *    exposes working destructible lanterns / bell hooks.
 * 2. Every one of the five universe themes constructs through
 *    StageManager.setStage, updates without throwing, and installs its
 *    documented fog on the scene.
 * 3. Stage switches reuse the platform, dispose the previous theme layer and
 *    never stack theme lights.
 * 4. dispose() leaves the scene exactly as it found it.
 *
 * Usage:
 *   ESBUILD_BINARY_PATH=/tmp/opencode/esbuild node /tmp/opencode/esbuild-run.mjs \
 *     scripts/arena-smoke.ts /tmp/opencode/arena-smoke.mjs && node /tmp/opencode/arena-smoke.mjs
 */
import { Color, Object3D, Scene, Vector3 } from 'three';
import { QUALITY_PRESETS } from '../src/core/Settings';
import { CORE_STAGE_ID, STAGES, StageManager, isStageId, type StageId } from '../src/arenas/StageManager';
import { ARENA_THEME_IDS, THEME_ATMOSPHERES } from '../src/arenas/themes';

// ---------------------------------------------------------------------------
// Browser shims: enough Canvas2D for the procedural texture painters.
// ---------------------------------------------------------------------------

interface GradientStub {
  addColorStop(): void;
}

function gradientStub(): GradientStub {
  return { addColorStop: () => undefined };
}

class FakeContext2D {
  fillStyle = '#000000';
  strokeStyle = '#000000';
  lineWidth = 1;
  lineCap = 'butt';
  lineJoin = 'miter';
  globalAlpha = 1;
  globalCompositeOperation = 'source-over';
  filter = 'none';
  font = '10px sans-serif';
  textAlign = 'left';
  textBaseline = 'alphabetic';

  createImageData(width: number, height: number): ImageDataLike {
    return { width, height, data: new Uint8ClampedArray(width * height * 4) };
  }

  putImageData(): void {
    // Pixel data is never read back along the smoke path.
  }

  createLinearGradient(): GradientStub {
    return gradientStub();
  }

  createRadialGradient(): GradientStub {
    return gradientStub();
  }

  beginPath(): void {}
  closePath(): void {}
  moveTo(): void {}
  lineTo(): void {}
  bezierCurveTo(): void {}
  quadraticCurveTo(): void {}
  arc(): void {}
  ellipse(): void {}
  rect(): void {}
  roundRect(): void {}
  fill(): void {}
  stroke(): void {}
  clip(): void {}
  save(): void {}
  restore(): void {}
  translate(): void {}
  rotate(): void {}
  scale(): void {}
  fillRect(): void {}
  strokeRect(): void {}
  clearRect(): void {}
}

interface ImageDataLike {
  width: number;
  height: number;
  data: Uint8ClampedArray;
}

function fakeCanvas(): HTMLCanvasElement {
  const canvas = {
    width: 0,
    height: 0,
    getContext(kind: string): unknown {
      return kind === '2d' ? new FakeContext2D() : null;
    },
  };
  return canvas as unknown as HTMLCanvasElement;
}

const documentGlobals = globalThis as unknown as { document?: unknown };
const previousDocument = documentGlobals.document;
documentGlobals.document = {
  createElement(tag: string): unknown {
    return tag === 'canvas' ? fakeCanvas() : {};
  },
};

// ---------------------------------------------------------------------------
// Assertions + probes.
// ---------------------------------------------------------------------------

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(`[arena-smoke] ${message}`);
}

function drawables(object: Object3D): number {
  let count = 0;
  object.traverse((child) => {
    const renderable = child as unknown as { isMesh?: boolean; isPoints?: boolean; isSprite?: boolean };
    if (renderable.isMesh || renderable.isPoints || renderable.isSprite) count += 1;
  });
  return count;
}

function sceneLightCount(scene: Scene): number {
  return scene.children.filter((child) => (child as unknown as { isLight?: boolean }).isLight).length;
}

function namedChild(scene: Scene, name: string): boolean {
  return scene.children.some((child) => child.name === name);
}

function fogHex(scene: Scene): string | null {
  const fog = scene.fog as { color?: Color } | null;
  return fog?.color ? `#${fog.color.getHexString()}` : null;
}

// ---------------------------------------------------------------------------
// Scenario.
// ---------------------------------------------------------------------------

const results: Array<Record<string, unknown>> = [];

try {
  const stageIds: readonly StageId[] = [CORE_STAGE_ID, ...ARENA_THEME_IDS];
  assert(STAGES.length === stageIds.length, `STAGES should list ${stageIds.length} stages`);
  assert(STAGES.filter((stage) => stage.isCore).length === 1, 'exactly one core stage expected');
  assert(STAGES.filter((stage) => !stage.isCore).length === ARENA_THEME_IDS.length, 'five themed stages expected');
  assert(new Set(STAGES.map((stage) => stage.id)).size === STAGES.length, 'stage ids must be unique');
  for (const stage of STAGES) {
    assert(isStageId(stage.id), `descriptor id ${stage.id} should pass isStageId`);
    assert(stage.label.length > 0 && stage.description.length > 0 && stage.universe.length > 0, `${stage.id} metadata incomplete`);
  }

  const scene = new Scene();
  const manager = StageManager.create(scene, QUALITY_PRESETS.high);
  assert(manager.stageId === CORE_STAGE_ID, 'manager should boot on the core stage');
  assert(manager.arena !== null && manager.theme === null, 'core stage should expose the arena and no theme');
  assert(namedChild(scene, 'celestial-torii'), 'arena root missing from scene');
  assert(fogHex(scene) === '#3a304f', `core fog mismatch: ${fogHex(scene)}`);
  const platform = manager.arena!;

  // Core stage: updates, camera follow and destructibles.
  const cameraPosition = new Vector3(0, 3, 11);
  for (let i = 0; i < 5; i++) manager.update(1 / 60, i / 60);
  manager.followCamera(cameraPosition);
  assert(manager.breakables.length === 4, `expected 4 lanterns, got ${manager.breakables.length}`);
  assert(manager.nearestBreakable(-7.2, -2.2) === 0, 'nearestBreakable should hit lantern 0');
  assert(manager.nearestBreakable(100, 100) === -1, 'nearestBreakable should miss far away');
  const lantern = manager.breakLantern(0);
  assert(lantern !== null && lantern.broken && !lantern.group.visible, 'breakLantern should break lantern 0');
  assert(manager.breakLantern(0) === null, 'double break should no-op with null');
  manager.ringBell(0.8);
  manager.update(1 / 60, 0.1);
  results.push({ stage: CORE_STAGE_ID, platformDrawables: drawables(platform.root), sceneLights: sceneLightCount(scene), fog: fogHex(scene) });

  // Five themed stages through the uniform API.
  for (const theme of ARENA_THEME_IDS) {
    manager.setStage(theme);
    assert(manager.stageId === theme, `stage id should be ${theme}`);
    assert(manager.theme === theme, `theme getter should be ${theme}`);
    assert(manager.arena === platform, 'stage switch must reuse the arena platform');
    assert(namedChild(scene, 'celestial-torii'), 'arena root vanished during switch');
    assert(namedChild(scene, 'arena-theme-layer'), 'theme layer root missing from scene');
    const expectedFog = `#${new Color(THEME_ATMOSPHERES[theme].fog.color).getHexString()}`;
    assert(fogHex(scene) === expectedFog, `${theme} fog ${fogHex(scene)} != ${expectedFog}`);
    const expectedLights = 4 + THEME_ATMOSPHERES[theme].lights.length;
    assert(sceneLightCount(scene) === expectedLights, `${theme} light count ${sceneLightCount(scene)} != ${expectedLights}`);
    for (let i = 0; i < 5; i++) manager.update(1 / 60, i / 60 + 1);
    manager.followCamera(cameraPosition);
    assert(drawables(platform.root) > 0, `${theme} left an empty platform`);
    assert(drawables(platform.scenery) > 0, `${theme} platform scenery missing`);
    results.push({ stage: theme, platformDrawables: drawables(platform.root), sceneLights: sceneLightCount(scene), fog: fogHex(scene) });
  }

  // Redundant switch is a no-op.
  const lightsBeforeNoop = sceneLightCount(scene);
  manager.setStage(ARENA_THEME_IDS[ARENA_THEME_IDS.length - 1]);
  assert(sceneLightCount(scene) === lightsBeforeNoop, 'redundant setStage should not add lights');

  // Back to core: the theme layer must be fully gone.
  manager.setStage(CORE_STAGE_ID);
  assert(manager.theme === null, 'core stage should report no theme');
  assert(!namedChild(scene, 'arena-theme-layer'), 'theme root still in scene after returning to core');
  assert(sceneLightCount(scene) === 4, `theme lights should be gone, got ${sceneLightCount(scene)}`);
  assert(fogHex(scene) === '#3a304f', `core fog not restored: ${fogHex(scene)}`);
  assert(manager.nearestBreakable(-7.2, -2.2) === -1, 'broken lantern 0 should no longer match');
  for (let i = 0; i < 5; i++) manager.update(1 / 60, 2);

  // Dispose: the scene must be left exactly as it started.
  manager.dispose();
  assert(manager.arena === null, 'arena reference should clear on dispose');
  assert(!namedChild(scene, 'celestial-torii'), 'arena root still in scene after dispose');
  assert(!namedChild(scene, 'arena-theme-layer'), 'theme root still in scene after dispose');
  assert(sceneLightCount(scene) === 0, `lights should be fully removed, got ${sceneLightCount(scene)}`);
  assert(scene.fog === null, `fog should be restored to null, got ${String(scene.fog)}`);
  manager.update(1 / 60, 3); // safe no-op after dispose
  manager.setStage('bleach'); // safe no-op after dispose
  results.push({ stage: 'disposed', sceneLights: sceneLightCount(scene), fog: fogHex(scene) });
} finally {
  documentGlobals.document = previousDocument;
}

console.log(JSON.stringify({ ok: true, stages: results }, null, 2));
console.log('ARENA_SMOKE_OK');
