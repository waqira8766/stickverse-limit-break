# DESIGN — Stickverse: Limit Break

> **Status:** Functional foundation complete and verified — 25 fighters (325 moves, 775 clips, 74 forms, 0 validation errors), typecheck pass, 190 unit/integration tests across 11 files, 17 Playwright e2e specs, production build pass. Visual and animation fidelity deferred to Astra (see [ASTRA_HANDOFF.md](../ASTRA_HANDOFF.md)).

This document describes the combat rules, roster, controls, visual direction, progression systems and arena/stage plan for Stickverse: Limit Break. Known current limitations are marked honestly throughout.

---

## Combat Rules

### Core Philosophy

Stickverse: Limit Break is a **2.5D anime stickman fighting game** with:

- **Deterministic simulation** at fixed 60 Hz (FIXED_HZ = 60)
- **Frame-data-driven combat** with startup/active/recovery timing
- **Data-driven design** — all moves, hitboxes, cooldowns and AI profiles live in typed data modules
- **No ripped assets** — all visuals, animation and audio are procedural/original

### Simulation Layer

- All combat state advances in **integer ticks** (1 tick = 1/60 second)
- Combat never reads `performance.now()` or render delta
- Seeded RNG (`Rng` using xorshift) per match for visual/AI variation
- `Math.random` is **forbidden** in simulation code
- Input is sampled once per simulation tick into an immutable `InputFrame`
- Hitstop pauses fighter/attack/projectile ticks, **not** VFX presentation, camera or UI

### Move Structure

Each fighter has:

| Category | Count | Description |
| --- | --- | --- |
| Normals | 8 | Light chain (3), Heavy, Forward Heavy, Down Heavy, Air Light, Air Heavy |
| Specials | 4 | Unique abilities with cooldowns, projectiles, teleports, zones, counters |
| Ultimate | 1 | Cinematic finisher requiring 100 meter |

#### Normal Set Mapping

```
lightChain: [n0, n1, n2]    // 3-hit light chain
heavy: n3                   // Ground heavy
forwardHeavy: n4           // Forward launcher
 downHeavy: n5              // Low/crouch heavy
airLight: n6                // Air light
airHeavy: n7               // Air heavy
```

#### Chain Graph

```
n0 → n1
n1 → n2 | n3
n2 → n3 | n4
n3 → n4
n6 → n7
```

Chain windows start on the contact tick and last through recovery. Directional chains are resolved: the chain resolver honours `requiresForward`/`requiresDown`, so holding forward or down inside the window selects the matching candidate (for example `n3 → n4`, the forward launcher).

### Frame Data

Each move has:

- **Startup frames**: 3–24 ticks (clamped), varied by archetype/weapon
- **Active frames**: 3–6 ticks with hitbox windows
- **Recovery frames**: 14–40+ ticks
- **Hitbox**: forward offset from `reach`, height from hit level and motion tag
- **Damage/Hitstun/Blockstun/Hitstop/Knockback**: integer values, archetype-adjusted
- **Hit levels**: low, mid, high, overhead

Heavy/overhead normals receive guard damage. Launchers and knockdowns get vertical knockback and bounce.

### Defense Systems

#### Block
- Height-sensitive: stand vs crouch guard based on incoming hit level
- Guard meter depletes on blocked attacks
- Guard break state when meter is exhausted

#### Parry
- Tap block just before impact (8-tick parry window)
- Successful parry steals the turn, gains meter, staggers the attacker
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

- **Build meter** by: attacking, charging, parrying, surviving
- **Spend meter** on: specials, Limit Break transformation (50 meter), cinematic ultimate (100 meter)
- **Meter discipline**: CPU preserves 100 meter for ultimate, spends only when safe

### Special Abilities

Specials use generic ability keys with complete `AbilityData`:

| Kind | Ability | Description |
| --- | --- | --- |
| beam | `beam` | Close-range energy blast |
| projectile | `projectile` | Ranged attack |
| bomb | `bomb` | Slow, large radius explosion |
| rush | `rush` | Multi-hit dash attack |
| barrage | `barrage` | Rapid multi-hit attack |
| teleport | `teleport` | Invulnerable movement |
| slam | `slam` | Leaping ground attack |
| zone | `zone` | Area-of-effect field |
| counter | `counter` | Timed counter attack |
| grab | `grab` | Command grab/throw |
| stand | `stand` | Spectral barrage (JoJo) |
| clone | `clone` | Creates a clone/decoy |
| buff | `buff` | Power-up effect |
| meteor | `meteor` | Diving AoE attack |

