# DESIGN — Stickverse: Limit Break

> **Status:** Godot 4.8 project — 25 fighters (325 moves, 74 forms, 25 ultimate cinematics, 6 stages), deterministic 60 Hz GDScript simulation, Jolt Physics (Godot default), GL Compatibility renderer.

This document describes the combat rules, roster, controls, visual direction, progression systems, and arena/stage plan for Stickverse: Limit Break. Known current limitations are marked honestly throughout.

---

## Combat Rules

### Core Philosophy

Stickverse: Limit Break is a **2.5D anime stickman fighting game** built in **Godot 4.8** (GDScript, GL Compatibility) with:

- **Deterministic simulation** at fixed 60 Hz (`SimConst.FIXED_HZ = 60`)
- **Frame-data-driven combat** with startup/active/recovery timing
- **Data-driven design** — fighters, moves, hitboxes, forms, cinematics, audio mappings, and stages live in JSON under `godot/data/`
- **No ripped assets** — all visuals, rigs, animation, textures, and music are procedural/original, and shipped SFX/ambience are CC0 1.0 (see [ATTRIBUTION_GODOT.md](ATTRIBUTION_GODOT.md))

### Simulation Layer

- All combat state advances in **integer ticks** (1 tick = 1/60 second)
- Simulation, AI, and ability logic never read wall-clock time (`Time`, `OS.get_ticks_*`) or render `delta`
- Seeded RNG (`Rng` in `scripts/core/rng.gd`, xorshift128) per match for deterministic AI/variation
- `randi()`, `randf()`, and `randf_range()` are **forbidden** in simulation code
- Input is sampled once per simulation tick into an immutable input frame (`SimInput`)
- Hitstop pauses fighter/attack/projectile ticks, **not** VFX presentation, camera, or UI

### Move Structure

Each fighter has:

| Category | Count | Description |
| --- | --- | --- |
| Normals | 8 | Light chain (3), Heavy, Forward Heavy, Down Heavy, Air Light, Air Heavy |
| Specials | 4 | Unique abilities with cooldowns, projectiles, teleports, zones, counters |
| Ultimate | 1 | Cinematic finisher requiring 100 meter |

#### Normal Set Mapping

```text
lightChain: [n0, n1, n2]    // 3-hit light chain
heavy: n3                   // Ground heavy
forwardHeavy: n4            // Forward launcher
downHeavy: n5               // Low/crouch heavy
airLight: n6                // Air light
airHeavy: n7                // Air heavy
```

#### Chain Graph

```text
n0 → n1
n1 → n2 | n3
n2 → n3 | n4
n3 → n4
n6 → n7
```

Chain windows start on the contact tick and last through recovery. Directional chains are resolved: the chain resolver honours `requiresForward`/`requiresDown`, so holding forward or down inside the window selects the matching candidate (for example `n3 → n4`, the forward launcher).

### Frame Data

Each move defines:

- **Startup frames**: 3–24 ticks (clamped), varied by archetype/weapon
- **Active frames**: 3–6 ticks with hitbox windows (`hits[]`)
- **Recovery frames**: 14–40+ ticks
- **Hitbox**: forward offset from `reach`, height from hit level and motion tag
- **Damage/Hitstun/Blockstun/Hitstop/Knockback**: numeric values, archetype-adjusted
- **Hit levels**: low, mid, high, overhead

Heavy/overhead normals receive guard damage. Launchers and knockdowns apply vertical knockback and bounce.

### Defense Systems

#### Block
- Height-sensitive: stand vs crouch guard based on incoming hit level
- Guard meter depletes on blocked attacks
- Guard break state when meter is exhausted

#### Parry
- Tap block just before impact (8-tick parry window)
- Successful parry steals the turn, gains meter, and staggers the attacker
- Parry timing is tracked per fighter by the AI habit model

#### Counter
- Some specials have invulnerable/counter windows
- Counter specials can be used as reads against predictable attacks

### Combo & Juggle System

- **Damage scaling**: damage reduces with combo length
- **Launcher routes**: specific normals launch opponents for air combos
- **Air strings**: chain attacks while opponent is airborne
- **Ground bounces**: certain moves cause ground bounce for extended combos
- **Max combo**: base limit increased by `comboCapacity` upgrade

### Meter System

- **Build meter** by attacking, charging, parrying, and surviving
- **Spend meter** on specials, Limit Break transformation (50 meter), and cinematic ultimate (100 meter)
- **Meter discipline**: CPU preserves 100 meter for ultimate and spends only when safe

### Special Abilities

