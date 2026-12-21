# Toon Shader — Character Material Set (char/)

Owner: character shader worker (W53). Applies to `godot/shaders/char/*.gdshader`
and `godot/scripts/render_ext/toon_material.gd`. Top-level `godot/shaders/`
(W8) and `godot/shaders/arena/` (W27) are separate sets.

Renderer target: **GL Compatibility** (Vulkan GL / GLES 3). Everything here is
GL-safe: no compute, no SDFGI, no screen/SDF texture reads, no depth-texture
tricks. Textures are optional (ramp gradient only).

---

## `char_toon.gdshader` — uniforms

Spatial shader, `render_mode unshaded, cull_back, shadows_disabled, depth_draw_opaque`.
Lighting is art-directed from a fixed `light_dir`; there is no scene-light
dependency, so the two cel steps survive any quality preset.

### albedo (three-tone cel ramp)

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `base_color` | `vec3` | `(0.88, 0.86, 0.82)` | sRGB (`source_color`) | Lit tone |
| `mid_color` | `vec3` | `(0.52, 0.48, 0.58)` | sRGB | Middle band |
| `shadow_color` | `vec3` | `(0.22, 0.20, 0.34)` | sRGB | **Cool/desaturated shadow**, not black |
| `saturation` | `float` | `1.1` | 0.0–2.0 | Post-ramp saturation lift |

### ramp (NdotL control)

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `use_ramp_texture` | `bool` | `false` | — | Preferred path: sample gradient |
| `ramp_texture` | `sampler2D` | white | 1D gradient | x = remapped NdotL; set via `set_default_texture_parameter` or material |
| `light_dir` | `vec3` | `(-0.35, 0.62, 0.70)` | normalized | Fixed art direction |
| `step_lo` | `float` | `0.34` | 0.0–1.0 | shadow→mid threshold |
| `step_hi` | `float` | `0.64` | 0.0–1.0 | mid→light threshold |
| `edge_softness` | `float` | `0.015` | 0.0–0.25 | 0 = razor-sharp anime steps |

**Gradient vs. uniform fallback:** when `use_ramp_texture = true`, the tone is
`texture(ramp_texture, vec2(ndl, 0.5)).rgb` — author a 1×N or 256×1 gradient
(dark shadow on the left, light tone on the right) for smooth control. When
`false` (the default), the three uniform tones are stepped with
`smoothstep(step_lo ± edge_softness)` / `smoothstep(step_hi ± ...)`. Both paths
are always compiled; there is no runtime variant cost.

### rim (fresnel, per-fighter accent)

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `rim_color` | `vec3` | `(1.0, 0.84, 0.45)` | sRGB | ToonMaterial sets this from `accent` / form aura |
| `rim_direction` | `vec3` | `(0.30, 0.42, 0.85)` | normalized | Backlit key for the rim |
| `rim_power` | `float` | `2.4` | 0.0–8.0 | Fresnel exponent |
| `rim_strength` | `float` | `0.55` | 0.0–2.0 | Mix weight |

### specular (optional hard highlight)

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `specular_color` | `vec3` | `(1.0)` | sRGB | |
| `spec_strength` | `float` | `0.0` | 0.0–2.0 | **0 = disabled** (branch skipped) |
| `spec_power` | `float` | `32.0` | 1.0–128.0 | Blinn exponent |
| `spec_threshold` | `float` | `0.85` | 0.0–1.0 | `step()` gate → hard anime glint |

### emission (form energy)

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `emission_color` | `vec3` | `(0.0)` | sRGB | Additive; >1 feeds bloom where enabled |
| `emission_energy` | `float` | `0.0` | 0.0–4.0 | ToonMaterial sets 0.55 on form activation |

### game (runtime-driven)

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `flash_color` | `vec3` | `(1.0, 0.32, 0.26)` | sRGB | White-red mix; tint to taste |
| `flash_amount` | `float` | `0.0` | 0.0–1.0 | Damage flash, applied last (overrides all) |
| `dissolve` | `float` | `0.0` | 0.0–1.0 | Noise-thresholded `discard` |
| `dissolve_scale` | `float` | `6.0` | 0.5–32.0 | World-space noise frequency |
| `dissolve_edge_color` | `vec3` | `(0.55, 0.75, 1.0)` | sRGB | Edge burn |
| `dissolve_edge_width` | `float` | `0.06` | 0.0–0.25 | Band above threshold |

### GL Compatibility notes (per feature)

| Feature | GL Compat status |
| --- | --- |
| 3-tone cel ramp (uniform fallback) | ✅ pure ALU |
| Ramp gradient sample | ✅ regular 2D sampler, linear filter |
| Fresnel rim | ✅ pure ALU, `CAMERA_POSITION_WORLD` builtin |
| Hard specular | ✅ pure ALU; branch skipped when `spec_strength = 0` |
| Emissive | ✅ written into `ALBEDO` (unshaded); bloom is a post-FX choice, not required |
| Dissolve | ✅ analytic 3D value noise in the fragment shader — **no noise texture, no screen texture** |
| Damage flash | ✅ pure ALU |
| Shadows / SDFGI / screen texture / compute | ❌ deliberately unused (`shadows_disabled`, no `hint_screen_texture`) |

