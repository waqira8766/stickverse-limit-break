# Arena Theme Layer

A lightweight presentation layer that sits on top of the existing
`CelestialArena` stage and re-skins the surrounding atmosphere for the five
roster universes. It does not own combat state, colliders or the stage itself.

## Usage

```ts
import { CelestialArena } from '../arenas/CelestialArena';
import { ArenaThemeLayer, type ArenaThemeId } from '../arenas/themes';

// Build the stage first: the theme layer snapshots its fog/sky baseline.
const arena = new CelestialArena(scene, quality);
const themes = new ArenaThemeLayer(scene, 'naruto', quality);

// Per frame, after (or before) arena.update.
arena.update(dt, elapsed);
themes.update(dt, elapsed);

// Re-skin without rebuilding the stage.
const next: ArenaThemeId = 'jojo';
themes.setTheme(next);

// Leaving the match.
themes.dispose();
```

`ArenaThemeLayer` is also exported from `src/arenas/themes/ArenaThemeLayer.ts`
if you prefer a direct import.

## API

```ts
export type ArenaThemeId = 'dragonball' | 'onepiece' | 'naruto' | 'jojo' | 'bleach';

export class ArenaThemeLayer {
  constructor(scene: THREE.Scene, theme: ArenaThemeId, quality: QualityPreset);
  readonly theme: ArenaThemeId;
  update(dt: number, elapsed: number): void;
  setTheme(theme: ArenaThemeId): void;
  dispose(): void;
}
```

- `update(dt, elapsed)` drives only presentation: floating debris, pennants,
  leaves, confetti, banners, spray, motes and glow pulses. It is safe to call
  with the same `elapsed` used by `CelestialArena.update`.
- `setTheme(theme)` disposes the previous set dressing and builds the new one.
  Switching to the current theme is a no-op. Calling after `dispose()` is a
  no-op.
- `theme` is a read-only getter.
- `root` is the theme-owned `THREE.Group`; do not reparent it.

## Themes

| Id | Palette / sky | Added set dressing |
| --- | --- | --- |
| `dragonball` | Indigo to orange-gold, warm ash fog | Broken crater spires, molten ring light, floating rubble, rising energy sparks, additive energy clouds |
| `onepiece` | Turquoise to gold, bright sea haze | Low-poly ocean and sun glitter, masted ship silhouettes, red/gold festival pennants, barrels on the deck, white clouds |
| `naruto` | Storm cyan to peach, slate fog | Twin colossal guardian statues, waterfall sheet and spray, autumn leaves, storm cloud shelf, water plane |
| `jojo` | Violet to pink, magenta fog | Ferris wheel silhouette, street lamps and string bulbs, floating halftone manga panels, stars, confetti |
| `bleach` | Navy to pale blue, cold fog | Soul Society rooftops, white towers, split black/white banners, moon sprite, reishi motes |

All scenery is generated procedurally in code (Three.js primitives plus
Canvas 2D textures ≤ 256 px). There are no external assets or network
requests. Random placement is seeded per theme through `Rng`, so rebuilds are
reproducible.

## Ownership and restoration

The layer is careful not to hijack scene state permanently:

- On construction it captures `scene.fog` and the `sky-dome` shader uniforms
  installed by `CelestialArena`.
- While active it uses its own `Fog` instance and retints the existing sky
  uniforms in place (the sun direction is mutated, not replaced, because the
  cloud shader shares that `Vector3`).
- `dispose()` restores the captured fog only if the scene still points at the
  layer's fog. If gameplay code installed a newer fog, that fog is left alone.
  Sky uniforms are always restored.
- Theme lights are created and removed by the layer. They never cast shadows.
- Geometry, materials and canvas textures created by the active theme are
  disposed on `setTheme()` and `dispose()`.

Construct only one theme layer per scene. Multiple layers would compete for
`scene.fog`.

## Performance

- Set dressing is merged by material, so each theme adds roughly 5–9 draw
  calls (well under the 25-call budget), plus 2–3 non-shadow-casting lights.
- Particle counts scale with `QualityPreset.particleScale`; silhouette detail
  scales mildly with `terrainDetail`.
- All theme meshes disable frustum culling and shadow casting because they are
  large background groups with few draw calls.
- Textures are capped at 256 px and use linear filtering; no render targets.
