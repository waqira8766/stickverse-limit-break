# Forms & transformation visuals (W34) — `FormLayer`

Port of `src/fighters/FormLayer.ts` for the Godot 4.8 rebuild. The form is
pure data in `data/fighters/*.json`; this layer is the visible half: cheap
primitive accessories parented to the rig plus material-overlay tints on the
rig's own meshes. Presentation only — it never writes combat state and owns
no timers (the view passes `dt`/`elapsed` into `update()`).

| File | Contents |
| --- | --- |
| `scripts/render_ext/form_layer.gd` | `class_name FormLayer` (Node3D), all 8 accessory families |
| `scripts/render_ext/form_layer_test.gd` | headless SceneTree suite: `godot --headless -s scripts/render_ext/form_layer_test.gd` |

## Form data → visual result

| Form field | Visual result |
| --- | --- |
| `aura` | primary accessory + light colour (aura planes, ground ring, omni light, long-hair sheets, susanoo shell, stand tint base) |
| `aura2` (optional) | secondary colour (ground ring/planes core, orbs, wings blend, chakra shell) |
| `appearance.hairColor` | hair meshes tint 0.72 toward it (TS `HAIR_TINT`) |
| `appearance.eyeColor` | eye meshes tint 0.9 toward it |
| `appearance.accent` | body/outfit meshes tint 0.24 toward it (TS tints toward `aura`; Godot prefers `accent`, falling back to `aura`) |
| `vfxTags` | accessory families, see below |
| `name`, `shortName`, `multipliers`, `meterCost`, `durationTicks`, … | **not visual** — sim-side only |

Tints are `material_overlay` duplicates of each mesh's active material; the
base material is never modified, and `restore_base()` simply drops overlays.

## vfxTags → accessory family

Tag matching is case-insensitive and ignores `_` (`truthOrbs` ≡ `truth_orbs`).
Unknown tags are ignored by design (TS parity).

| Family | Triggered by JSON tags | Visual |
| --- | --- | --- |
| `aura` | `aura`, `standAura`, `godKi`, `haki`, `reiatsu`, `demonAura`, `extraBlades`, plus colour variants (`redAura`, `goldKi`, `greenKi`, `blackKi`, `whiteKi`, `goldenReiatsu`, …) | two crossed additive planes spinning around the body + ground ring + one `OmniLight3D` |
| `crackle` | `lightning`, `<colour>Lightning`, `crackle` | two rotating torus flares (TS) + 4 seeded lightning arcs jumping between random bone pairs |
| `wings` | `wings`, `wingedArmor` | two procedural two-triangle feather fans anchored at the back/chest, flapping |
| `orbs` | `truthOrbs` | 6 black orbs orbiting the chest; TS phase offset + a positional damp give the lag |
| `susanoo` | `susanoo` | translucent ribs + skull + arm shells anchored to chest/head/upperarm bones (heavy tint) |
| `chakra` | `bijuCloak`, `chakraArms` | body-hugging additive shell around the chest + chakra arm shells (lighter tint) |
| `hair` | `longHair`, `whiteHair`, **or** any active form when `hair_type` is spiky/upright/flame/wild | additive long-hair sheets on the hair bone + the rig's hair meshes swap to a grown scale |
| `stand` | any active form **when the rig has a stand** (`standAura` only brightens it) | spectral Stand (see delegation below) |

## Visibility contract (the KO invisibility lesson)

* Every accessory is **built visible** — nothing is ever constructed hidden.
* Accessories are hidden **only** by an explicit pass that runs when the
  form/tag is absent: `apply_form()`, `restore_base()`, `set_visible(false)`.
  `attach()` leaves every family visible; the view must settle right after
  with `restore_base()` (untransformed fighter) or `apply_form(form)`.
* `restore_base()` and `apply_form(null)` restore base colours/scales and
  hide accessories only. **The rig is never hidden** — root, meshes, their
  visibility and base materials stay exactly as the rig builder left them.
  Fighter visibility belongs to the fighter view (rig hides only when a
  ragdoll actually spawns).
* `set_visible(false)` hides accessories (and the form light) but never the
  rig — use it for KO/ragdoll hand-offs. (It shares the name of Node3D's
  `visible` property setter on purpose; in Godot 4.x property setters are not
  bound ClassDB methods, so the script method redeclaration is legal.)

## Rig builder anchor contract

`attach(rig)` reads the RigBuilder rig Dictionary:

| Key | Required | Used for |
| --- | --- | --- |
| `root: Node3D` | yes | parent of the layer; also mesh fallback scan |
| `skeleton` | no | accepted and stored, reserved for rig-side tooling |
| `bones: {String -> Node3D}` | yes (may be partial) | anchors below |
| `meshes: [MeshInstance3D]` | yes (else scanned from `root`) | hair/eye/outfit tint + hair scale swap |
| `hair_type: String` | no | spiky/upright/flame/wild keeps the `hair` family on for any form |
| `stand_style: "spectral"\|"giant"` / `has_stand: bool` | no | enables the `stand` family; `giant` scales the fallback stand 1.35 |
| `fighter_id: String` | no | stand delegation: resolved via `StandRig.stand_id_for_owner` |
| `palette: Dictionary` / `quality: int` | no | passed to `StandRig.build` (fighter `style.palette`; quality 0..2) |
| `fx_seed: String` | no | seed for the lightning arc Rng stream (presentation only) |
| `anchors: {back, chest, hair}` | no | explicit anchor Node3Ds, checked before `bones` |

Bone proxies read by name: `chest` (aura/orb/shell centre), `head` (shell
skull, arc endpoint), `hand_l/r`, `shoulder_l/r`, `foot_l/r` (arc endpoints),
`upperarm_l/r` (shell arms), `hair_1..hair_4` (long-hair sheets; the pose
library maps TS `hairBack` → `hair_1`). Missing bones fall back to documented
bind-pose offsets, so the layer works with a partial rig.

**Requirements on the rig builder:** bone proxies are Node3D with **unit
scale** (accessories parented to them use bone-local offsets); mesh names
containing `hair`/`eye` select the tint kinds; hair meshes may carry any base
scale (it is recorded and restored).

## StandRig delegation

When `ClassDB.class_exists("StandRig")` (W32's
`scripts/render_ext/stand_rig.gd`) and the rig declares a stand, FormLayer
instantiates it inside the `form_stand` group and maps its real API (every
forward is `has_method`-guarded, so other stand implementations still work):

| FormLayer call | StandRig mapping |
| --- | --- |
| `attach(rig)` | `build(stand_id_for_owner(rig.fighter_id), rig.palette, rig.quality)` — only when `fighter_id` resolves to a stand; otherwise the node stays unbuilt (cheap, still the family's visible child) |
| `update(dt, elapsed, attacking)` | `update(dt, elapsed)` + `fade(presence)` — form intensity drives the spectral alpha |
| `set_pose(x, z, facing, ...)` | `set_owner_transform(x, 0.0, z, facing)` |
| `punch_now()` | `punch(1.0)` |
| `restore_base()` | `fade(0.0)` — the StandRig way to dismiss the body |
| `apply_form(form)` | forwarded only if the delegate declares `apply_form` (the real StandRig colours itself from `rig.palette` at build) |

Without the class — or for a rig without `stand_style`/`has_stand` — the TS
fallback stand is built instead (blobby spectral segments, glide easing 0.32,
idle opacity 0.26, counter-punch swing).

**Placement note:** StandRig tracks its owner in world coordinates and expects
to sit in a stationary group (arena root). FormLayer keeps the delegate under
`form_stand` so the family visibility switch works; if the rig root itself
moves, the battle view should reparent the delegate (or drive it through its
own `set_owner_transform`).

## API (view calls, in order)

| Call | Purpose |
| --- | --- |
| `attach(rig: Dictionary)` | build everything visible under the rig |
| `restore_base()` / `apply_form(form)` (or `null`/`{}`) | settle base look vs. a form |
| `set_aura_intensity(t: float)` | presence target 0..1 (fade in 11/s, out 7/s) |
| `set_energy(e: float)` | energy scalar feeding the boost term (TS `update` arg) |
| `set_pose(x, z, facing, walk_phase, walking)` / `punch_now()` | stand tracking |
| `update(dt: float, elapsed: float, attacking: bool)` | per-rendered-frame animation |
| `set_visible(bool)` | accessories-only kill switch (never the rig) |
| `family_group(family) -> Node3D`, `has_family`, `get_form`, `get_tags`, `get_presence` | introspection |
| `detach()` | TS `dispose()`: clears overlays/scales, frees accessories, unparents |

## Deltas from the TS original (all presentation-only)

1. **Aura silhouette**: crossed additive planes instead of the back-side
   sphere shell (Godot-side brief); ground ring + light kept from TS.
2. **Lightning arcs**: seeded arcs between bone pairs added on top of the TS
   torus flares, using the deterministic `Rng` presentation stream.
3. **Colour-variant aura tags** (`redAura`, `goldKi`, `*Reiatsu`, `*Ki`)
   resolve to the aura family — TS left them inert, dropping the glow.
4. **susanoo/chakra split**: TS merged them into one avatar shell with a
   `heavy` flag; Godot exposes two families with the same opacity rule.
5. **Idle stand**: TS kept a faint stand for stand users even with no form;
   the visibility contract wins here — `restore_base()`/`apply_form(null)`
   hide it. While a form is up, the faint-idle opacity rule still applies.
6. **Tints**: TS vertex-colour tinting became per-mesh `material_overlay`
   duplicates (Godot meshes don't share a vertex-colour buffer with the rig).
