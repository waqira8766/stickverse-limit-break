# Character Art — Universe Style Modules (Godot 4.8)

Procedural, premium anime-stickman character art. One shared contract file, one
module per universe. All geometry is built with SurfaceTool only (no imported
models); every part carries baked vertex colors + part color keys so the rig
builder (W6) can merge fighters into one skinned toon mesh and retint forms.

| File | Owner | Role |
| --- | --- | --- |
| `godot/scripts/render_universe/universe_style.gd` | W29 (shared base) | Contract + generic helpers, subclassed by all universe modules |
| `godot/scripts/render_universe/dragonball_style.gd` | W29 | Dragon Ball silhouettes + form geometry |

Other universe workers own their own `<universe>_style.gd` and their section
below. They subclass `UniverseStyle` read-only.

## Shared contract (all universes)

- **Two consumption modes (W6):** data-only (`resolve()` → geometry params
  Dictionary, build meshes yourself) or reference build
  (`apply(rig, style, form)` emits parts through `rig["add_mesh"]`).
- **Canonical geometry param keys** (see the `universe_style.gd` header for
  the full documented list): `hair_type, hair_scale, hair_length, spike_count,
  extra_spikes, horn_count, mane, body_bulk, body_scale, tail, tail_length,
  tail_thick, armor, armor_shift, body_tint, hair_color, hair_shadow,
  eye_color, aura_color, aura_tint, outfit, traits`.
- **Style Dictionary:** full TS `RigStyle` field names (`skin, skinShadow,
  hair, hairShadow, primary, secondary, accent, trim, boots, eye, aura,
  aura2, energy, hairType, outfit, scale, bulk, weapon, traits`). The exported
  fighter JSON carries a reduced palette; each universe module holds the full
  ported spec and `merged_style()` overlays JSON values on top.
- **Form Dictionary:** the fighter JSON form entry (`name, shortName, aura,
  vfxTags, appearance{hairColor, eyeColor, accent}`). Colors resolve from it;
  geometry deltas live in each module's form table.
- **Helpers (generic, shared):** `add_taper/add_tapered_limb` (limbs),
  `add_bulb/add_joint` (spheres), `add_cone/add_shard` (spikes, star shards),
  `add_dome/add_hair_cap` (skull caps), `add_slab/add_fin/add_disc` (plates,
  chest V, marks), `add_spike_cluster` (table-driven hair), `add_mane_sheet`,
  `add_hanging_strip` (sash), outfit shells (`add_gi_shell`,
  `add_armor_shell`, `add_vest_shell`, `add_headband`,
  `add_shoulder_plates`), `add_tail`, `aura_anchors` (VFX anchor points).
- **Bones:** CONTRACTS.md names. Secondary motion: `hair_1` back mane,
  `hair_2/hair_3` side tufts, `hair_4` band tails, `sash_1/sash_2` hanging
  strips, `tail_1/tail_2` tail chain (extension needed when `params.tail`).
  Expected rest positions are documented in `universe_style.gd`.
- **Determinism:** pure presentation, no RNG/time/delta; identical inputs
  always rebuild identical meshes, so W6 can pre-build every form and swap.
- **Identity rule:** clean tapered limbs, expressive head, strong silhouette —
  never a generic blocky humanoid.

---

## Dragon Ball (W29)

Silhouette language: star-cluster hair (cone + inner shadow cone per spike),
gi/armor/vest shells on a tapered stickman frame, and form-driven hair
geometry growth. Model faces +Z, +X = character's left.

### Goku — balanced, "the silhouette everyone knows"

- **Rules:** 11-spike star cluster (crown + back flame + side locks), every
  spike double-toned (inner shadow cone at 0.52). Hair cap bridges the head.
  Gi shell: orange lapels over a skin chest V, blue under-sleeves, blue wrist
  bands, belt knot, center sash strip (hips-bound) + two swinging skirt panels
  on `sash_1/sash_2`, shin wraps, cloth headband with two tails on `hair_4`.
- **Frame:** scale 1.02, bulk 1.02.
- **Forms (6):**

