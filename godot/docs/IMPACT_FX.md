# Impact FX (hit feedback layer)

Owner: impact VFX worker. Owns `godot/shaders/impact/*.gdshader` and
`godot/scripts/vfx/impact.gd` (`ImpactFx`). Does **not** own
`vfx_manager.gd` / `layers.gd` (W8) — W8 instantiates `ImpactFx` and calls it.

## Usage (W8 / VfxManager)

```gdscript
var impact_fx := ImpactFx.new()
add_child(impact_fx)
impact_fx.set_seed(match_rng_seed + 7)   # derived stream, keeps sim RNG untouched
impact_fx.set_quality(Settings.quality_level)

# per frame:
impact_fx.update(dt)

# on combat events (positions in world space, strength 0..1):
impact_fx.spawn_hit(pos, normal, strength, "heavy", Color(1.0, 0.8, 0.4))
impact_fx.spawn_parry(pos, strength)
impact_fx.spawn_screen(strength, 1.0)          # finisher
impact_fx.spawn_speedlines(screen_uv_of_target, strength)
```

## Event → effect mapping

| Event | Call | Effects |
| --- | --- | --- |
| hit (light) | `spawn_hit(..., "light", palette)` | burst quad, ~0.12 s |
| hit (heavy) | `spawn_hit(..., "heavy", palette)` | burst + vertical ring |
| slam / ground hit | `spawn_hit(..., "slam", palette)` | burst + flat xz ground ring |
| energy hit | `spawn_hit(..., "energy", palette)` | bright burst + vertical ring |
| void hit | `spawn_hit(..., "void", palette)` | dim/dark burst + ring |
| ultimateStart | `spawn_hit(..., "ultimate", palette)` + `spawn_screen(1.0, 1.0)` | double burst + dual rings + full-screen invert |
| block | `spawn_hit(..., "light", palette)` (small strength, normal-facing) | burst only |
| parry | `spawn_parry(pos, strength)` | energy burst + vertical ring + flash (inverted) |
| finisher / ultimateStart screen | `spawn_screen(strength, invert)` | posterized negative + chromatic split flash |
| dash / finisher emphasis | `spawn_speedlines(focus_uv, strength)` | radial ink speedlines (quality ≥ 1) |

## Uniform tables

### impact_burst.gdshader (spatial, additive, billboard)
| Uniform | Type | Range | Default | Notes |
| --- | --- | --- | --- | --- |
| color | vec3 | — | (1, 0.85, 0.5) | base tint; core is white-hot |
| life | float | 0..1 | 1.0 | script fades 1 → 0 over ~0.12 s |
| heat | float | 0..1 | 1.0 | 0 = cool ember, 1 = white-hot core + flare |

### impact_ring.gdshader (spatial, additive)
| Uniform | Type | Range | Default | Notes |
| --- | --- | --- | --- | --- |
| color | vec3 | — | (1, 0.9, 0.7) | tint |
| life | float | 0..1 | 1.0 | fade |
| ring_radius | float | 0..1.2 | 0.5 | script drives 0 → 1 over ~0.35 s |
| ring_speed | float | 0.5..6 | 2.5 | exposed for tuning; growth is script-driven for determinism |
| thickness | float | 0.02..0.25 | 0.08 | leading-edge softness |
| mode | int | 0..1 | 1 | 0 = ground (flat xz, keeps world transform), 1 = vertical billboard |

### hit_flash.gdshader (canvas_item, full-screen ColorRect)
| Uniform | Type | Range | Default | Notes |
| --- | --- | --- | --- | --- |
| amount | float | 0..1 | 0 | strength + lifetime fade (script-driven) |
| invert | float | 0..1 | 1 | posterized negative inversion mix |
| aberration | float | 0..8 | 2 | chromatic split, pixels |
| flash_white | float | 0..1 | 0.35 | additive white punch |

### speedlines.gdshader (canvas_item, full-screen ColorRect)
| Uniform | Type | Range | Default | Notes |
| --- | --- | --- | --- | --- |
| focus | vec2 | — | (0.5, 0.5) | focal point in screen UV |
| opacity | float | 0..1 | 0 | script fades over ~0.18 s |
| line_count | float | 32..128 | 72 | base layer count (layer 2 is 2.3×) |
| inner_radius | float | 0..0.4 | 0.18 | clear zone around focus |
| layers | int | 1..2 | 2 | quality-gated by script |
| aspect | float | 0.4..3 | 1 | viewport w/h, set by script |

## Caps and pools

- Simultaneous impact groups: **12** (oldest retired when exceeded).
- Burst quad pool: 24. Ring pool: 16. Exhausted pools overwrite, never allocate mid-match.
- Screen flash life: 0.22 s. Speedlines life: 0.18 s. Burst: ~0.12 s. Ring: ~0.35 s.
- Quality: 0 = single burst per hit, speedlines off; 1 = + layered bursts, speedlines 1 layer; 2 = full layering, speedlines 2 layers.
- Canvas layer 90 for the full-screen flash/speedlines (below HUD layers).

## Determinism

All variation (quad yaw jitter) comes from `set_seed(seed)` — a derived RNG
stream passed by the caller. No `randi()`/`randomize()`/`Math.random` in this
module; no wall-clock reads.

## Status / deviations

- `ring_speed`/`thickness` are shader uniforms but ring growth is script-driven (radius = age/life) so pacing is deterministic and pool-shared.
- Slam ring sits 0.02 m above the ground to avoid z-fighting.
