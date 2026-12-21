# Roster Procedural Factory

**Status:** functional foundation for the 25 shared `FighterSpec`s. This directory is intentionally isolated from `Shared.ts`, the handcrafted fighters and the combat runtime so integration can happen without rewriting the specs.

The factory turns a narrative blueprint into a fully playable `FighterDefinition`:

- 8 normals mapped to the spec's normal order and the `NormalSet` slots
- 4 specials with generic ability keys and complete `AbilityData`
- 1 cinematic ultimate
- 31 compiled clips: 16 common states + 8 normal actions + 4 special actions + 3 ultimate actions

All frame data and animation variation is deterministic. There is no `Math.random`, no external asset and no render-time dependency in the data path.

---

## API

```ts
import { buildRosterFighter, buildRosterMoves, validateRosterFighter } from './Factory';

const fighter = buildRosterFighter(GOKU);
// fighter: FighterDefinition
```

| Export | Purpose |
| --- | --- |
| `buildRosterFighter(spec)` | Full `FighterDefinition`, including clips and `buildRig()`. |
| `buildRosterMoves(spec)` | Pure move-data generator (`Map`, `NormalSet`, special tuple, ultimate id). Useful for unit tests and tools. |
| `validateRosterFighter(def)` | Returns `string[]` of structural errors: move counts, clip coverage, chain targets, special ability data, ultimate clips. |
| `buildAndValidateRosterFighter(spec)` | Convenience wrapper returning `{ fighter, errors }`. |
| `deriveMotionProfile(spec)` | Exposed from `PoseLibrary` for debugging pose/silhouette tuning. |
| `authoredClip(...)` | Low-level clip compiler used by `ClipFactory`; useful for tools. |

`RosterMoveSet` shape:

```ts
{
  moves: Map<string, MoveDef>;
  normalSet: NormalSet;
  specials: readonly [string, string, string, string];
  ultimate: string;
}
```

### Smoke / verification

The generated data has been smoke-tested against all 25 shared specs:

- every fighter has 13 moves and 31 clips
- every `normalSet` entry resolves to a normal
- every special has `abilityData`
- every move has a compiled animation whose length equals `MoveDef.duration`
- every first active tick has a contact key in the clip
- 25 fighters produce 325 unique move ids and non-identical move data
- every common clip is non-identical across all 25 fighters

`npx tsc --noEmit` is clean repository-wide (no diagnostics in `src/ai`, `src/ui` or elsewhere), alongside 190 unit/integration tests and 17 Playwright e2e specs in 6 files.

---

## Naming contract

| Concept | Pattern | Example |
| --- | --- | --- |
| Normal | `${spec.id}_n0` … `_n7` | `goku_n0` |
| Special | `${spec.id}_s0` … `_s3` | `goku_s0` |
| Ultimate | `${spec.id}_ult` | `goku_ult` |
| Normal clip | `${spec.id}_anim_n0` … `_n7` | `goku_anim_n0` |
| Special clip | `${spec.id}_anim_s0` … `_s3` | `goku_anim_s0` |
| Ultimate clips | `${spec.id}_ult_charge`, `_ult_barrage`, `_ult_finish` | `goku_ult_finish` |

`normalSet` mapping (spec order is preserved exactly):

```ts
lightChain: [n0, n1, n2]
heavy: n3
forwardHeavy: n4
downHeavy: n5
airLight: n6
airHeavy: n7
```

All move ids are prefixed by the spec id, so two fighters cannot share a move id.

---

## Frame data rules

Normals are derived from `NormalBlueprint.startup`, `damage`, `reach`, `hitLevel`, `hitstun`, `hitstop`, `launch` and `knockdown`:

- startup is clamped to 3–24 and nudged by archetype/weapon (speed/rushdown faster; tank/grappler heavier)
- active frames are 3–6 ticks, varied by motion and a seeded roll
- recovery varies by motion, weight and a seeded roll, giving 14–40+ tick normals
- hitbox forward offset uses `reach`; height follows the hit level and motion tag
- damage/hitstun/blockstun/hitstop/knockback are integer and archetype-adjusted
- heavy/overhead normals receive guard damage; launchers and knockdowns get vertical knockback and bounce where appropriate

Chain graph:

- `n0 → n1`
- `n1 → n2 | n3`
- `n2 → n3 | n4` (light 3 cancels into heavy or the forward launcher)
- `n3 → n4` (heavy into launcher)
- `n6 → n7` (air light into air heavy)

Chain windows start on the contact tick (one tick early for buffer tolerance) and last through recovery. All targets are validated against the move map.

Directional chains are resolved by the simulation. `FighterSim.chainOptions`/`pickChain` splits chain candidates into directional variants (`requiresForward`/`requiresDown`) and neutrals: a variant is selected only when the held direction satisfies it (`moveDirectionSatisfied`), otherwise the neutral target stays as the fallback. `n3 → n4` therefore fires when FORWARD is held during `n3`'s chain window, and the down variant (`n2 → n5`-style sweep routing) fires when DOWN is held. Targeting is relative to `facing`, so a fighter teleported behind the opponent correctly reads "forward".

### Special frame data

Special duration is clamped to 40–70 ticks. Blueprint cost, cooldown and damage are honored exactly when present; startup and duration are used as bases and completed/clamped by the factory. Deterministic variation is applied to hit placement, radius and timing so two fighters never share byte-identical attack data.

| Special kind | `MoveDef.ability` | Hit layout | `abilityData` highlights |
| --- | --- | --- | --- |
| `beam` | `beam` | close-range muzzle hit | speed, radius, life, damage, color |
| `projectile` | `projectile` | close-range muzzle hit | speed, radius, life |
| `bomb` | `bomb` | close-range muzzle hit | slow speed, large radius/life |
| `rush` | `rush` | 4+ alternating hits + finisher, lunge | hits, speed, radius |
| `barrage` | `barrage` | 3–7 hits + finisher | hits, speed, radius |
| `teleport` | `teleport` | invuln `[t-8, t-2]`, delayed strike | teleportDistance |
| `slam` | `slam` | leap timing via lunge.vertical, landing hit | radius |
| `zone` | `zone` | close pulse + delayed area | zoneRadius, zoneDelay |
| `counter` | `counter` | `counterWindow`, punish hit | radius |
| `grab` | `grab` | grab + throw windows | radius |
| `stand` | `stand` | spectral barrage (pose only; VFX handles the stand) | hits, zone radius |
| `clone` | `clone` | delayed clone/zone hit | radius, zone delay/life |
| `buff` | `buff` | power-up pulse | radius, zone delay |
| `meteor` | `meteor` | dive, landing AoE | radius, speed |

Projectile and zone specials deliberately keep a close-range hit window. It gives validation and the move-list UI a real hit to display, and it represents the point-blank portion of the move. Full projectile damage lives in `abilityData.damage`, so a generic ability layer should not also apply the close-range hit damage as if it were the whole move.

`AbilityData` is populated with every field (including zeroes/empty semantics for irrelevant fields): `kind`, `element`, `damage`, `speed`, `radius`, `projectileLife`, `zoneRadius`, `zoneDelay`, `teleportDistance`, `color`, `accent`, `hits`, `variant`.

### Ultimate

- `duration`: blueprint duration, clamped 480–660 (existing handcrafted ultimates are 540–600)
- one unblockable placeholder hit on the final damage tick
- damage: `1000 × damageMultiplier` (clamped)
- cost/cooldown: `FIGHT.ultimateCost` / `FIGHT.ultimateCooldown`
- ability: `ultimate`
- animation: `${id}_ult_finish`; `_ult_charge` and `_ult_barrage` are also compiled for cinematic orchestration

`_ult_finish` has the same length as the move and places its contact key exactly on the placeholder hit tick. Cinematic playback samples `_ult_charge` / `_ult_barrage` separately and mounts `_ult_finish` at a script beat; a polished cinematic may seek/retime the finish clip so its local contact coincides with the script's final hit, rather than assuming both tick origins match.

---

## Animation generation

`PoseLibrary.ts` derives a `MotionProfile` from the spec:

- archetype controls stance width, guard height, lean, head carriage, bounce and aggression
- `style.bulk` widens the stance and bends the knees
- `style.hairType` and `style.outfit` drive hair/sash/coat amplitudes
- `style.weapon` selects weapon hand, dual-blade readiness and weapon-specific attack templates
- every value receives FNV-1a seeded jitter from `spec.id`

