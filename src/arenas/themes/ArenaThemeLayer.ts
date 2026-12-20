import {
  Color,
  DirectionalLight,
  Fog,
  Group,
  Mesh,
  PointLight,
  Scene,
  ShaderMaterial,
  Vector3,
  type Light,
} from 'three';
import type { QualityPreset } from '../../core/Settings';
import { Rng } from '../../core/Rng';
import type { ThemeRuntime } from './contract';
import { THEME_BUILDERS } from './registry';
import { disposeRenderables, ThemeResources } from './shared';
import { THEME_ATMOSPHERES, type ArenaThemeId, type SkySpec } from './types';

interface SkySnapshot {
  readonly top: Color;
  readonly mid: Color;
  readonly horizon: Color;
  readonly sunColor: Color;
  readonly sunDir: Vector3;
}

function findSkyMaterial(scene: Scene): ShaderMaterial | null {
  const object = scene.getObjectByName('sky-dome');
  if (!(object instanceof Mesh) || !(object.material instanceof ShaderMaterial)) return null;
  const uniforms = object.material.uniforms;
  const valid =
    uniforms.uTop?.value instanceof Color &&
    uniforms.uMid?.value instanceof Color &&
    uniforms.uHorizon?.value instanceof Color &&
    uniforms.uSunColor?.value instanceof Color &&
    uniforms.uSunDir?.value instanceof Vector3;
  return valid ? object.material : null;
}

function captureSky(material: ShaderMaterial): SkySnapshot | null {
  const uniforms = material.uniforms;
  const top = uniforms.uTop?.value;
  const mid = uniforms.uMid?.value;
  const horizon = uniforms.uHorizon?.value;
  const sunColor = uniforms.uSunColor?.value;
  const sunDir = uniforms.uSunDir?.value;
  if (
    top instanceof Color &&
    mid instanceof Color &&
    horizon instanceof Color &&
    sunColor instanceof Color &&
    sunDir instanceof Vector3
  ) {
    return {
      top: top.clone(),
      mid: mid.clone(),
      horizon: horizon.clone(),
      sunColor: sunColor.clone(),
      sunDir: sunDir.clone(),
    };
  }
  return null;
}

/**
 * Atmosphere override layer for the CelestialArena stage.
 *
 * The layer never touches gameplay state. It reuses the existing sky-dome
 * shader by mutating its uniforms in place, swaps scene fog while active and
 * adds one merged-draw-call set of procedural set dressing per universe.
 *
 * Construct after `CelestialArena` so the fog/sky baseline is captured
 * correctly, then call `update(dt, elapsed)` alongside `CelestialArena.update`.
 */
export class ArenaThemeLayer {
  private _theme: ArenaThemeId;
  readonly root = new Group();
  private readonly scene: Scene;
  private readonly quality: QualityPreset;
  private readonly themeFog = new Fog('#3a304f', 38, 128);
  private readonly skyMaterial: ShaderMaterial | null;
  private readonly skyBase: SkySnapshot | null;
  private savedFog: Scene['fog'];
  private resources: ThemeResources | null = null;
  private runtime: ThemeRuntime | null = null;
  private lights: Light[] = [];
  private disposed = false;

  constructor(scene: Scene, theme: ArenaThemeId, quality: QualityPreset) {
    this.scene = scene;
    this.quality = quality;
    this._theme = theme;
    this.savedFog = scene.fog;
    this.skyMaterial = findSkyMaterial(scene);
    this.skyBase = this.skyMaterial ? captureSky(this.skyMaterial) : null;
    this.root.name = 'arena-theme-layer';
    scene.add(this.root);
    this.apply(theme);
  }

  get theme(): ArenaThemeId {
    return this._theme;
  }

  setTheme(theme: ArenaThemeId): void {
    if (this.disposed || theme === this._theme) return;
    this.clear();
    this._theme = theme;
    this.apply(theme);
  }

