# Cinematics — ultimate timelines (data + compiler)

Ultimate cinematics in the Godot build are **DATA**: one JSON timeline per
fighter in `godot/data/cinematics/<fighter_id>.json`, parsed by a small
compiler (`scripts/cinematics/timeline_schema.gd`, `class_name CineTimeline`)
and produced by a procedural generator (`timeline_builder.gd`, `class_name
CineBuilder`). This module owns no runtime behavior:

- **W16 (abilities)** owns the tick clock, advances the timeline, dispatches
  beats, and applies the final damage.
- **W17 (camera director)** turns shot names into camera framing and all
  presentation beats into visuals.

This is the Godot port of `src/abilities/Cinematics.ts` (browser build),
restructured so the timeline is data W16/W17 consume instead of code they
reimplement. Everything is **integer-tick deterministic**: fixed 60 Hz, no
clock reads, no frame-rate dependence. The only randomness is compile-time
`Rng(fighter_id)` inside the generator — same id in, same file out, forever.

## Files

| File | Role |
| --- | --- |
| `scripts/cinematics/timeline_schema.gd` | `CineTimeline` — parse + validate + typed beat accessors + `Cursor` |
| `scripts/cinematics/timeline_builder.gd` | `CineBuilder` — archetype profiles + deterministic per-id generation |
| `scripts/cinematics/generate_all.gd` | headless generator + verifier (writes `data/cinematics/*.json`) |
| `data/cinematics/<id>.json` | 25 generated timelines (480–600 ticks each) |

Regenerate (never runs the editor/import; skips hand-authored files):

```bash
godot --headless --path godot -s res://scripts/cinematics/generate_all.gd
```

## Envelope schema

```json
{
  "id": "ichigo",            // required, fighter id
  "archetype": "rushdown",   // required, one of the 9 profiles below
  "source": "generated",     // "generated" | "hand" (hand files are never overwritten)
  "version": 1,              // required, must be >= 1 (current: 1)
  "title": "MUGETSU",        // optional, announce fallback / HUD
  "subtitle": "BLEACH // RUSHDOWN",
  "tone": "hero",            // optional, announce tone convention
  "color": "#9d8dff",        // optional hex, ultimate identity color (vfx fallback)
  "accent": "#7fb4ff",      // optional hex, fighter energy color
  "duration_ticks": 600,     // required, >= final beat tick
  "beats": [ ... ]           // required, ordered beat list
}
```

`JSON.stringify` writes keys sorted; order is irrelevant to the compiler.

## Beat schema

A beat is `{ "tick": int, "kind": String, "payload": Dictionary }`.

Rules enforced by `CineTimeline` (validation errors land in `timeline.errors`):

1. Ticks are **strictly increasing** — one beat per tick. Adjacent ticks are
   the authored way to land simultaneous-looking effects.
2. **Exactly one `damage` beat and it must be the final beat.** It terminates
   the timeline; W16 ends the cinematic on it.
3. `duration_ticks` must be >= the final beat tick.
4. Payload fields are type/range checked (table below). Unknown payload keys
   are preserved but ignored — the extension point for hand-authoring.

| Kind | Payload | Semantics |
| --- | --- | --- |
| `announce` | `text:s, sub:s, tone:s` | Title card (tone convention: `hero`/`void`/`omen`/`triumph`) |
| `letterbox` | `amount:num 0..1` | Cinematic bars ease toward amount |
| `camera_cut` | `shot:s, fov:num 10..100, roll:num -180..180` | Instant cut; W17 resolves the shot name |
| `hold` | `ticks:int 1..600` | Freeze current framing (no cuts) for N ticks |
| `flash` | `color:hex, opacity:num 0..1` | Full-screen flash |
| `impact_frame` | `strength:num 0..1, invert:bool` | Freeze/negative frame hit accent |
| `speedlines` | `strength:num 0..1` | Screen-space speed overlay |
| `domain_color` | `color:hex, strength:num 0..1` | Scene color grade (the "domain") |
| `shake` | `trauma:num 0..2` | Camera trauma impulse (TS finishers shook up to 1.5) |
| `sfx` | `id:s, volume:num 0..2, pitch:num 0.25..4` | Procedural SFX (ids: `ultimate_start`, `cinematic_hit`, `ultimate_finish`) |
| `vfx` | `kind:s, x:num, y:num, z:num, scale:num 0.1..12` | Spawn effect; color falls back to envelope `color`. x is authored left-facing (attacker on the left); W16 mirrors when the attacker is on the right |
| `animation` | `clip:s, layer:int 0..3` | Clip on the attacker's rig (layer 0 = full-body). Generated clips: `<id>_ult_charge`, `<id>_ult_barrage`, `<id>_ult_finish` (W7's clip factory naming) |
| `damage` | `amount:int 1..9999, unblockable:bool` | The scripted final hit; ends the timeline |

