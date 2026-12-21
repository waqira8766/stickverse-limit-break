# Arena FX Wiring (W27)

`ArenaFx` (`godot/scripts/vfx/arena_fx.gd`) composes the full arena atmosphere
for a stage universe. Presentation-only: drive it from the render frame clock,
never sim ticks.

## 3-line integration for the stage builder

```gdscript
var fx := ArenaFx.new()                                   # keep one per arena instance
var atmosphere: Node3D = fx.build_for_stage(universe_id, palette, quality)  # quality 0..2
stage_root.add_child(atmosphere)                          # then per frame: fx.update(delta, elapsed)
```

On teardown: `fx.dispose()` and `atmosphere.queue_free()`.
`universe_id` is the `universe` field of `godot/data/stages.json`
(`celestial | dragonball | onepiece | naruto | jojo | bleach`; unknown ids get
the neutral preset). `palette` accepts `Color`, `"#rrggbb"` and snake/camel
keys — see `godot/docs/ARENA_SHADERS.md` for the full parameter tables.

## Per-theme composition (build_for_stage)

| theme | sky preset | layers |
| --- | --- | --- |
| celestial | cloudsea (stars 0) | sky + calm fog |
| dragonball | warm clouds, stars 0.35 | sky + fog + **sparks** (crater embers, accent tint) |
| onepiece | dense bright clouds | sky + fog + **water sheet** (ocean plane) |
| naruto | medium clouds | sky + storm fog + **water sheet** (thin plane at y=0.02) |
| jojo | sparse clouds, stars 0.8 | sky + fog + **halftone panels** (quality+1 panels, seeded Rng) |
| bleach | dark clouds, stars 0.9 | sky + fog + **reishi motes** (sparks at half budget) |

Spark budgets by quality: 40 / 120 / 320 (bleach halves it).

## Granular API

`build_sky(sky_type, palette) -> MeshInstance3D`,
`build_fog(palette) -> MeshInstance3D`,
`build_water(palette) -> MeshInstance3D`,
`build_sparks(palette, count) -> MeshInstance3D`,
`build_panels(palette, count, rng) -> Array[MeshInstance3D]` — all return
nodes that are NOT in the tree, names stable, shadows off. Materials are
unique per node; retint freely, but never set `time` — `update(dt, elapsed)`
owns it.

## Verification

- `godot/tests/arena_fx_test.gd` — all 6 ids build >0 children, `update()` x120 stable, dispose clears state.
- `godot/scenes/arena_fx_probe.tscn` — renders each theme, saves PNGs to
  `docs/evidence/arena_fx_probe/`, logs mean brightness/variance per stage.