| Form | hair_scale | hair_length | extra_spikes | mane | hair | eyes | aura |
| --- | --- | --- | --- | --- | --- | --- | --- |
| base | 1.0 | 1.0 | 0 | — | `#14121a` | `#ffe36a` | `#ff8a1f` |
| SSJ | 1.15 | 1.25 | 5 | — | `#ffd84d` | `#67e8ff` | `#ffd84d` |
| SSJ2 | 1.20 | 1.35 | 5 | — | `#ffe36a` | `#8ff2ff` | `#ffe36a` |
| SSJ3 | 1.22 | 1.70 | 7 | yes | `#ffd84d` | `#7ff7ff` | `#ffdf4d` |
| GOD | 1.00 | 1.05 | 3 | — | `#e0453d` | `#ff9c8f` | `#ff4d6d` |
| BLUE | 1.10 | 1.15 | 4 | — | `#2dc4ff` | `#b6f5ff` | `#49b9ff` |
| UI | 1.05 | 1.10 | 4 | — | `#d6dbe8` silver | `#c9ecff` | `#d8e8ff` pale |

Refinement cones: extra ≥ 3 → long back flame + raised side locks; ≥ 5 → two
back shadow cones; ≥ 7 (SSJ3) → crown mass + waist-length mane sheets.

### Vegeta — rushdown, royal armor

- **Rules:** burning-crest flame cluster (7-segment main cone = the tallest
  spike in the roster), widow's peak inverted cone at the brow line (apex at
  y 0.085, base on the hairline), armor shell (breastplate dome, trim bands,
  center ridge, hip lappets, bracers, shin plates) + bulbous `shoulderArmor`
  plates on both shoulders. Blue/navy palette with gold accent.
- **Frame:** scale 1.0, bulk 1.05.
- **Forms (5):**

| Form | hair_scale | hair_length | extra_spikes | hair | eyes | aura |
| --- | --- | --- | --- | --- | --- | --- |
| base | 1.0 | 1.0 | 0 | `#17121c` | `#6fa8ff` | `#3f7dff` |
| SSJ | 1.20 | 1.30 | 3 | `#ffd84d` | `#7fc8ff` | `#ffd84d` |
| SSJ2 | 1.30 | 1.40 | 3 | `#ffe45c` | `#9fe8ff` | `#ffe45c` |
| BLUE | 1.20 | 1.30 | 3 | `#39c6ff` | `#b8f4ff` | `#3fa9ff` |
| SSBE | 1.26 | 1.36 | 3 | `#2b62e8` | `#a8d8ff` | `#2f7bff` |
| UE | 0.98 | 0.95 | 2 | `#2a1b30` dark | `#ffb0d0` | `#b45cff` |

Refinement: extra ≥ 2 → swept back flame cone; ≥ 3 → two back shadow cones.
UE keeps the hair dark (near-base scale) — only the aura turns destructive.

### Broly — grappler, the huge frame

- **Rules:** 9 heavy wild spikes (the four biggest double-toned), a hanging
  mane sheet off `hair_1`, heavy brow ridges. The whole spike cluster
  **stretches with body_bulk** (`stretch = 1 + (bulk-1)*0.8`), so his forms
  visibly grow. Vest shell (purple side panels + collar over skin) keeps the
  bulk reading as cloth, not fat. Thick tail (`tail_thick` 1.35, dark tip
  cone because bulk > 1.1).
- **Frame:** scale 1.12, bulk 1.20 base — the widest silhouette in the roster.
- **Forms (3):** all three raise bulk; hair goes from green-black to
  green-gold:

| Form | hair_scale | hair_length | body_bulk | hair | eyes | aura |
| --- | --- | --- | --- | --- | --- | --- |
| base | 1.0 | 1.0 | 1.20 | `#86c96a` green | `#d8ff7a` | `#8cff5a` |
| WRATH | 1.15 | 1.10 | 1.24 | `#7fc95a` | `#f6ff7a` | `#9bff5f` |
| SSJ | 1.30 | 1.25 | 1.28 | `#d9f05a` green-gold | `#b8fff0` | `#d4ff4d` |
| FP | 1.45 | 1.40 | 1.32 | `#b9ef4b` | `#e8fff8` | `#7dff3d` |

### Gohan — speed, the quiet apex

- **Rules:** short cut — two small crown spikes + a shadow-tone mid tuft, a
  nape shell bulb and two side boxes (no tall silhouette: he reads as the
  youngest Saiyan). Purple/crimson gi shell with the same wrist bands,
  skirt panels and headband as Goku.
- **Frame:** scale 1.0, bulk 1.02.
- **Forms (4):**

| Form | hair_scale | hair_length | extra_spikes | hair | eyes | aura |
| --- | --- | --- | --- | --- | --- | --- |
| base | 1.0 | 1.0 | 0 | `#17121b` | `#7fdcff` | `#ffd75c` |
| SSJ | 1.12 | 1.10 | 2 | `#ffd75c` | `#7ff0ff` | `#ffd75c` |
| SSJ2 | 1.20 | 1.20 | 3 | `#ffe45c` | `#9ff6ff` | `#ffe45c` |
| ULT | 1.02 | 1.00 | 0 | `#1a1620` dark | `#e8fbff` | `#f4f7ff` white |
| BEAST | 1.30 | 1.25 | 3 | `#e8e6f0` silver | `#ff3d6e` red | `#f3f0ff` |