### Cinematic Ultimates

- Duration: 480–660 ticks (8–11 seconds)
- Damage: 1000 × damageMultiplier
- Cost: 100 meter
- Cooldown: ultimate cooldown constant
- Features: frame-based camera choreography, letterboxing, impact frames, bespoke finish
- **Current limitation**: 25 ultimate camera packages are template-generated; Astra should hand-animate each

---

## Roster

### 25 Fighters Across Five Anime Universes

| Universe | Fighters | Status |
| --- | --- | --- |
| Dragon Ball | Goku, Vegeta, Broly, Gohan, Frieza | Data complete, procedural clips baseline |
| One Piece | Luffy, Zoro, Sanji, Shanks, Law | Data complete, procedural clips baseline |
| Naruto | Naruto, Sasuke, Madara, Kakashi, Obito | Data complete, procedural clips baseline |
| JoJo's Bizarre Adventure | Jotaro, DIO, Giorno, Josuke, Diavolo | Data complete, procedural clips baseline |
| Bleach | Ichigo, Aizen, Kenpachi, Byakuya, Yamamoto | Data complete, procedural clips baseline |

Each `FighterSpec` builds into 13 moves (8 normals + 4 specials + ultimate) and 31 procedural clips: 325 moves, 775 clips and 74 forms across all 25 fighters, with 0 validation errors.

### Starting Fighters