Specials use generic ability keys inside `MoveDef.ability`:

| Kind | Description |
| --- | --- |
| `beam` | Close/mid-range energy blast |
| `projectile` | Ranged attack |
| `bomb` | Slow, large-radius explosion |
| `rush` | Multi-hit dash attack |
| `barrage` | Rapid multi-hit attack |
| `teleport` | Invulnerable movement |
| `slam` | Leaping ground attack |
| `zone` | Area-of-effect field |
| `counter` | Timed counter attack |
| `grab` | Command grab/throw |
| `stand` | Spectral barrage |
| `clone` | Creates a clone/decoy |
| `buff` | Power-up effect |
| `meteor` | Diving AoE attack |

### Cinematic Ultimates

- Duration: 480–660 ticks (8–11 seconds)
- Cost: 100 meter
- Features: deterministic tick-based beat timelines (`godot/data/cinematics/*.json`), camera choreography, letterboxing, impact frames, and a single `damage` finish beat
- **Current limitation**: 25 ultimate camera timelines are template-generated rather than individually hand-choreographed

---

## Roster

### 25 Fighters Across Five Anime Universes

| Universe | Fighters | Status |
| --- | --- | --- |
| Dragon Ball | Goku, Vegeta, Broly, Gohan, Frieza | Data complete (JSON), procedural clips baseline |
| One Piece | Luffy, Zoro, Sanji, Shanks, Law | Data complete (JSON), procedural clips baseline |
| Naruto | Naruto, Sasuke, Madara, Kakashi, Obito | Data complete (JSON), procedural clips baseline |
| JoJo's Bizarre Adventure | Jotaro, DIO, Giorno, Josuke, Diavolo | Data complete (JSON), procedural clips baseline |
| Bleach | Ichigo, Aizen, Kenpachi, Byakuya, Yamamoto | Data complete (JSON), procedural clips baseline |

Each fighter JSON under `godot/data/fighters/<id>.json` defines 13 moves (8 normals + 4 specials + ultimate): **325 moves** and **74 forms** across all 25 fighters, with 25 matching ultimate timelines in `godot/data/cinematics/`.

### Starting Fighters