Refinement: extra ≥ 2 → three lifted crown spikes (SSJ lift on a short cut).

### Frieza — zoner, smooth horned skull

- **Rules:** no hair shell at all. A deep glossy skull dome (radius 0.172,
  polar 109°, in the pale `hair` field `#e7e1f2`) extends the head, two swept
  horns (rx -1.25) sit at the skull sides, and a shadow-tone crown ridge pokes
  through the dome top so it reads sculpted. Slim armor shell (breastplate,
  ridge, plates) on the slimmest frame (scale 0.98, bulk 0.90). Long slim
  tail (`tail_length` 0.38) — it whips (Tail Spike normal).
- **Forms (3):** armor plates slim and lift as he sheds forms
  (`armor_shift`: shell z-scale 0.86 → 0.68, lappets dropped past 0.6);
  `body_tint` recolors skin/armor/hair at build time:

| Form | armor_shift | body_tint | eyes | aura |
| --- | --- | --- | --- | --- |
| base | 0.0 | none | `#ff3f6f` | `#ad6bff` |
| FINAL | 0.4 | none | `#ff4d7a` | `#b56bff` |
| GOLD | 0.8 | `#ffd24d` (gold body) | `#ff5a5a` | `#ffd24d` |
| BLACK | 1.0 | `#3a2450` (void body) | `#ff2e63` | `#9b5cff` |

### Palettes (ported from the TS specs — authoritative)

| Fighter | skin | skinShadow | hair | hairShadow | primary | secondary | accent | trim | boots | eye | aura | aura2 | energy |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| goku | `#1a1620` | `#0b0910` | `#14121a` | `#05050a` | `#e8541e` | `#173f8c` | `#ffb21f` | `#f6e7ce` | `#16131d` | `#ffe36a` | `#ff8a1f` | `#53b8ff` | `#ffd34d` |
| vegeta | `#241a22` | `#0d0a10` | `#17121c` | `#05040a` | `#e9e5da` | `#1d3f9b` | `#e8b64a` | `#adc4ec` | `#f2eee2` | `#6fa8ff` | `#3f7dff` | `#ffd84d` | `#8fc2ff` |
| broly | `#241a20` | `#100b10` | `#86c96a` | `#3e6b38` | `#5b2c8c` | `#26143f` | `#d8a542` | `#c9b3e8` | `#1c1424` | `#d8ff7a` | `#8cff5a` | `#d7ff8a` | `#b3ff66` |
| gohan | `#231a20` | `#0f0b10` | `#17121b` | `#050409` | `#5a2a8d` | `#96243a` | `#efc25a` | `#f1e5cc` | `#21182a` | `#7fdcff` | `#ffd75c` | `#8fe8ff` | `#ffe27a` |
| frieza | `#dcd6e8` | `#9a8bb5` | `#e7e1f2` | `#b6a9cc` | `#efeaf4` | `#5a2a86` | `#d3a63f` | `#c9b7e4` | `#efe9f6` | `#ff3f6f` | `#ad6bff` | `#5edcff` | `#d17bff` |

### Bone and anchor usage (Dragon Ball specifics)

- `hair_1` carries every back mane/flame cluster (all five fighters);
  `hair_2/hair_3` side locks (Goku, Vegeta, Broly); `hair_4` headband tails
  (Goku, Gohan). Frieza binds his dome/horns/ridge to `head` directly.
- `sash_1/sash_2` carry the gi skirt panels (Goku, Gohan); the narrow center
  sash strip binds to `hips` (short, mostly overlapped).
- `tail_1/tail_2` required for Broly and Frieza (fallback: `hips`).
- Aura anchors: `ground` (feet ring), `core` (chest flame), `halo` (crown),
  `palm_l/palm_r` (beam charge — Kamehameha/Galick Gun/Final Flash charge
  points), `tail_tip` (Broly/Frieza). Colors: `params.aura_color` +
  `params.aura_tint` (form-aware).
- `eye_color` feeds W6's face decal (form iris repaint); `body_scale`/`body_bulk`
  feed the rig root scale and limb radii (`root.scale = scale*bulk, scale,
  scale*bulk` per the TS rig).

---

## JoJo (W32)

