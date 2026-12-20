# Stickverse VFX

All effects in this folder are procedural. There are no images, atlases,
spritesheets or remote assets. The two public classes are:

```ts
import { EffectComposer, EffectPass, RenderPass } from 'postprocessing';
import { AnimeScreenEffect } from './vfx/AnimeScreenEffect';
import { VFXManager } from './vfx/VFXManager';

const screen = new AnimeScreenEffect(bus, camera);
const vfx = new VFXManager(scene, bus, quality);

vfx.attachFighters([leftView, rightView]);
vfx.bindScreenEffect(screen); // optional lens-punch bridge
screen.setQuality(quality);

const composer = new EffectComposer(renderer);
composer.addPass(new RenderPass(scene, camera));
composer.addPass(new EffectPass(camera, screen));
```

## Frame order

Combat still runs on the fixed 60 Hz tick. VFX is presentation only:

```ts
// per render frame
leftView.render(alpha, dt, camera.position);
rightView.render(alpha, dt, camera.position);

vfx.update(dt, elapsedSeconds, battle);
screen.update(dt);       // optional: EffectPass advances time if this is omitted
composer.render(dt);
```

`vfx.update` is intentionally called once per render frame, not from the fixed
tick. It reads `Battle.projectiles`, `Battle.zones`, `Battle.fighters` and rig
bones; it never writes simulation state. Hitstop is ignored for presentation,
so embers and ribbons keep moving during a hitstop freeze.

Rig sampling (`group.updateMatrixWorld`) is freshest after `FighterView.render`.
Calling `vfx.update` before `FighterView.render` still works but trails and
afterimages are one frame behind.

## VFXManager API

```ts
export class VFXManager {
  constructor(scene: Scene, bus: EventBus, quality: QualityPreset)
  attachFighters(views: [FighterView, FighterView] | null): void
  update(dt: number, elapsed: number, battle: Battle | null): void
  setQuality(quality: QualityPreset): void
  dispose(): void

  // Optional extras
  bindScreenEffect(effect: AnimeScreenEffect | null): void
  readonly postQuality: { bloom: boolean; postScale: number }
  get particleCount(): number
}
```

- `attachFighters(null)` is safe: auras hide and ribbons clear. Aura/ribbon
  binding is non-owning; the Game still calls `FighterView.dispose()`.
- `battle === null` is safe; projectiles and zones hide, ambience and auras
  still update from any bound views.
- `bindScreenEffect` forwards quality to the screen effect and enables
  world-space impact lens punches on hits, blocks, parries and transformations.
  If it is never called, every other effect still works.
- `postQuality` mirrors the selected preset (`bloom`, `postScale`) so the Game
  can configure its bloom / SMAA stack without VFXManager owning the composer.
- `dispose` unsubscribes every EventBus listener, removes the VFX root from the
  scene and disposes geometries and materials. It is idempotent. The screen
  effect is owned by the Game/composer and is not disposed here.

### Event subscriptions

`VFXManager` listens to:
`vfx`, `hit`, `block`, `parry`, `transform`, `ultimateStart`, `ultimateEnd`,
`combo`, `shake`, `impactFrame`.

Typed `hit` / `block` / `parry` events own the main impact burst. The matching
`vfx` payloads (`hit_spark`, `block_spark`, `parry_flash`, `counter_reflect`,
`counter_hit`, `solar_hit`, `void_hit`, `ultimate_hit`, `ultimate_finish`,
`void_finish`) are deliberately ignored to avoid doubling every exchange. Typed `transform` owns
its burst; `transform_burst` is ignored and `transform_ring` adds the closing
ring.

## Systems

| Layer | Implementation | Draw calls |
| --- | --- | --- |
| Sparks / embers | One instanced camera-facing quad pool each, additive | 2 |
| Ink smoke | One instanced quad pool, normal blend, value-noise blob | 1 |
| Aura | Two crossed flame planes per fighter, additive, procedural tongues | 2 per fighter |
| Afterimages | One `InstancedMesh` of 17 rig-bone boxes per silhouette | 1 |
| Ribbons | One dynamic strip per hand/foot, sampled from rig bones | up to 8 |
| Shockwaves | One instanced ring layer (ground + vertical modes) | 1 |
| Smear arcs | One instanced arc layer, additive | 1 |
| Decals | One instanced ground crack layer, normal blend | 1 |
| Projectiles | One procedural quad per live projectile | up to 8 |
| Zones | One procedural ground quad per zone | up to 4 |

Every empty layer is hidden, so idle cost is only the aura planes and any live
ambient embers.

### Aura states

Aura intensity is a presentation read of the fighter sim:

```
0.08 + meter × 0.32 + transformed × 0.48 + charging × 0.24 + ultimate × 0.34
```

