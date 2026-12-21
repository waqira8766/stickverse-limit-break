# Godot Rebuild — Character Art Specs

Per-universe character art contracts for the Godot 4.8 rebuild. Each section is
owned by one worker; `godot/scripts/render_universe/<universe>_style.gd` modules
return geometry-parameter dictionaries + procedural SurfaceTool meshes consumed
by the rig builder (`godot/scripts/render/`). All geometry is original and
procedural — no ripped assets (fan prototype, names only, no commercial release).

---

## Bleach

Owner: W33 (`godot/scripts/render_universe/bleach_style.gd`, `class_name BleachStyle`).
5 fighters: `ichigo`, `aizen`, `kenpachi`, `byakuya`, `yamamoto`.

### API

- `BleachStyle.params(fighter_id, form := "") -> Dictionary` — flat typed
  geometry-parameter dict. Required keys (always present):
  `hair_type, hair_color, hair_scale, body_bulk, outfit_type, coat (bool),
  coat_color, shihakusho (bool), scarf (bool), scarf_color,
  weapon ("zangetsu"|"katana"|"nodachi"|"staff"), weapon_wrap (bool),
  bandages (bool), mask_fragment (bool), captain_haori (bool), cape (bool),
  aura_color, eye_color, accent_color` — colors are 6-digit hex strings
  without `#`. Form-only extras (`weapon_variant, glasses, eyepatch, scar,
  hair_bells, kenseikan, beard_color, beard_length, scarf_length,
  scarf_segments, petals, petal_rows, blade_rows, wings, horns,
  flame_skeleton, flame_tint, hogyoku_glint`) default to inert values.
- `BleachStyle.build_style_meshes(p, form) -> Dictionary` — named ArrayMeshes:
  `hair`, `weapon`, `accessories`, `scarf` (omitted when the param is off).
  SurfaceTool `PRIMITIVE_TRIANGLES` only, flat vertex colors, jitter seeded
  via `BleachStyle.style_rng(fighter_id, form)` (xorshift `Rng`, deterministic).
- `BleachStyle.scarf_anchor_points(p) -> PackedVector3Array` — secondary-motion
  anchor path (neck-local) mapped onto the rig's `sash_1..sash_2`/hair bones.
- Mesh local spaces: hair/accessories/scarf head- or neck-local (origin = head
  center, stickman head radius 0.16 m), weapon grip-local with +X along the blade.
- `universe_style.gd` (W29) is merged defensively via `load()` + `has_method`
  guard; Bleach table values take priority. `params()` never fails if W29 has
  not landed yet.

### Silhouette rules (premium anime-stickman identity — no generic humanoids)

- Hair is a hard silhouette: tapered SurfaceTool spikes with seeded jitter for
  ichigo (9 tight spikes) and kenpachi (13 tall wild spikes, `hair_scale 1.6`);
  swept-back plates for aizen; 7 long lagged strands + kenseikan ring clips for
  byakuya; bald scalp + 6-segment tapering beard chain for yamamoto.
- Captains read by the white haori over black shihakusho; ichigo reads by the
  oversized cleaver (shikai) or floor-length black coat (bankai) — never both.
- Every weapon is grip-local with a wrapped grip (`weapon_wrap`) and reads as
  a distinct length/width class: cleaver (wide slab, notched spine) > jagged
  nodachi (warped 5-segment edge) > katana (thin tapered blade, round guard) > staff.
- Cloth (scarf ribbon, coat tails) is segmented quads so the animator can lag
  each segment from the rig's secondary-motion bones; no single rigid planes.

### Form deltas (only overrides listed; base = `params(id)`)

| Fighter | Form | Delta |
| --- | --- | --- |
| ichigo | Shikai | blue reiatsu aura `5b9dff`, accent `cfe8ff` |
| ichigo | Bankai | long black coat `16121c`, **thin** zangetsu variant, bandages, aura `c62f3a`, hair_scale 1.25 |
| ichigo | Hollow Mask | `mask_fragment: true` (white jaw plate + red stripe), yellow eye `ffe24a`, aura `e03a2f` |
| ichigo | Full Hollow | mask fragment + 2 horn anchors, white hair `ece5d4`, aura `c22525` |
| ichigo | True Bankai | coat + thin blade, aura `ff3b30`, accent `63b6ff` |
| ichigo | Horn of Salvation | mask fragment + 2 bone horns, coat, aura `ff6a2a`, accent `2f4dff` |
| aizen | Hogyoku Fusion | cape, hogyoku chest glint (octahedron gem), 2 wing anchor pairs (membrane planes the VFX layer tracks), white/purple aura `b07cff` |
| aizen | Butterfly | cape, 4 wing anchors, hair_scale 1.4, aura `d0a6ff` |
| kenpachi | Eyepatch Removed | `eyepatch: false`, golden aura `f2c14e` |
| kenpachi | Shikai | red aura `e04a3a` |
| kenpachi | Bankai | crimson aura `c21f2a`, accent `120c0c` |
| byakuya | Shikai | 6 petal particle anchors (pink diamonds at seeded orbits), aura `ff9ec4` |
| byakuya | Bankai | 10 petal anchors in 2 rows, aura `ff6f9e` |
| byakuya | Senkei | cape, 4 floating blade rows behind shoulders, aura `ff4f86` |
| yamamoto | Shikai | flame aura `ff7a1a` |
| yamamoto | Bankai | **flame skeleton**: staff retinted `b3201f` + ember spikes along the shaft, aura `b3201f`, eye `ff5a2a` |

Form names match the `name` fields in `godot/data/fighters/<id>.json`
(`forms[].name`); unknown forms fall back to the base look.

### Palette (base forms, hex without `#`)

| Fighter | hair | eye | accent | aura (base) | outfit |
| --- | --- | --- | --- | --- | --- |
| ichigo | `f28c28` | `e8a34a` | `e8772e` | `7fb4ff` | black shihakusho `12101a`, no haori |
| aizen | `4a3022` | `6b4a2f` | `7a5cff` | `9fb4dd` | captain haori `ece7db`, glasses, hogyoku glint |
| kenpachi | `0e0c12` | `f2c14e` | `b03a3a` | `e8b84a` | captain haori `e6e0d2`, eyepatch + scar + 3 hair bells, bandages |
| byakuya | `0e0c14` | `9fb2d8` | `d98aa6` | `ffb7d0` | captain haori `ece7db`, white scarf ribbon `ece7db`, 5 kenseikan |
| yamamoto | bald, beard `e3ddd0` | `ffb347` | `c0392b` | `ffb347` | captain haori `e6e0d2`, staff |

Weapon materials: cleaver/nodachi slab `20242e`/`b9bec9`, katana steel `c9ccd6`,
thin bankai blade `101018`, grip wraps `d8d2c4`, accents from `accent_color`.