Owner: W32 (`godot/scripts/render_universe/jojo_style.gd`, `class_name
JoJoStyle`; stands: `godot/scripts/render_ext/stand_rig.gd`, `class_name
StandRig`). 5 fighters: `jotaro`, `dio`, `giorno`, `josuke`, `diavolo`.
**Signature feature:** every JoJo fighter carries an independently animated
STAND (`StandRig`, below). JoJo colors keep the `#` prefix exactly as exported
in the fighter JSON `style.palette`. Stands are silhouettes with strong shape
language, not realistic bodies.

Module note: `JoJoStyle` is a self-contained pure static spec module (extends
RefCounted, no `UniverseStyle` subclass) — W29's shared contract helpers are
not required to consume it; W6 reads the dictionaries below directly. The
orchestrator may reconcile routing later; this section is append-only by W32.

### API (JoJoStyle — pure static spec module, no meshes)

- `JoJoStyle.geometry(fighter_id, palette := {}, appearance := {}) -> Dictionary`
  — full geometry-param dict. `palette` = fighter JSON `style.palette`
  (re-tints hair/coat/accent/skin/aura roles); `appearance` = a form's
  `appearance` fields (`hairColor`, `eyeColor`, `accent`, `aura`) and wins over
  both. Unknown ids return `{}`. Silhouette booleans are canon-fixed — a
  palette swap never removes Jotaro's cap.
- Required keys (always present): `hair_type ("cap"|"swept"|"braid"|
  "pompadour"|"spotted"), hair_color, hair_scale, body_bulk, outfit_type
  ("long_coat"|"bare"|"suit"|"school"), hat (bool), hat_merge_hair (bool),
  coat (bool), coat_color, chain (bool), heart_motif (bool), star_mark (bool),
  headband (bool), aura_color, eye_color, accent_color`.
- Additive keys: `hair_shadow_color, secondary_color, trim_color, skin_color,
  aura2_color, heart_style ("solid"|"cutout"), cap_brim, fangs, braid_crown,
  ladybug, front_mass, school_jacket, hair_spots, hair_spot_color, leopard,
  fishnet`.
- `JoJoStyle.hair_tones(params) -> PackedStringArray` — multi-tone hair draw
  order: base, shadow, spot overlay (diavolo only).
- `JoJoStyle.tint_bands(params) -> Array` — fishnet visual via tint bands
  (diavolo): `{ t0, t1, color, alpha }` in torso parameter space (t 0 at hips,
  1 at neck) so any spine proportions work. Empty for the others.
- `JoJoStyle.motifs(params) -> Array` — hand-placed motif decals:
  `{ kind ("star"|"heart"|"ladybug"|"anchor_pin"|"spot"|"fang"), anchor
  (contract bone name), side (""|"l"|"r"), offset (Vector3, anchor-local,
  **negative z faces the opponent**), size, color, roll_deg }`. Deterministic
  fixed placement — no seeded scatter.

### Fighter silhouette rules

| Fighter | Silhouette rules |
| --- | --- |
| jotaro | Cap MERGED into the hairline (`hat`+`hat_merge_hair`+`cap_brim`): dome cap + short brim shading the eyes, one mass with the hair (never a separate floating hat). Long coat (skirt hangs from `sash_1/sash_2`), gold `chain` at collar/belt, `star_mark` plate on chest-shoulder + cap back (see `motifs()`). Heavy stance (`body_bulk 1.06`). |
| dio | Blond `swept` hair blown back (`hair_scale 1.16`), BARE chest (`outfit_type "bare"`) — no collar/lapel mass; heart motifs on headband, chest and knees (`heart_style "solid"`); heart `headband` across the hairline; vampire FANGS: two small ivory cones at the mouth line (motif kind `fang`). Golden aura. |
| giorno | Three `braid` rolls crown the head (`braid_crown` + `headband`): the braid doubles as the headband silhouette. Pink fitted `suit` (no coat skirt), heart CUTOUTS on the chest (`heart_style "cutout"` — skin-filled hearts read as holes), ladybug accents on chest + forehead. |
| josuke | TALL pompadour: `hair_scale 1.42` + `front_mass` (the swept-up front mass reads as a single tall fin, not spiky tufts). `school` uniform: short gakuran jacket (`school_jacket`, NOT a coat — no skirt lag), gold anchor pin on the chest. |
| diavolo | `spotted` multi-tone hair: pink base + dark spot overlay (see `hair_tones()`). Leopard-spot accents on torso/upper arms (motif kind `spot`), fishnet via `tint_bands()` over the bare torso, bare chest like dio but patterned — the only JoJo fighter whose skin is drawn through tint bands. |