Each attack tag has its own pose template: `jab`, `cross`, `palm`, `uppercut`, `kick`, `roundhouse`, `sweep`, `axeKick`, `airKick`, `airSlam`, `weaponSlash`, `weaponThrust`, `greatSlash`, `barrage`, `grab`, `whip`, `cast`, `stomp`. Weapon users convert hand-strike tags to blade thrusts/slashes so their attack silhouette stays armed. Stand users get more flamboyant torso/shoulder poses, but no second rig or spectral geometry; spectral expression is a VFX concern.

Clip timing:

- key 0: stance
- windup key at least two ticks before contact
- contact key exactly on each hit's `start`; hits hold through the active window
- follow-through after the final active frame
- final recovery key at `duration`

Multi-hit rush/barrage/stand clips alternate the mirrored contact pose, then use a distinct rising finisher. Leap/teleport/counter/buff/stand specials add their own authored beats (jump, vanish, guard, resonance, spectral flourish).

Common states are fully per-fighter:

`idle`, `walk`, `run`, `crouch`, `block`, `dash`, `charge`, `airUp`, `airDown`, `hitLight`, `hitHeavy`, `launched`, `land`, `intro`, `win`, `awaken`

Looping states are compiled with `loop: true`. Idle/walk/run durations and pose amplitudes come from the profile, so no two fighters share a sampled common clip (verified across all 25 specs).

---

## Determinism

`hashString` (FNV-1a) and `hash32` (avalanche mix) provide a tiny stable PRNG:

```ts
seededUnit(seed, salt) // [0, 1)
jitter(seed, salt, amount) // [-amount, +amount]
```

Every jitter call is keyed by fighter id plus a stable salt such as `n3:kick:contact` or `stance:0`. Iteration order, object key order and `Map` insertion order do not affect the values. Building the same spec twice produces identical move data and identical clip keys.

---

## Limitations / integration notes

1. **Generic ability branch is baseline.** `AbilitySystem` now has a default branch that consumes `MoveDef.abilityData` for the generic keys used here. Keep new ability names in sync with that branch; the legacy handcrafted handlers remain for Ryujin/Shiro.
2. **Weapon geometry is not created here.** `FighterRig` accepts `weapon`/`weaponMetal` but does not yet build a blade/staff mesh. The clips author correct weapon-arm arcs; the rig/VFX layer still needs the matching geometry and trail.
3. **Cinematic clip ids.** `Cinematics.ts` generates roster scripts from `definition.rosterSpec` and requests `${id}_ult_charge`, `${id}_ult_barrage` and `${id}_ult_finish`, matching this factory's naming. The handcrafted Ryujin/Shiro scripts still use unprefixed ids by design.
4. **Stand spectral visuals are presentation-only.** No extra skeletal rig is created for stand users. Use VFX for the spectral body.
5. **Directional chains resolve in the sim.** See the chain note above: `n3 → n4` and the down variants are selected by `FighterSim.pickChain` when the matching direction is held, with the neutral target as fallback.
6. **Registration is wired through `roster/index.ts`.** `Factory.ts` stays pure; `roster/index.ts` lazily builds and caches definitions per spec, and `Game`, `main.ts`, the UI character select and the AI move books all consume that registry. Add new fighters by registering the spec, not by importing the factory directly in UI code.
7. **Close-range projectile hits are intentionally chip-sized.** They exist for validation/UI and point-blank feedback. Do not treat them as the projectile's full damage.
8. **Ultimate finish clip origin.** `_ult_finish` is authored as a standalone move clip (contact on the move's placeholder final tick). `Cinematics.ts` mounts it partway through the script; seek/retime the clip if exact local-tick sync is required.
9. **No external assets.** Everything is procedural pose data and rig style values already owned by the spec.

---

## Adding a fighter

1. Add/define the `FighterSpec` in `universes/`.
2. Call `buildRosterFighter(spec)` once at registration time and cache the definition.
3. Run `validateRosterFighter(def)` in a unit test; assert 13 moves, 31 clips and zero errors.
4. If the spec introduces a new `SpecialKind`, add a tuning row, an ability mapping in the generic layer and a `motionForSpecial` case.
5. For a new `MotionTag`, add a template to `buildStrikePoses` and its active/recovery/height/impact table rows.
