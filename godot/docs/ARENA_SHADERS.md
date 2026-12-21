# Arena atmosphere shaders (W27)

Procedural arena atmosphere for the Godot 4.8 rebuild, GL **Compatibility**
profile: no compute, no screen/depth textures, no instancing. Everything is
ALU value-noise — zero texture assets. Ported from the TS theme layer
(`src/arenas/themes/**`, `src/arenas/CelestialArena.ts`).

| File | Use | Drawn on |
| --- | --- | --- |
| `shaders/arena/sky_cloudsea.gdshader` | skydome gradient + cloud band + stars | inward sphere (`SphereMesh`) |
| `shaders/arena/theme_fog_volume.gdshader` | translucent mist volume, posterized bands | `BoxMesh` |
| `shaders/arena/water_sheet.gdshader` | onepiece ocean + naruto waterfall | `PlaneMesh` (ocean) / `QuadMesh` (fall) |
| `shaders/arena/energy_spark_field.gdshader` | rising embers/sparks | custom quad grid (see below) |
| `shaders/arena/halftone_panel.gdshader` | jojo manga panels | `QuadMesh` |

Builder: `scripts/vfx/arena_fx.gd` (`class_name ArenaFx`). W8 owns the
top-level `shaders/*.gdshader` combat/character FX; these arena shaders
never import from them.

## Node/material contract (for W13 CelestialArena)

```gdscript
var fx := ArenaFx.new()

# Palette mirrors TS THEME_ATMOSPHERES; nested "sky" or flat keys both work.
# Values: Color, "#rrggbb" strings, or arrays for vectors.
var sky := fx.build_sky("jojo", palette)        # -> MeshInstance3D "sky_dome"
var fog := fx.build_fog(palette)                # -> "theme_fog" (extra helper)
var sea := fx.build_water(palette)             # -> "water_sheet" (kind:"ocean")
var sparks := fx.build_sparks(palette, 64)     # -> "spark_field"
var panels: Array = fx.build_panels(palette, 6, rng.derive(0xA7E27A))

add_child(sky); add_child(fog); add_child(sea); add_child(sparks)
for panel in panels: add_child(panel)

# once per RENDERED frame (presentation clock, NOT sim ticks):
fx.update(delta, elapsed)

# on arena teardown:
fx.dispose()
```

- Builders return nodes **not yet in the tree**; W13 owns `add_child`,
  placement (except panels/water which self-orient) and removal.
- One unique `ShaderMaterial` per node; retint freely via
  `set_shader_parameter()` — but never write `"time"`, `update()` owns it.
- All returned nodes already have `cast_shadow` OFF.
- `update(delta, elapsed)` is deliberately decoupled from the 60 Hz sim:
  atmosphere keeps drifting through hitstop.
- The only randomness is the `Rng` handed to `build_panels` — derive it from
  the match seed for reproducible stage dressing.
- `build_fog(palette)` is a W27 convenience beyond the 4 required builders so
  the fog shader is consumable without W13 hand-writing a BoxMesh pipeline.

## sky_cloudsea.gdshader

`render_mode unshaded, cull_front, depth_draw_never, fog_disabled` — depth is
tested (geometry occludes the sky) but never written.

| Uniform | Type | Default | Range | Purpose |
| --- | --- | --- | --- | --- |
| `time` | float | 0 | s, pushed by `update()` | cloud scroll, star twinkle |
| `sun_dir` | vec3 | (0, 0.2, -1) | normalized | sun disc/halo + cloud lighting |
| `top_color` | vec3 (color) | (0.10, 0.08, 0.22) | — | zenith |
| `mid_color` | vec3 (color) | (0.36, 0.18, 0.27) | — | gradient midpoint |
| `horizon_color` | vec3 (color) | (1.0, 0.70, 0.36) | — | horizon + glow band |
| `sun_color` | vec3 (color) | (1.0, 0.90, 0.69) | — | sun disc, halo, cloud light |
| `cloud_density` | float | 0.5 | 0..1 | band coverage threshold |
| `cloud_scale` | float | 1.0 | 0.2..4 | band noise frequency |
| `cloud_contrast` | float | 0.5 | 0..1 | band edge softness |
| `cloud_speed` | float | 0.01 | 0..0.2 | scroll rate |
| `star_amount` | float | 0 | 0..1 | 0 kills the star branch |