### Stand silhouettes (StandRig — spectral, independently animated)

Mapping (`StandRig.stand_id_for_owner(fighter_id)`): jotaro→`star_platinum`,
dio→`the_world`, giorno→`gold_experience`, josuke→`crazy_diamond`,
diavolo→`king_crimson`.

| Stand | Shape language (procedural SurfaceTool silhouette) |
| --- | --- |
| star_platinum | Broadest shoulders (beveled gold slabs on both deltoids), warrior HEAD CREST fin running front-to-back, big fists, round icy eyes. Violet body, gold accents. |
| the_world | TWIN HORNS angled up-out from the head, heart plate centered on the chest, narrow slit eyes. Gold body, red heart accent. |
| gold_experience | SLENDER: thinnest radii + narrowest stance of the five. Ladybug discs on chest + forehead. Almond mint eyes. Magenta body, red accents. |
| crazy_diamond | ANGULAR: beveled slab plates on shoulders + forearms, diamond (rhombus) motifs on chest + head. Pale silver body, pink accents, lavender eyes. |
| king_crimson | Tallest + heaviest. Horned PALE FACE PLATE masking the face (eyes float in front of it), twin crimson horns, arrow/chevron motifs stacked down the torso + one per forearm. Angry green slit eyes. |

All stands: humanoid silhouette with tapered limbs + distinct head/eyes, hover
slightly off the ground (spectral), unshaded alpha materials, no shadow
casting, punch-fist glow.

### Stand-rig API contract (W6/W7 consume this)

`StandRig extends Node3D` — a standalone entity, NOT skinned to the fighter
skeleton and NOT driven by sim state (requirement 59). Add it to a STATIONARY
group (arena root); never parent it to the moving fighter node — it tracks the
owner in world coordinates.

```gdscript
var stand: StandRig = StandRig.new()
arena_root.add_child(stand)
stand.build(StandRig.stand_id_for_owner(fighter.id), fighter.style.palette, quality)
# every render frame (NOT the fixed sim step):
stand.set_owner_transform(sim.x, sim.y, sim.z, sim.facing)
stand.update(delta, fight_time)
# events:
stand.punch(clampf(move.damage / 100.0, 0.0, 2.0))  # on move COMMIT (like TS punchNow)
stand.guard()                                        # every frame while blocking
stand.fade(alpha)                                    # form up/down, ultimate intro
stand.set_visible(false)                            # only on ragdoll takeover / round reset
```

- `build(stand_id, palette, quality) -> StandRig` — quality 0/1/2 changes
  radial/cap counts only (never motion). Accepts the JSON 6-key palette (canon
  stand colors win) or the richer roster palette (`aura`/`aura2`/`eye` override).
- `set_owner_transform(x, y, z, facing)` — facing 1.0 = +x / -1.0 = -x
  (FighterSim `facing` convention). The stand eases to a flank slot
  (x+facing·0.62, y+0.08 hover, z−0.32 depth) with a fixed exponential lag.
- `punch(power)` — counter-punch envelope (rise 0.07 s / hold 0.06 / fall
  0.34), power scales reach + fist swell; repeated calls alternate arms
  (barrages read as a rapid rush). Punches cancel the guard stance.
- `guard()` — arms-crossed stance; call every frame while the owner blocks
  (holds 0.35 s after the last call).
- `fade(alpha)` — 0..1 spectral presence, eased; `fade(0)` is the only way the
  body dissolves on its own.
- `set_visible(bool)` — hard show/hide.
- `update(dt, elapsed)` — render-frame presentation only; `dt` drives lag,
  `elapsed` drives idle bob phase.
- `snap()` — teleport the lag (round start).
- Bone mimic: `bone(name) -> Node3D` / `bones()` expose the contract pivots
  (hips, spine, chest, neck, head, shoulder_l/r, upperarm_l/r, lowerarm_l/r,
  hand_l/r, thigh_l/r, shin_l/r, foot_l/r) for W7 ultimate choreography;
  `update()` rewrites them each frame, so external control means not calling
  `update()` and driving bones directly.

**KO/visibility policy (binding):** built rigs are VISIBLE by default and hide
ONLY via `fade(0)` / `set_visible(false)`. The rig never auto-hides on `ko` or
round events — the battle view hides it exactly when the fighter rig hides
(only when a ragdoll actually takes over). Determinism: no `Rng`, no
wall-clock, no OS ticks anywhere in StandRig; identical `update(dt)` sequences
produce identical motion.