Five starters available immediately:
- Goku (Dragon Ball)
- Luffy (One Piece)
- Naruto (Naruto)
- Jotaro (JoJo's Bizarre Adventure)
- Ichigo (Bleach)

### Fighter Spec Structure

Each fighter is defined by a `FighterSpec`:

```typescript
interface FighterSpec {
  id: string;              // e.g., 'goku'
  universe: UniverseId;    // 'dragonball' | 'onepiece' | 'naruto' | 'jojo' | 'bleach'
  name: string;            // Display name
  archetype: Archetype;    // speed, rushdown, zoner, grappler, tank, weapon, stand, trickster
  style: FighterStyle;     // bulk, hairType, outfit, weapon
  stats: FighterStats;     // base health, damage, speed, etc.
  forms: FormBlueprint[];  // Transformation states
  challenge: FighterChallenge; // Unlock challenge
  specials: SpecialKind[]; // 4 special types
  ultimate: UltimateKind;  // Ultimate type
}
```

### Forms (Transformations)

Each fighter has sequential temporary upgrades:

- **Stat multipliers**: damage, defense, speed
- **Upgraded special**: one special is enhanced per form
- **Aura/emissive changes**: visual transformation indicators
- **Unlock**: requires mastery threshold (2–80) + currency cost

**Current limitation**: Forms apply stat multipliers, upgrade one special each and layer `FormLayer` visuals (aura, hair/eye/outfit accents, `vfxTags` consumers). Unique outfits and per-form movesets need authoring (Astra debt).

### Known Roster Limitations

1. **Procedural clips are baseline**: 775 move clips across 325 moves are parameterized, not hand-keyed
2. **Shared motion grammar**: Some universes share motion profiles
3. **Stand users**: JoJo fighters use primitive Stand/spectral silhouettes and `vfxTags`-driven effects, not full synced second rigs
4. **Weapon geometry**: Weapon hand/dual-blade readiness is in clips, but blade/staff meshes are not yet built
5. **Unique silhouettes**: 25 custom silhouette passes (hair/cloth/weapon secondary motion) are deferred

---

## Controls

### Keyboard (P1)

| Action | Key |
| --- | --- |
| Move Left | `A` |
| Move Right | `D` |
| Crouch | `S` |
| Jump / Double Jump | `W` |
| Dash (ground / air) | `Space` |
| Block — tap for parry window | `Left Shift` |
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

### Keyboard (P2)

| Action | Key |
| --- | --- |
| Move Left | `Arrow Left` |
| Move Right | `Arrow Right` |
| Crouch | `Arrow Down` |
| Jump / Double Jump | `Arrow Up` |
| Dash | `Enter` |
| Block | `Right Shift` |
| Light attack | `Numpad 1` |
| Heavy attack | `Numpad 2` |
| Special 1 | `Numpad 3` |
| Special 2 | `Numpad 4` |
| Charge energy | `Numpad 5` |
| Transform | `Numpad 6` |
| Ultimate | `Numpad 7` |

### Gamepad

- Auto-detected
- Standard fighting game layout
- D-pad or left stick for movement
- Face buttons for attacks
- Triggers/shoulders for specials and ultimate

**Note**: Exact gamepad mapping is configurable via input remapping system.

### Touch Controls

- Appear automatically on touch devices
- Can be enabled in Settings on non-touch devices
- Compact, customizable layout for mobile
- Target: 390×844-tall / 844×390-wide mobile layouts

**Current limitation**: Mobile landscape HUD carries many actions. Touch layout, scale, left-handed and safe-area options are implemented; real-device QA at 844×390 and portrait 390×844 is still recommended.

---

## Visual Direction

### Art Style

- **Toon look**: three-tone cel materials, ink outlines, saturated rim light, low fog, bloom
- **Anime aesthetic**: exaggerated proportions, expressive poses, dynamic camera
- **Color palette**: universe-specific palettes for arenas and fighters

### Rendering Rules

- Three.js r186 pinned (required by `@xymeow/three-anime-style`)
- `applyInk` from three-anime-style for cel response
- Custom outline hulls and pmndrs postprocessing
- Quality presets change only presentation (DPR, shadows, bloom, particle budget, outline)
- Mobile target: 60 fps budget at low preset, ≤ 120 draw calls

### VFX Systems

All effects are procedural (no images, atlases, spritesheets):

| Layer | Implementation | Draw Calls |
| --- | --- | --- |
| Sparks / embers | Instanced camera-facing quads | 2 |
| Ink smoke | Instanced quads with value-noise blob | 1 |
| Aura | Crossed flame planes per fighter | 2 per fighter |
| Afterimages | Instanced bone boxes | 1 |
| Ribbons | Dynamic strips per hand/foot | up to 8 |
| Shockwaves | Instanced ring layer | 1 |
| Smear arcs | Instanced arc layer | 1 |
| Decals | Instanced ground cracks | 1 |
| Projectiles | Procedural quads | up to 8 |
| Zones | Procedural ground quads | up to 4 |

### Camera

- Fight camera with framing, shake, speed-based dolly
- Cinematic camera director for ultimates
- Deterministic frame-based camera timeline (not Theatre.js)
- Hitstop does not affect camera

**Current limitation**: Ultimate cinematics use template-generated timelines; hand-choreographed 25 camera packages needed.

---

## Progression Systems

### Overview

- **Offline-only**: No network access, no real-money purchases
- **Versioned IndexedDB profile** with localStorage/memory fallback
- **No pay-to-win**: All currency earned through play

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

*Note: Intentionally weaker than upgrades*

### Currency & Unlocks

- **Starting currency**: 500
- **Fighter unlock cost**: 450–1000 (first unlock is one match away)
- **Form unlock cost**: 200, 350, 500, 700, 900, 1200, then +250 per extra slot
- **All 25 fighters** are data-complete from day one
- **5 starting fighters**: Goku, Luffy, Naruto, Jotaro, Ichigo

### Upgrade System

Six generic nodes per fighter, tuned by archetype:

| Node | Stat | Effect/rank | Mastery Req. | Prerequisite |
| --- | --- | --- | --- | --- |
| energyEfficiency | energy cost | −3% | 1 | — |
| mobility | move speed | +2% | 3 | — |
| defense | damage taken | −3% | 5 | energy rank 1 |
| cooldown | special cooldown | −4% | 8 | energy rank 2 |
| comboCapacity | max combo | +1 hit | 12 | mobility rank 2 |
| specialPower | special damage | +4% | 18 | cooldown rank 2 |

- **Max rank**: 5 per node
- **Cost formula**: `round(baseCost × 1.4^rank × (1 + requiredMastery / 100))`
- **Archetype tuning**: Changes costs, effect strength and mastery requirements

### Challenges & Achievements

- **Fighter challenges**: Per-fighter objectives with XP and currency rewards
- **Achievements**: 12 one-time achievements across wins, combos, parries, ultimates, etc.
- **Challenge progress**: Best value for combo challenges, accumulated for others
- **Reward timing**: Achieved once, rewards granted immediately

### Match Rewards

| Source | XP | Currency |
| --- | --- | --- |
| Win | 120 | 100 |
| Loss | 55 | 30 |
| Draw | 70 | 45 |
| Performance | damage/10 (max 100) + parries×6 (max 30) + ultimate 15 | damage/15 (max 70) + parries×2 (max 20) |
| Combo | maxCombo×5 (max 60) | — |
| First win with fighter | 150 | 100 |
| Fighter challenge | spec.challenge.rewardXp | spec.challenge.rewardCurrency |
| Achievement | definition's rewardXp | definition's rewardCurrency |

### Profile Structure

```typescript
interface PlayerProfile {
  schemaVersion: number;
  playerId: string;             // 'local-player'
  createdAt: number;
  updatedAt: number;
  currency: number;             // soft currency only
  totalXp: number;              // lifetime across all fighters
  unlockedFighters: FighterId[];
  unlockedForms: Record<FighterId, string[]>;
  fighters: Record<FighterId, FighterProgress>;
  achievements: Record<string, AchievementProgress>;
  totals: ProfileTotals;
  flags: { debugUnlockAll: boolean };
}
```

### Debug Features

- `unlockAllForDebug(profile)`: Unlocks all fighters, sets mastery 100, maxes all upgrades, grants 1M currency
- **Do not expose** in shipping UI

---

## Arena & Stage Plan

### Core Arena: Celestial Torii

- **Stage**: Celestial Torii arena with sky, cloud sea, torii gate, shrine, floating rocks, lanterns
- **Physics**: Jolt-driven stone lanterns and rail debris, KO ragdolls
- **Camera**: Fight camera with framing, shake, speed-based dolly

### Arena Themes

Five universe-specific theme layers:

| Id | Palette | Set Dressing |
| --- | --- | --- |
| dragonball | Indigo to orange-gold, warm ash fog | Broken crater spires, molten ring light, floating rubble, rising energy sparks |
| onepiece | Turquoise to gold, bright sea haze | Low-poly ocean, sun glitter, ship silhouettes, pennants, barrels |
| naruto | Storm cyan to peach, slate fog | Twin colossal guardian statues, waterfall, autumn leaves, storm clouds |
| jojo | Violet to pink, magenta fog | Ferris wheel, street lamps, string bulbs, halftone manga panels, stars |
| bleach | Navy to pale blue, cold fog | Soul Society rooftops, white towers, banners, moon sprite, reishi motes |

**Current limitation**: There is one core Celestial Torii stage with five procedurally-dressed universe theme layers, all wired through `StageManager` and selectable in stage select. The themes are procedural reskins that share the Torii platform geometry, destructibles and collision shell; fully distinct authored arena art per universe (bespoke set pieces, destructible props, crowd/ambience) is Astra debt.

### Performance Budget

- Set dressing merged by material: 5–9 draw calls per theme
- Particle counts scale with quality preset
- All theme meshes disable frustum culling and shadow casting
- Textures capped at 256px, linear filtering, no render targets
- Total draw calls: well under 120-call arena budget

---

## Known Current Limitations

### Combat & Animation

1. Procedural per-fighter clips are parameterized baselines, not hand-keyed
2. Forms apply stat multipliers, upgrade one special and add `FormLayer` accents (aura, hair/eye/outfit); unique outfits and per-form movesets need authoring
3. Stand users (JoJo) use primitive Stand/spectral silhouettes, not full synced second rigs
4. Weapon geometry (blades, staffs) not yet built; clips have correct weapon-arm arcs
5. 25 unique ultimate camera packages are template-generated

### UI & UX

1. Character select/preview loads only 1-2 rigs at once; roster selection is single-screen with universe filters, no pagination
2. Mobile landscape HUD needs real-device QA at 844×390 and portrait 390×844 (touch layout, scale, left-handed and safe-area options are implemented)

### Technical

1. No GPU in headless environment; SwiftShader used for visual QA
2. `applyInk` converts only opaque standard materials; custom additive VFX must stay transparent
3. Jolt WASM bundle size (~MB) acceptable for prototype
4. three-anime-style installed from Git tag, lockfile must pin commit

### Performance

1. GPU effects under SwiftShader may be slow; visual QA on real hardware required
2. All five universe themes reuse the Celestial Torii geometry, so set-dressing cost is similar across stages

---

## Verification Status

See [QA.md](QA.md) for current verification matrix and test status.