Transform / ultimate events add a decaying pulse. Ryujin uses a solar flame
shader; Shiro uses void wisps. The planes render behind the fighter and fade at
their edges and at grazing angles.

### Ribbons and afterimages

Hands (`handL`, `handR`) and feet (`footL`, `footR`) are sampled only during
attacks, dashes and cinematic attacker sequences. Kick moves weight feet;
punch/palm moves weight hands; specials and ultimates are stronger than normals.
Bone world positions come from `rig.getBonePosition` after
`FighterView.group.updateMatrixWorld(true)`.

Afterimages snapshot the same bone set into 17 boxes and fade individually in
the shader. They are spawned by `vfx` events with `kind: 'afterimage'`, by
transform/teleport events, and continuously during dashes and transformed
attacks. The quality preset caps the number of live silhouettes.

## AnimeScreenEffect API

```ts
export class AnimeScreenEffect extends Effect {
  constructor(bus?: EventBus, camera?: Camera, config?: Partial<AnimeScreenConfig>)

  setResolution(width: number, height: number): void
  override setSize(width: number, height: number): void
  setQuality(preset: QualityPreset): void
  update(dt: number): void
  configure(partial: Partial<AnimeScreenConfig>): void
  getConfig(): Readonly<AnimeScreenConfig>

  flash(color: string | Color, opacity?: number, ticks?: number): void
  impactFrame(strength: number, invert: boolean): void
  speedlines(strength: number, ticks?: number): void
  showLetterbox(amount: number, ticks?: number): void
  kick(strength: number): void
  setDomain(color: string | Color, strength?: number): void
  showDomainPulse(color: string | Color, strength?: number, seconds?: number): void
  clearDomain(): void
  attachCamera(camera: Camera | null): void
  pulseImpactWorld(point: { x: number; y: number; z: number }, strength: number, radius?: number): void
  pulseImpactScreen(u: number, v: number, strength: number, radius?: number): void
}
```

The effect listens to:
`flash`, `impactFrame`, `speedlines`, `letterbox`, `shake`, `ultimateStart`,
`ultimateEnd`, `transform`.

- **Flash / invert**: a colour flash plus a posterised negative impact frame.
  `impactFrame(strength, true)` is for parries/finishers; `false` uses a white
  hot frame and chromatic punch.
- **Speed lines**: two angular hash layers of crisp radial ink lines. Low
  quality uses one layer.
- **Lens punch**: up to four simultaneous screen-space distortion points with
  expanding radii. Use `pulseImpactWorld` (camera required) or
  `pulseImpactScreen`.
- **Letterbox**: `amount` is 0..1 and the configured `letterboxMax` caps it at
  22% per side by default.
- **Domain**: locked colour grade for ultimates (`setDomain` / `clearDomain`) or
  a short pulse for transformations.
- **Grain / vignette**: quality-gated; `quality.grain === false` disables grain.
- **Shake**: only a subpixel-to-2px micro kick. FightCamera still owns the real
  camera trauma.
- Time can advance either from `screen.update(dt)` or from the `EffectPass`
  `update(renderer, inputBuffer, deltaTime)` hook. The effect tracks a manual
  update for the current frame and skips the pass hook in that case, so it
  advances exactly once per presented frame whichever path the Game uses.

`AnimeScreenEffect` adds itself to the composer through the normal pmndrs API:

```ts
const pass = new EffectPass(camera, screen);
composer.addPass(pass);
composer.setSize(width, height); // EffectPass forwards the size
```

`attachCamera` / the constructor camera is only needed for world-space lens
punches. Without it, screen-space effects still work and `pulseImpactWorld` is a
no-op.

## Quality and budget

`setQuality` is safe at any time. It never reallocates GL buffers or leaks
materials. It only changes:

| Preset | Spark active | Ink active | Ember active | Afterimage slots |
| --- | ---: | ---: | ---: | ---: |
| low | ~152 | ~49 | ~38 | 3 |
| medium | ~300 | ~98 | ~75 | 5 |
| high | ~400 | ~130 | ~100 | 9 |
| ultra | ~480 | ~160 | ~140 | 14 |

Fixed capacities are 480 sparks, 160 ink, 140 embers; lowering quality trims
live particles to the new budget. The total low-preset particle budget is about
239, and draws stay well under the 120-call arena budget.

`setQuality` also forwards to a bound screen effect and updates `postQuality`.
The Game should still gate bloom/SMAA/DPR through its own preset.

## Procedural-only contract

No files in this folder read textures, load URLs or touch `Math.random`. VFX
variation uses a seeded `Rng` so screenshots and replays are stable. No combat
state is mutated.

## Disposal checklist

```ts
vfx.dispose();
composer.removePass(pass); // or composer.dispose()
pass.dispose();
screen.dispose();
```

`vfx.dispose()` removes its scene root, unsubscribes events and disposes all
particle, trail, ring, smear, decal, projectile and zone resources.
