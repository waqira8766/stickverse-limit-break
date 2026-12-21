# Lighting & Presentation — Godot rebuild

Port source: `src/fighters/FighterView.ts` (blob shadow) and `src/core/Settings.ts` (quality presets). Presentation only — never feeds simulation (determinism rule in `AGENTS.md`).

## Files

| File | Purpose |
| --- | --- |
| `godot/scripts/render_ext/lighting_rig.gd` | `LightingRig` (Node3D): key/fill/rim lights + ambient `WorldEnvironment`, quality + theme API, hit flash |
| `godot/scripts/render_ext/shadow_blob.gd` | `ShadowBlob` (MeshInstance3D): procedural soft radial-gradient disc following a fighter |

## Preset behavior (`apply_quality(preset: int)`)

Preset index matches `QualitySettings.TIERS`: `0` low, `1` medium, `2` high, `3` ultra.

| Preset | Label | Realtime shadows | Directional shadow map | Blob shadow | Lights active | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | Swift (low) | **Off** | none | **Required** — primary ground contact | 3 (no shadow maps) | Cheapest tier; blob-only |
| 1 | Balanced (medium) | On (key only) | 1024 | Optional | 3 (1 shadow map) | First tier with directional shadows |
| 2 | Cinematic (high) | On (key only) | 2048 | Optional | 3 (1 shadow map) | |
| 3 | Limit Break (ultra) | On (key only) | 2048 | Optional | 3 (1 shadow map) | Same map size as high |

Rules:

- **Max 3 lights total**: 1 `DirectionalLight3D` (key, warm), 1 `OmniLight3D` (fill, cool, low energy), 1 `OmniLight3D` (rim, saturated per-theme). Ambient is free via `WorldEnvironment` — not a light node.
- **Only the key light casts shadows** (one directional shadow map max). Fill/rim have `shadow_enabled = false` at every tier — GL Compatibility omni shadows are not used.
- Low tier disables realtime shadows entirely; the `ShadowBlob` becomes the only ground-contact cue. Medium+ may combine blob + directional shadows.

## Theme palettes (`set_theme_palette_name(theme)` / `set_theme_palette(dict)`)

Six arenas. Palette keys: `key`, `fill`, `rim`, `ambient`, `background` (all `Color`). Rim is deliberately the most saturated channel — it is the anime edge light.

| Theme | Key (warm) | Fill (cool) | Rim (saturated) | Ambient | Background |
| --- | --- | --- | --- | --- | --- |
| `celestial` | 1.00, 0.94, 0.82 | 0.55, 0.66, 1.00 | 0.95, 0.72, 1.00 | 0.52, 0.56, 0.74 | 0.05, 0.05, 0.10 |
| `dragonball` | 1.00, 0.98, 0.90 | 0.75, 0.85, 1.00 | 1.00, 0.78, 0.25 | 0.60, 0.62, 0.72 | 0.10, 0.20, 0.42 |
| `onepiece` | 1.00, 0.93, 0.78 | 0.45, 0.78, 0.95 | 0.30, 0.95, 0.80 | 0.52, 0.62, 0.68 | 0.06, 0.22, 0.34 |
| `naruto` | 1.00, 0.90, 0.74 | 0.72, 0.72, 0.90 | 1.00, 0.55, 0.30 | 0.58, 0.55, 0.60 | 0.12, 0.10, 0.14 |
| `jojo` | 0.95, 0.88, 1.00 | 0.45, 0.40, 0.85 | 1.00, 0.35, 0.55 | 0.45, 0.42, 0.60 | 0.07, 0.05, 0.12 |
| `bleach` | 0.88, 0.94, 1.00 | 0.50, 0.60, 0.85 | 0.55, 0.85, 1.00 | 0.45, 0.52, 0.66 | 0.03, 0.05, 0.08 |

Energies (preset-independent): key 1.15, fill 0.35, rim 0.55, ambient 0.35 — chosen so the three sum to roughly one "sun".

## Light animation (`update(dt, elapsed)`)

- **Drift**: key light yaw wobbles ±0.035 rad over an 11 s period; energy breathes ±0.05 on a 1.7× slower cycle. Subtle by design — never reads as a light change.
- **Impact flicker**: the game calls `add_flash(strength)` (clamped 0..1.5) on hits. Flash adds up to +0.45 key energy, decays exponentially at 6.5/s and warms the key color briefly toward (1.0, 0.9, 0.8).
- `dt` here is presentation delta; `LightingRig` animates light only, so this is determinism-safe (nothing is read back into sim).

## Blob-shadow math (port of `FighterView.ts`)

Base footprint `1.75 × 1.05` at `y = 0.012` (TS `PlaneGeometry(1.75, 1.05)`, rotated flat). Given fighter height `h = max(y, 0)`:

```
scale   = clamp(1 - h * 0.09, 0.55, 1.1)      # FighterView.ts:302
opacity = clamp(0.75 - h * 0.1, 0.14, 0.75)   # FighterView.ts:305
```

API: `set_target(x, z, facing)` places the disc and rotates it with the fighter's visual yaw (elliptical footprint); `set_height(y)` applies the clamps above. The disc is an inline spatial shader: `blend_mix, unshaded, shadows_disabled, depth_draw_never`, radial `smoothstep(0.5, 0.12, d)` feather × uniform opacity, `cast_shadow` off.

**KO lesson — visibility is purely additive.** The blob only draws a dark translucent disc. It must never be used to hide a fighter: fighter visibility is owned by the fighter view. `set_enabled()` mutes the ground contact shadow only; hiding a fighter is always done elsewhere and the blob's `set_enabled(false)` never coincides with an invisible fighter body.

## Draw-call / cost notes

- Lighting adds **0 extra draw calls**; the rig is 3 light nodes + 1 `WorldEnvironment`.
- Shadow cost: exactly **1 directional shadow map** (medium+), none on low. No omni/spot shadow maps, ever.
- Each blob is **1 extra draw call per fighter** (2 per match), unshaded transparent quad — negligible on mobile; disable blobs on ultra only if combined with directional shadows for style, never for cost.
- No per-frame allocations: presets and palettes set properties once; `update()` writes transforms/energy only.

## Integration snippet

```gdscript
# In the match scene (wiring only — keep main.gd thin):
var lighting := LightingRig.new()
add_child(lighting)
lighting.apply_quality(quality_tier_index)          # 0=low .. 3=ultra
lighting.set_theme_palette_name("celestial")        # per arena

# One blob per fighter (created by the fighter view, not LightingRig):
var blob := ShadowBlob.new()
add_child(blob)
blob.set_enabled(true)

# Per presentation frame:
lighting.update(delta, elapsed_seconds)

# On a confirmed hit (presentation side):
lighting.add_flash(1.0)

# Per fighter per frame:
blob.set_target(x, z, visual_yaw)
blob.set_height(y)

# On quality change / arena change:
lighting.apply_quality(new_tier)
lighting.set_theme_palette_name("dragonball")
```