Five starters are available immediately (`godot/data/roster_manifest.json`):
- Goku (Dragon Ball)
- Luffy (One Piece)
- Naruto (Naruto)
- Jotaro (JoJo's Bizarre Adventure)
- Ichigo (Bleach)

### Fighter JSON Structure

See [`../CONTRACTS.md`](../CONTRACTS.md) and [`ROSTER_DATA.md`](ROSTER_DATA.md) for the authoritative schema (`id`, `universe`, `name`, `archetype`, `stats`, `style`, `normalSet`, `specials`, `ultimate`, `moves`, `forms`, `challenge`, `unlockCost`).

### Forms (Transformations)

Each fighter has sequential temporary upgrades:

- **Stat multipliers**: damage, defense, speed
- **Upgraded special**: one special is enhanced per form
- **Aura/emissive changes**: visual transformation indicators via `FormLayer` (`scripts/render_ext/form_layer.gd`)
- **Unlock**: requires mastery threshold + currency cost

**Current limitation**: Forms apply stat multipliers, upgrade one special each, and layer `FormLayer` visuals (aura, hair/eye/outfit accents, `vfxTags` consumers). Unique form outfits and per-form movesets are still future authoring work.

### Known Roster Limitations

1. **Procedural clips are baseline**: move animations are parameterized procedural clips, not hand-keyed
2. **Shared motion grammar**: some universes share motion profiles
3. **Stand users**: JoJo fighters use primitive Stand/spectral silhouettes and `vfxTags`-driven effects, not full synced second rigs
4. **Weapon geometry**: blade/staff meshes are procedural baselines alongside weapon-arm clip arcs
5. **Unique silhouettes**: per-fighter secondary motion and costume polish remain ongoing art work

---

## Controls

Default bindings are defined in `godot/scripts/input/keyboard_source.gd` and can be remapped at runtime (`scenes/ui_ext/remap_panel.tscn`).

### Keyboard (P1)

| Action | Key |
| --- | --- |
| Move Left | `A` |
| Move Right | `D` |
| Crouch | `S` |
| Jump / Double Jump | `W` |
| Dash (ground / air) | `Space` |
| Block — tap for parry window | `Shift` |
| Light attack | `J` |
| Heavy attack | `K` |
| Special 1 | `L` |
| Special 2 | `I` |
| Special 3 | `O` |
| Special 4 | `P` |
| Charge energy | `C` |
| Transform / Limit Break | `T` |
| Cinematic ultimate (100 meter) | `U` |
| Pause | `Esc` |
| Start / Confirm | `Enter` |

### Keyboard (P2)

| Action | Key |
| --- | --- |
| Move Left | `Arrow Left` |
| Move Right | `Arrow Right` |
| Crouch | `Arrow Down` |
| Jump / Double Jump | `Arrow Up` |
| Dash | `Numpad Enter` |
| Block | `Numpad 0` |
| Light attack | `Numpad 1` |
| Heavy attack | `Numpad 2` |
| Charge energy | `Numpad 3` |
| Special 1 | `Numpad 4` |
| Special 2 | `Numpad 5` |
| Ultimate | `Numpad 6` |
| Special 3 | `Numpad 7` |
| Special 4 | `Numpad 8` |
| Transform | `Numpad 9` |
| Pause | `Backspace` |
| Start / Confirm | `Numpad +` |

### Gamepad

- Auto-detected via Godot input (`scripts/input/gamepad_source.gd`)
- D-pad or left stick for movement, face buttons for attacks, shoulders/triggers for specials and ultimate
- Configurable through the remap panel

### Touch Controls

- Overlay scene: `godot/scenes/ui/touch_overlay.tscn` (`scripts/input/touch_source.gd`, `touch_layout.gd`)
- Appear automatically on touch devices or when enabled in Settings
- Target layouts: 390×844 portrait and 844×390 landscape mobile viewports
- **Current limitation**: real-device touch/safe-area QA on physical phones and tablets is still recommended

---

## Visual Direction

### Art Style

- **Toon look**: stepped cel shading (`shaders/toon_body.gdshader`, `shaders/char/char_toon.gdshader`), inverted-hull ink outlines (`shaders/toon_outline.gdshader`, `shaders/char/char_outline.gdshader`), saturated rim lighting, low fog, and restrained bloom
- **Anime aesthetic**: exaggerated proportions, expressive poses, dynamic camera
- **Color palette**: universe-specific palettes for arenas and fighters

### Rendering Rules

- Engine: **Godot 4.8** with **GL Compatibility** renderer (`project.godot`) for Linux, Web, and Android portability
- Presentation consumes simulation state read-only and never mutates combat state
- Quality presets change presentation only (resolution scale, shadows, bloom, particle budgets, outlines)
- Mobile target: 60 fps budget at low preset, ≤ 120 draw calls, zero runtime network requests

### VFX Systems

All visual effects use custom Godot shaders under `godot/shaders/` and procedural textures generated into `godot/assets/textures/`:

- Pooled sparks/embers (`particle_add.gdshader`) and ink smoke (`particle_ink.gdshader`)
- Crossed aura flame planes (`aura_flame.gdshader`)
- Afterimages (`afterimage.gdshader`), smear arcs (`smear_arc.gdshader`), shockwaves (`shockwave_ring.gdshader`), ground decals (`ground_decal.gdshader`)
- Projectiles (`projectile.gdshader`) and ground zones (`zone.gdshader`)
- Screen-space impact frames (`impact_frame.gdshader`, `impact/hit_flash.gdshader`, `impact/impact_burst.gdshader`, `impact/impact_ring.gdshader`) and speed lines (`speedlines_screen.gdshader`, `impact/speedlines.gdshader`)

### Camera

- Fight camera with framing, shake, and speed-based dolly (`scripts/camera/fight_camera.gd`, `camera_modes.gd`)
- Cinematic camera director for ultimates (`scripts/camera/cinematic_director.gd`, `shot_rig.gd`)
- Deterministic tick-based timelines under `godot/data/cinematics/`
- Hitstop does not freeze the camera

**Current limitation**: ultimate cinematics use template-generated timelines; bespoke per-fighter camera choreography is still pending.

---

## Progression Systems

### Overview

- **Offline-only**: no network access, no real-money purchases
- **Versioned local JSON save** (`scripts/progression/save_store.gd` → `user://profile.json`) with fallback paths and an in-memory fallback for headless/CI runs
- **No pay-to-win**: all currency is earned through play

### Mastery System

- **Levels 1–100** per fighter
- **XP curve**: `xpToNext(level) = 50 + 5 × (level − 1)`, 0 at 100
- **Total XP to 100**: 29,205
- **Typical win**: 250–450 XP
- **Estimated climb**: 80–100 matches to max level

#### Mastery Ranks

| Rank | Level | Title |
| --- | --- | --- |
| Initiate | 1 | Beginning |
| Adept | 10 | Novice |
| Elite | 25 | Skilled |
| Master | 50 | Expert |
| Limit | 75 | Master |
| Limit Break | 100 | Grand Master |

#### Mastery Passive Bonus (at 100)

- +4% max health
- +2% damage
- +2% meter gain

### Currency & Unlocks

- **Starting currency**: 500
- **Fighter unlock cost**: 450–1000
- **Form unlock cost**: 200, 350, 500, 700, 900, 1200, then +250 per extra slot
- **All 25 fighters** are data-complete from day one; **5 starters** unlocked immediately

### Upgrade System

Six generic nodes per fighter, tuned by archetype:

| Node | Stat | Effect/rank | Mastery Req. | Prerequisite |
| --- | --- | --- | --- | --- |
| `energyEfficiency` | energy cost | −3% | 1 | — |
| `mobility` | move speed | +2% | 3 | — |
| `defense` | damage taken | −3% | 5 | energy rank 1 |
| `cooldown` | special cooldown | −4% | 8 | energy rank 2 |
| `comboCapacity` | max combo | +1 hit | 12 | mobility rank 2 |
| `specialPower` | special damage | +4% | 18 | cooldown rank 2 |

- **Max rank**: 5 per node
- **Cost formula**: `round(baseCost × 1.4^rank × (1 + requiredMastery / 100))`

### Challenges & Achievements

- Per-fighter challenges with XP and currency rewards
- 12 one-time achievements across wins, combos, parries, ultimates, etc.
- Rewards are granted once immediately when reached

### Match Rewards

| Source | XP | Currency |
| --- | --- | --- |
| Win | 120 | 100 |
| Loss | 55 | 30 |
| Draw | 70 | 45 |
| Performance | damage/10 (max 100) + parries×6 (max 30) + ultimate 15 | damage/15 (max 70) + parries×2 (max 20) |
| Combo | maxCombo×5 (max 60) | — |
| First win with fighter | 150 | 100 |
| Fighter challenge | `challenge.rewardXp` | `challenge.rewardCurrency` |
| Achievement | definition `rewardXp` | definition `rewardCurrency` |

See [`SAVE_MIGRATION.md`](SAVE_MIGRATION.md) for the save schema and migration contract.

---

## Arena & Stage Plan

Six stage entries live in `godot/data/stages.json`: the core Celestial Torii arena plus five universe-specific theme layers.

| Id | Palette | Set Dressing |
| --- | --- | --- |
| `celestial-torii` | Celestial dawn sky, cloud sea | Torii gate, shrine, floating rocks, destructible stone lanterns |
| `dragonball` | Indigo to orange-gold, warm ash fog | Broken crater spires, molten ring light, floating rubble, energy sparks |
| `onepiece` | Turquoise to gold, bright sea haze | Low-poly ocean, sun glitter, ship silhouettes, pennants, barrels |
| `naruto` | Storm cyan to peach, slate fog | Twin colossal guardian statues, waterfall, autumn leaves, storm clouds |
| `jojo` | Violet to pink, magenta fog | Ferris wheel, street lamps, string bulbs, halftone panels, stars |
| `bleach` | Navy to pale blue, cold fog | Soul Society rooftops, white towers, banners, moon, reishi motes |

Physics uses Godot 4.8's built-in Jolt backend (`scripts/physics_k/`) for debris and KO ragdolls.

**Current limitation**: the five universe themes share the core Celestial Torii platform geometry and collision shell as procedural reskins; fully bespoke stage geometry per universe is future art work.

---

## Known Current Limitations

### Combat & Animation
1. Procedural per-fighter clips are parameterized baselines, not hand-keyed
2. Forms layer `FormLayer` accents and stat boosts; unique outfits and per-form movesets need authoring
3. Stand users use primitive spectral silhouettes, not full synced second rigs
4. 25 ultimate camera timelines are template-generated

### UI & UX
1. Roster selection is single-screen with universe filters and no pagination
2. Physical mobile device QA at 844×390 and 390×844 is still recommended
3. Bundled display fonts currently ship as license texts with `SystemFont` fallback until TTF/OTF binaries are added

### Technical & Performance
1. Headless CI runs under software GL (`llvmpipe`); real-GPU profiling on desktop and mobile is required for representative frame times
2. All five universe themes reuse Celestial Torii geometry
3. Android exports require a local JDK 17 + Android SDK + debug keystore (see [BUILD.md](BUILD.md))

---

## Verification

See [TESTING.md](TESTING.md), [QA_GODOT.md](QA_GODOT.md), and [CI.md](CI.md) for the test suite and verification commands.