Cost: 2 x 5-octave value-noise fbm + one pow-halo + optional star hash —
one draw call, no texture reads, no derivatives. `ArenaFx` presets
(`SKY_PRESETS`) retune density/scale/contrast/stars per theme id.
Known artifact: the `atan()` azimuth seam (inherited from the TS shader) —
rotate the dome so it falls behind the fight camera.

## theme_fog_volume.gdshader

`render_mode unshaded, blend_mix, depth_draw_never, cull_disabled,
fog_disabled` — depth-tested, **depth-write off**, front+back faces drawn so
the camera can sit inside the box.

| Uniform | Type | Default | Range | Purpose |
| --- | --- | --- | --- | --- |
| `time` | float | 0 | s | noise drift |
| `tint` | vec3 (color) | (0.42, 0.35, 0.42) | — | mist colour (valleys are tinted darker) |
| `max_density` | float | 0.45 | 0..1 | peak alpha |
| `scale` | float | 0.05 | 0.005..0.2 | noise frequency (per metre) |
| `band_frequency` | float | 0.35 | 0.05..2 | horizontal bands per metre of height |
| `drift_speed` | float | 0.2 | 0..2 | lateral drift rate |

Cost: 2 single-octave noise taps + one sine — cheapest of the set. No
raymarching: the box mesh *is* the volume, so no depth texture is touched.

## water_sheet.gdshader

`render_mode unshaded, cull_disabled` — opaque (foam/glitter go into ALBEDO),
depth-writes normally. Scene fog stays enabled on purpose so distant ocean
fades into the arena fog.

| Uniform | Type | Default | Range | Purpose |
| --- | --- | --- | --- | --- |
| `time` | float | 0 | s | layer scroll |
| `water_color` | vec3 (color) | (0.16, 0.50, 0.61) | — | grazing-angle surface tone |
| `deep_color` | vec3 (color) | (0.03, 0.16, 0.26) | — | straight-down depth tone |
| `foam_color` | vec3 (color) | (0.95, 0.97, 0.94) | — | crest foam |
| `speed` | float | 0.6 | 0..8 | scroll speed (waterfall preset: 1.6) |
| `foam_amount` | float | 0.35 | 0..1 | crest threshold (waterfall: 0.55) |
| `sun_dir` | vec3 | (-0.3, 0.22, -1) | normalized | glitter lobe |
| `uv_scale` | vec2 | (40, 40) | metres | UV->metres so noise density is mesh-independent; `ArenaFx` sets this from mesh size |
| `wave_scale` | float | 0.08 | 0.01..0.5 | wave frequency (waterfall: 0.18) |
| `bump_strength` | float | 0.7 | 0..4 | pseudo-normal amplitude |
| `glitter_power` | float | 120 | 8..512 | specular lobe tightness |

Cost: 6 single-octave noise taps (2 scrolling layers x 3 taps for a
finite-difference pseudo-normal) + Blinn pow + one `fwidth`-free AA-free
foam smoothstep. Fresnel rim uses a world-space camera vector; the tangent
frame is built to work for both a +Y ocean plane and a +Z waterfall quad.

## energy_spark_field.gdshader

`render_mode unshaded, blend_add, depth_draw_never, cull_disabled,
fog_disabled` — additive embers.

**Mesh contract:** a quad grid with **4 unique vertices per quad** (no
sharing between quads) and continuous UV over 0..1, built by
`ArenaFx._build_spark_mesh()`. The vertex shader derives
`cell = floor(UV * density)`, `corner = fract(UV * density)`, hashes the
cell for phase/size/speed variation and repositions the whole quad into one
rising spark. Manual-instancing pattern — no GPU instancing, no CPU
per-frame uploads, GL Compatibility safe. Vertices sit a hair inside their
cell border so `floor()` can never round a shared edge into the neighbour
cell.