## `char_outline.gdshader` — inverted-hull outline

| Uniform | Type | Default | Range | Notes |
| --- | --- | --- | --- | --- |
| `outline_color` | `vec3` | `(0.045, 0.035, 0.07)` | sRGB | Ink tone |
| `outline_width` | `float` | `0.012` | 0.0–0.2 | World units of extrusion at 1 m camera distance |
| `width_scale` | `float` | `1.0` | 0.0–4.0 | **Per-object multiplier** (bulk/boss emphasis) |
| `fade_start` / `fade_end` | `float` | `18` / `34` | metres | Shrink hull with depth so far fighters don't grow noisy strokes |
| `outline_energy` | `float` | `1.0` | 0.0–2.0 | Ink brightness |
| `flash_*` / `dissolve_*` | mixed | — | — | Mirrored from the body material by `ToonMaterial.attach()` so the hull flashes/dissolves in sync |

**Technique.** `render_mode unshaded, cull_front` — the mesh is drawn with
front faces culled, so only the expanded backfaces remain as the stroke. In
`vertex()` the normal is transformed to view space, and the extrusion is
`outline_width * width_scale * view_depth` along the view-space normal. Because
perspective projection divides by depth, scaling extrusion by depth keeps the
**on-screen stroke width constant** as the fighter approaches or retreats —
this is the "scales with distance" screen-space consistency, and it needs no
viewport uniform and no screen-texture read. A tiny minimum push
(`0.0005`) guards against degenerate normals from non-uniform node scales, and
`VERTEX` is written back through `inverse(MODELVIEW_MATRIX)`.

**No z-fighting.** Front-face culling means the hull's front surface is never
rasterized; only backfaces, which sit strictly behind the body's frontfaces at
the silhouette and are occluded everywhere else by the depth buffer. Keep the
hull as a child of the body mesh with identity transform so the two share
depth exactly.

**Performance cost of the outline pass.** It is a full second render of the
fighter mesh (geometry ×2, fragments ≈ silhouette band only). With ~25 low-poly
stickman rigs (≤ 2 k tris each) this is negligible even at mobile budgets:
per-fighter it is +1 draw call, +1 vertex pass, near-zero fill (backfaces fail
the depth test off-silhouette). Budget impact only becomes visible with
high-poly skinned meshes or >10 visible fighters; `fade_start`/`fade_end` and
`width_scale = 0` (hide) are the intended quality-preset knobs.

---

## W6 RigBuilder integration snippet

```gdscript
const ToonMaterialScript := preload("res://scripts/render_ext/toon_material.gd")

func _apply_character_material(mesh: MeshInstance3D, style: RigStyleData,
		form: Dictionary) -> void:
	var palette: Dictionary = style.palette
	# Preferred: cached template -> per-fighter instance (shared Shader resource).
	var toon_shader: Shader = load("res://shaders/char/char_toon.gdshader")
	if toon_shader == null:
		# Fallback: shaders failed to load/compile — readable Standard, no outline.
		mesh.material_override = ToonMaterialScript._fallback_standard(palette, form)
		return
	var body := ToonMaterialScript.instance_for(palette, form)
	mesh.material_override = body
	var hull := ToonMaterialScript.attach(mesh, palette, form, 1.0)
	if hull == null:
		push_warning("Outline shader unavailable; rendering without ink outline")

# Runtime driving (per frame / on events):
func _set_fighter_fx(body: ShaderMaterial, hull: ShaderMaterial) -> void:
	ToonMaterialScript.set_flash(body, 0.8)      # damage flash 0..1
	ToonMaterialScript.set_dissolve(body, 0.35)  # form-swap / teleport 0..1
	# Keep the hull in sync:
	ToonMaterialScript.set_flash(hull, 0.8)
	ToonMaterialScript.set_dissolve(hull, 0.35)
```

`ToonMaterial.attach()` already copies `flash_*`/`dissolve_*` uniforms from the
body material into the hull at creation, so calling `set_flash` /
`set_dissolve` on both each frame (or only on the body before a dissolve, then
copying) stays consistent.

**Fallback contract.** All shader loads go through `ResourceLoader.exists` +
`load()` null checks inside `ToonMaterial._load_shader()`. If a shader fails to
load, `attach()` assigns a `StandardMaterial3D` (palette albedo, emission on
active forms) to the body mesh and returns `null` for the hull — the rig is
always visible, never black or missing. Cache: `_template_cache` keys on a
canonical `palette + form` hash; `instance_for()` duplicates the template so
flash/dissolve stay per-fighter while the `Shader` resource is shared.

## Ownership boundaries

- `godot/shaders/char/` — this set only (`char_toon`, `char_outline`).
- `godot/shaders/*.gdshader` (top-level, W8) and `godot/shaders/arena/` (W27)
  are separate; do not retune their uniforms from here.
- `.uid` files for the new shaders/scripts are generated by Godot on first
  project open and should be committed with the rest.