All 7 shots (`CineTimeline.SHOTS`): `wide_establish` (both fighters, high),
`low_hero` (low angle, attacker hero), `close_face` (attacker face),
`over_shoulder` (behind defender), `spin_orbit` (orbit midpoint),
`impact_push` (tight push along attack axis), `slam_down` (high angle down at
the defender's ground point).

## How W16 consumes a timeline (documented interface)

W16 owns the clock; nothing else advances a timeline.

```gdscript
const Schema := preload("res://scripts/cinematics/timeline_schema.gd")

var timeline := Schema.from_file("res://data/cinematics/%s.json" % fighter_id)
if not timeline.is_valid():
    timeline = Schema.from_dictionary(CineBuilder.build(fighter_id))  # fallback
var cursor := timeline.cursor()
# per fixed sim tick while the ultimate runs:
for beat in cursor.advance_to(match_tick):
    _dispatch(beat)
if cursor.is_done():  # damage beat delivered; cinematic is over
    ...
```

Dispatch table (W16 forwards; it must not interpret presentation):

| Beat kinds | Route to |
| --- | --- |
| `camera_cut`, `hold`, `letterbox`, `flash`, `impact_frame`, `speedlines`, `domain_color`, `shake`, `announce` | W17 camera director (its public API) |
| `sfx` | audio (id/volume/pitch) |
| `vfx` | vfx system with envelope `color` fallback |
| `animation` | attacker rig clip player (clip, layer) |
| `damage` | combat arbiter: unblockable critical for `amount`, then end |

Two TS behaviors port with the `damage` beat: the amount is the total
scripted ultimate damage (`round(maxHealth * damageMultiplier)`), and W16
must hold any early KO until the final beat so the finish always resolves
(`src/abilities/Cinematics.ts` `update()` KO-hold rule). Generated timelines
never carry early `damage` beats, so the KO-hold only matters to
hand-authored variants that add non-damaging flinch beats.

## How W17 consumes the beats

- Cuts are instant (no blending); between cuts, ease `fov`/`roll` toward the
  latest `camera_cut` values. `hold {ticks}` suppresses cuts and orbits.
- `shake` adds decaying trauma; `letterbox`/`speedlines`/`domain_color` ease
  toward their amounts; `flash` and `impact_frame` are short presentation
  impulses; `announce` is a title card (text/sub/tone).
- W17 never reads the timeline file itself and never mutates combat state;
  beats arrive via W16's dispatch, once per sim tick.

## Archetype profiles

Structure comes from the profile; envelope values (title, duration, damage,
color) come from the roster's ultimate data in `src/fighters/roster/universes/*.ts`.

| Profile | Identity |
| --- | --- |
| `rushdown` | fast cuts (gap 8–15), `close_face`/`impact_push`, many impacts (5–8) |
| `zoner` | `wide_establish` then long beam-domain hold (48–80), slow build (gap 18–30) |
| `grappler` | `slam_down` finisher, extra holds, heavy shake (0.5–0.95) |
| `tank` | `low_hero`, slow (gap 24–40), few cuts, heavy shake |
| `weapon` | `spin_orbit`, slash-domain vfx, big roll jitter |
| `stand` | spectral domain (strength 0.65–0.9), jarring inverted-impact burst |
| `speed` | speedlines heavy (ramp every burst cut), fastest cuts |
| `trickster` | disorienting cuts + fake-out (dark flash, silence, then burst) |
| `balanced` | the roster's 9th archetype (goku/kakashi/shanks): mid pacing, mixed shots |

Every generated timeline shares the spine: `announce → letterbox → opening
cut → charge clip → sfx → aura vfx → montage cuts+impacts → domain_color +
hold → burst bar (6–12 rapid cuts, rising pitch) → inverted impact + white
flash → finish set (finisher shot, `ultimate_finish` sfx/vfx, max shake) →
`damage`. Distinctness per id comes from `Rng(id)`: mirror, pacing, fov/roll
jitter, cut order, burst size, domain strength — plus each fighter's real
ultimate data.

## Hand-authoring richer timelines (Astra)

Hand-authored files use the **same JSON and schema** — richer means more
expressive beats, not new plumbing:

1. Copy a generated file, set `"source": "hand"`. The generator will never
   overwrite it.
2. Add beats freely: multiple `domain_color` pulses, layered
   `flash`+`impact_frame` around a cut, mid-fight `announce` beats, sfx pitch
   ramps, longer `hold` silences before the burst.
3. Extra payload keys are preserved (future consumers may read them; the
   compiler ignores them).
4. Validate: re-run `generate_all.gd` — it re-parses every file through
   `CineTimeline` and fails loudly on any rule violation (tick order, single
   final damage, ranges, shots).

## Verification (current output)

```
cinematics: wrote 25 files to res://data/cinematics
cinematics: verified 25/25 timelines valid
cinematics: duration ticks min 480, max 600
cinematics: beats per timeline min 68, max 120 (avg 92.7)
cinematics: exactly one final damage beat: 25/25
cinematics: archetypes: grappler x1, tank x2, speed x5, rushdown x5,
           zoner x3, trickster x4, weapon x1, balanced x3, stand x1
```

Regenerating with no changes produces byte-identical files (verified via
checksums) — timelines are reproducible build artifacts, not authoring state.