| Uniform | Type | Default | Range | Purpose |
| --- | --- | --- | --- | --- |
| `time` | float | 0 | s | rise cycle |
| `color` | vec3 (color) | (1.0, 0.81, 0.36) | — | ember tint |
| `rise_speed` | float | 0.14 | 0.01..4 | cycles per second |
| `density` | vec2 | (9, 5) | grid cols x rows | spark cells |
| `ember_size` | float | 0.09 | 0.02..1 | quad size in metres |
| `field_size` | vec2 | (34, 14) | metres | field footprint (x, z) |
| `rise_height` | float | 7.5 | 0.5..30 | rise distance |
| `sway` | float | 0.22 | 0..1 | lateral wobble amplitude |

Cost: 5 hashes in the vertex stage, fragment is two smoothsteps — the whole
field is ONE draw call regardless of spark count (budget clamped 4..1600 by
`build_sparks`, e.g. 64 sparks = 8x8 grid).

## halftone_panel.gdshader

`render_mode unshaded, cull_disabled` — opaque, static (no `time`; the panels
bob via node transforms in `ArenaFx.update()`). Dot pattern is analytic
(rotated grid + `fwidth` AA), posterized luminance of the per-panel `tint`
drives dot size and the two-ink choice.

| Uniform | Type | Default | Range | Purpose |
| --- | --- | --- | --- | --- |
| `tint` | vec3 (color) | (1.0, 0.95, 0.88) | — | panel base; luminance drives tone |
| `ink_shadow` | vec3 (color) | (0.16, 0.06, 0.23) | — | dark ink |
| `ink_highlight` | vec3 (color) | (0.85, 0.35, 0.72) | — | light ink |
| `paper_color` | vec3 (color) | (0.98, 0.95, 0.90) | — | paper ground |
| `panel_size` | vec2 | (2.7, 3.4) | metres | keeps dots round + frame width |
| `dot_size` | float | 0.10 | 0.02..0.5 | dot pitch in metres |
| `dot_angle` | float | 15 | -90..90 (deg) | grid rotation |
| `poster_levels` | int | 3 | 2..8 | luminance posterization steps |
| `frame_width` | float | 0.06 | 0..0.3 | ink frame; 0 disables |

Cost: one `fwidth`, no noise at all — cheapest fragment here; the field cost
is N draw calls for N panels (kept low, `build_panels` count is W13's call).

## Palette schema accepted by ArenaFx

Any subset; missing keys fall back to TS reference values. Both nested and
flat forms work; keys are tried in listed order:

```gdscript
{
  "sky": {"top": "#241433", "mid": "#6b2f42", "horizon": "#ffb35c",
          "sun_color": "#ffe6b0", "sun_dir": [-0.2, 0.16, -1]},
  # fog: "tint"/"color", "max_density", "scale", "band_frequency", "drift_speed", "size"
  # water: "kind": "ocean"|"waterfall", "water_color", "deep_color",
  #        "foam_color", "speed", "foam_amount", "wave_scale", "size"
  # sparks: "color", "rise_speed", "ember_size", "field_size", "rise_height", "sway"
  # panels: "panel_tints": [Color...], "ink_shadow", "ink_highlight",
  #         "paper_color", "panel_size", "poster_levels", "frame_width",
  #         "panel_bounds": {"x": [-14, 14], "y": [2.0, 6.5], "z": [-18, -8]}
}
```

## Determinism notes

- Presentation-only: no shader reads or writes sim state; uniforms are set
  from the arena builder, never from the tick loop.
- `time` is the *presentation* clock. It is pushed once per rendered frame by
  `ArenaFx.update()`; pausing combat (hitstop) intentionally does NOT pause
  the sky, fog, water or embers.
- The only seeded randomness is panel placement via the caller's `Rng`
  (xorshift port), satisfying the "no `randf()`" repo rule.