  update(dt: number, elapsed: number): void {
    if (this.disposed) return;
    this.runtime?.update(dt, elapsed);
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.clear();
    this.scene.remove(this.root);
    this.restoreSky();
    // Only pull back our own fog. If the Game swapped fog while a theme was
    // active, that newer fog wins and is left alone.
    if (this.scene.fog === this.themeFog) this.scene.fog = this.savedFog;
  }

  private apply(theme: ArenaThemeId): void {
    const atmosphere = THEME_ATMOSPHERES[theme];

    this.themeFog.color.set(atmosphere.fog.color);
    this.themeFog.near = atmosphere.fog.near;
    this.themeFog.far = atmosphere.fog.far;
    if (this.scene.fog !== this.themeFog) {
      // Remember whatever was in place (CelestialArena's fog or a Game
      // override) so dispose can hand it back untouched.
      this.savedFog = this.scene.fog;
      this.scene.fog = this.themeFog;
    }
    this.setSky(atmosphere.sky);

    const resources = new ThemeResources();
    const seed = Rng.hash(`arena-theme:${theme}`);
    const runtime = THEME_BUILDERS[theme]({
      root: this.root,
      resources,
      quality: this.quality,
      rng: new Rng(seed),
      seed,
    });
    this.resources = resources;
    this.runtime = runtime;

    for (const spec of atmosphere.lights) {
      const light: DirectionalLight | PointLight =
        spec.kind === 'directional'
          ? new DirectionalLight(spec.color, spec.intensity)
          : new PointLight(spec.color, spec.intensity, spec.distance, spec.decay ?? 2);
      light.position.set(spec.position[0], spec.position[1], spec.position[2]);
      light.castShadow = false;
      light.name = `arena-theme-light-${theme}`;
      this.scene.add(light);
      this.lights.push(light);
    }

    // Theme set dressing is pure background presentation: never cast shadows
    // and never pay for frustum-culling checks on a handful of merged meshes.
    this.root.traverse((object) => {
      const renderable = object as unknown as {
        castShadow?: boolean;
        receiveShadow?: boolean;
        frustumCulled?: boolean;
      };
      if (typeof renderable.castShadow === 'boolean') renderable.castShadow = false;
      if (typeof renderable.receiveShadow === 'boolean') renderable.receiveShadow = false;
      if (typeof renderable.frustumCulled === 'boolean') renderable.frustumCulled = false;
    });
  }

  private clear(): void {
    this.runtime = null;
    disposeRenderables(this.root);
    this.root.clear();
    this.resources?.dispose();
    this.resources = null;
    for (const light of this.lights) {
      this.scene.remove(light);
      light.dispose();
    }
    this.lights = [];
  }

  private setSky(sky: SkySpec): void {
    const material = this.skyMaterial;
    if (!material) return;
    const uniforms = material.uniforms;
    const setColor = (name: string, value: string): void => {
      const uniform = uniforms[name]?.value;
      if (uniform instanceof Color) uniform.set(value);
    };
    setColor('uTop', sky.top);
    setColor('uMid', sky.mid);
    setColor('uHorizon', sky.horizon);
    setColor('uSunColor', sky.sunColor);
    const direction = uniforms.uSunDir?.value;
    if (direction instanceof Vector3) {
      // Mutate in place: the cloud shader shares this Vector3 reference.
      direction.set(sky.sunDir[0], sky.sunDir[1], sky.sunDir[2]).normalize();
    }
  }

  private restoreSky(): void {
    const material = this.skyMaterial;
    const base = this.skyBase;
    if (!material || !base) return;
    const uniforms = material.uniforms;
    const restoreColor = (name: string, value: Color): void => {
      const uniform = uniforms[name]?.value;
      if (uniform instanceof Color) uniform.copy(value);
    };
    restoreColor('uTop', base.top);
    restoreColor('uMid', base.mid);
    restoreColor('uHorizon', base.horizon);
    restoreColor('uSunColor', base.sunColor);
    const direction = uniforms.uSunDir?.value;
    if (direction instanceof Vector3) direction.copy(base.sunDir);
  }
}
