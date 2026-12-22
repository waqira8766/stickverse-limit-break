# Test Report

- Generated: 2026-12-22 20:27:31 UTC
- Godot: 4.8.stable.official.6b1d9928d
- Import step exit: 0
- Suites: 42  Passed: 2180  Failed: 0  Skipped: 0  Crashed: 0

| suite | passed | failed | skipped | exit | duration |
| --- | --- | --- | --- | --- | --- |
| run_tests | 5 | 0 | 0 | 0 | 0s (ok) |
| abilities_test | 76 | 0 | 0 | 0 | 1s (ok) |
| ai_test | 68 | 0 | 0 | 0 | 2s (ok) |
| animation_test | 31 | 0 | 0 | 0 | 0s (ok) |
| audio_test | 78 | 0 | 0 | 0 | 5s (ok) |
| camera_test | 40 | 0 | 0 | 0 | 0s (ok) |
| core_test | 76 | 0 | 0 | 0 | 1s (ok) |
| replay_test | 23 | 0 | 0 | 0 | 0s (ok) |
| fighter_test | 63 | 0 | 0 | 0 | 1s (ok) |
| input_test | 38 | 0 | 0 | 0 | 0s (ok) |
| ragdoll_test | 40 | 0 | 0 | 0 | 1s (ok) |
| progression_test | 228 | 0 | 0 | 0 | 1s (ok) |
| build_test | 46 | 0 | 0 | 0 | 6s (ok) |
| form_layer_test | 86 | 0 | 0 | 0 | 1s (ok) |
| render_test | 50 | 0 | 0 | 0 | 2s (ok) |
| replay_ui_test | 53 | 0 | 0 | 0 | 0s (ok) |
| hud_test | 48 | 0 | 0 | 0 | 0s (ok) |
| ai_benchmark_test | 3 | 0 | 0 | 0 | 26s (ok) |
| animation_attach_test | 31 | 0 | 0 | 0 | 2s (ok) |
| arena_fx_test | 6 | 0 | 0 | 0 | 0s (ok) |
| arenas_test | 84 | 0 | 0 | 0 | 28s (ok) |
| audio_wire_test | 37 | 0 | 0 | 0 | 9s (ok) |
| battle_test | 99 | 0 | 0 | 0 | 1s (ok) |
| camera_wire_test | 20 | 0 | 0 | 0 | 0s (ok) |
| combat_data_test | 140 | 0 | 0 | 0 | 1s (ok) |
| dev_overlay_test | 32 | 0 | 0 | 0 | 1s (ok) |
| fight_test | 13 | 0 | 0 | 0 | 9s (ok) |
| hud_wire_test | 14 | 0 | 0 | 0 | 1s (ok) |
| input_wire_test | 55 | 0 | 0 | 0 | 1s (ok) |
| ko_visibility_test | 115 | 0 | 0 | 0 | 7s (ok) |
| mobile_boot_test | 43 | 0 | 0 | 0 | 1s (ok) |
| mobile_test | 29 | 0 | 0 | 0 | 0s (ok) |
| modes_test | 48 | 0 | 0 | 0 | 0s (ok) |
| modes_wire_test | 64 | 0 | 0 | 0 | 1s (ok) |
| progression_wire_test | 94 | 0 | 0 | 0 | 0s (ok) |
| roster_data_test | 25 | 0 | 0 | 0 | 1s (ok) |
| save_migration_test | 41 | 0 | 0 | 0 | 0s (ok) |
| toon_material_test | 23 | 0 | 0 | 0 | 1s (ok) |
| touch_wire_test | 18 | 0 | 0 | 0 | 0s (ok) |
| ui_screens_test | 52 | 0 | 0 | 0 | 1s (ok) |
| vfx_test | 21 | 0 | 0 | 0 | 1s (ok) |
| vfx_wire_test | 24 | 0 | 0 | 0 | 0s (ok) |

## Suite output tails
### run_tests (exit 0)
```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

=== stickverse godot tests ===
  ok  rng deterministic stream
  ok  rng next() in [0,1)
  ok  rng hash stable
  ok  sim constants fixed_hz
  ok  btn bits match ts
RESULT: 5/5 passed
```
### abilities_test (exit 0)
```
  ok  timeline has a finish beat at the duration
  ok  timeline carries camera beats
  ok  timeline carries letterbox/flash presentation beats
  ok  timeline is deterministic for the same fighter id
  ok  begin locks both fighters into the cinematic
  ok  director runs the full scripted duration then finishes
  ok  ultimate bills exactly the authored total
  ok  attacker returns to idle
  ok  surviving defender is launched
  ok  attacker clip selection reached the win pose
  ok  early flinches hold the KO until the finisher
  ok  final hit resolves the KO
  ok  roster specials resolve for all fighters (125 ability moves)
  ok  same seed produces identical projectile positions
RESULT: 76/76 passed
```
### ai_test (exit 0)
```
  ok  sample() drives a Battle-shaped object
  ok  dictionary sources pass through
  ok  sample() without fighters stays neutral
  ok  real fighter JSON loads
  ok  raw-schema book resolves light chain
  ok  raw-schema book resolves four specials
  ok  raw-schema book resolves the beam
  ok  raw-schema anti-air reach > 1
  ok  raw-schema low normal resolves
  ok  envelope book resolves light chain
  ok  envelope book indexes every move
  ok  envelope book resolves specials
  ok  envelope move facts carry frame data
  ok  envelope ideal range above 1.0
RESULT: 68/68 passed (0 skipped)
```
### animation_test (exit 0)
```
  ok  ik target reachable
  ok  ik knee bends
  ok  ik knee offset from axis
  ok  ik straight leg has no bend
  ok  ik end lands on target
  ok  animator binds idle base
  ok  animator plays action
  ok  fade starts between layers
  ok  fade completes
  ok  action advances by ticks
  ok  bone pose written
  ok  hitstop holds action tick
  ok  hitstop releases
  ok  clear_action fades back
RESULT: 31/31 passed (0 skipped)
```
### audio_test (exit 0)
```
  ok  stream clock advanced
  ok  crossfade lands on battle mode
  ok  battle intensity cap is 1.0
  ok  perc layer target rises with intensity
  ok  cinematic mode swaps in
  ok  cinematic caps effective intensity at 0.9
  ok  pause ducks music to 28%
  ok  stop fades the score out
  ok  restart after stop resumes playing
  ok  kept engine found for dispose test
  ok  double dispose is safe
  ok  calls after dispose are inert
  ok  buses survive dispose for the next engine
  ok  fresh engine reuses the bus graph
RESULT: 78/78 passed
```
### camera_test (exit 0)
```
  ok  event emitted: shake
  ok  event emitted: domainColor
  ok  event emitted: impactFrame
  ok  event emitted: letterbox
  ok  event emitted: sfx
  ok  sfx volume attached
  ok  shot preset well-formed: over_shoulder
  ok  shot preset well-formed: low_hero
  ok  shot preset well-formed: wide_establish
  ok  shot preset well-formed: close_face
  ok  shot preset well-formed: spin_orbit
  ok  shot preset well-formed: impact_push
  ok  shot preset well-formed: slam_down
  ok  unknown shot falls back to wide
RESULT: 40/40 passed (0 skipped)
```
### core_test (exit 0)
```
WARNING: DebugApi: unknown command 'nope'
     at: push_warning (core/variant/variant_utility.cpp:1034)
     GDScript backtrace (most recent call first):
         [0] call_command (res://scripts/core/debug_api.gd:162)
         [1] _test_debug_api (res://scripts/core/core_test.gd:249)
         [2] _initialize (res://scripts/core/core_test.gd:26)
  ok  unknown command returns null
  ok  log stamps the sim tick
  ok  disabled surface drops entries
  ok  attach registers root meta
  ok  surface mirrors log and enabled
  ok  surface exposes dump as a Callable
  ok  surface dump works from meta
  ok  detach removes root meta
RESULT: 76/76 passed
```
### replay_test (exit 0)
```
  ok  recorded duration matches frames
  ok  recorded a checkpoint per interval
  ok  save returns OK
  ok  load returns a Replay
  ok  metadata round-trips
  ok  checkpoints round-trip exactly (int64 via decimal string)
  ok  clean replay verifies ok
  ok  next_frame yields exactly duration ticks
  ok  next_frame empty when exhausted
  ok  frames round-trip losslessly
  ok  corrupted replay loads
  ok  corrupted replay fails verify
  ok  divergence at first checkpoint after corruption (60)
  ok  divergence reports differing hashes
RESULT: 23/23 passed
```
### fighter_test (exit 0)
```
  ok  blocked hit builds meter (5.200 ≈ 5.200)
  ok  parry grants invulnerability
  ok  parry arms cooldown
  ok  parry builds meter (16.000 ≈ 16.000)
  ok  take_hit launch enters launched
  ok  take_hit damage applied
  ok  take_hit knockback applied
  ok  take_hit builds defender meter (4.500 ≈ 4.500)
  ok  deterministic state hash (p1)
  ok  deterministic state hash (p2)
  ok  deterministic snapshot
  ok  deterministic event stream
  ok  scripted run produced events
  ok  scripted run stayed finite
RESULT: 63/63 passed
```
### input_test (exit 0)
```
  PASS  block released
buffer window
  PASS  buffer fills to 8 frames
  PASS  Light press found in window
  PASS  buffer capped at 8 frames
  PASS  press aged out of window
  PASS  Heavy not in window
  PASS  reset clears buffer
touch layout persistence
  PASS  options round-trip
  PASS  left-handed mirrors x
  PASS  safe insets round-trip
  PASS  clamped scale on junk data
  PASS  junk deadzone keeps prior value
RESULT: 38/38 passed (0 skipped)
```
### ragdoll_test (exit 0)
```
  ok  Ragdoll.spawn null on missing bone (direct)
  ok  unknown bone name returns null
  ok  short bone array returns null
  ok  high quality caps ragdolls at 2
  ok  ragdolls auto-removed after 6 s
  ok  low quality caps ragdolls at 1
  ok  effects tracked before clear
  ok  clear removes debris and ragdolls
  ok  clear keeps arena colliders
  ok  clear resets the step accumulator
  ok  dispose tears down the arena
  ok  post-dispose calls are no-ops
RESULT: 40/40 passed
WARNING: 1 ObjectDB instance was leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
```
### progression_test (exit 0)
```
  ok  corrupt save import rejected
  ok  memory store mode
  ok  memory store saves without file
  ok  memory store keeps state
  ok  legacy schema migrates
  ok  future schema rejected
- debug unlock all
  ok  debug flag set
  ok  all fighters unlocked
  ok  goku mastery maxed
  ok  all upgrade ranks maxed
  ok  debug currency buffer
  ok  debug unlocks achievements
  ok  debug forms treated as unlocked
RESULT: 228/228 passed
```
### build_test (exit 0)
```
  ok  giorno: apply_form changes hair colour
  ok  giorno: form hair matches #f7dc8a
  ok  giorno: form eye matches #bfffe0
  ok  giorno: form rig stays fully visible
  ok  giorno: empty form restores base hair
  ok  giorno: empty form restores base eye
  ok  giorno: set_visible(false) reports hidden
  ok  giorno: restore_visibility shows the rig again
  ..  ClassDB knows RigBuilder: false
  ok  portrait seam: builder instantiable with build_rig
  ok  portrait seam: build_rig(manifest spec) -> Node3D
  ok  portrait seam: spec flagged _used_rig (portrait reporting)
  ok  portrait seam: rig root carries the contract skeleton
  ok  portrait seam: rig root has meshes, all visible
RESULT: 46/46 passed
```
### form_layer_test (exit 0)
```
  ok  presence tracks the fade
  ok  aura fades out to zero
  ok  stand family stays visible through updates
  ok  attacking pulse boosts the form light
  ok  arcs reseeded away from origin
  ok  same fx_seed => identical arcs (seeded)
  ok  crackle flares spin with elapsed
  ok  goku has forms
  ok  goku SSJ: aura family on
  ok  goku SSJ: lightning family on
  ok  goku SSJ: spiky long-hair family on
  ok  goku SSJ: wings stay off
  ok  goku SSJ: families visible
  ok  goku SSJ: hair geometry grew
RESULT: 86/86 passed
```
### render_test (exit 0)
```
  ok  set_visible(false) reports hidden
  ok  set_visible(true) reports visible
  ok  weapon archetype has 3 main meshes
  ok  weapon mesh named
  ok  low quality still visible
  ok  quality 0 builds solid surfaces
  ok  hood+dual rig builds
  ok  high quality meshes visible + sized
  ok  style matrix: 22 rigs (all hair + weapon kinds)
  ok  style matrix: every rig visible/sized/weaponed
  ok  form geometry prebuilt at load
  ok  apply_form reuses the cache
  ok  second form swaps cleanly
  ok  form clear restores base mesh
RESULT: 50/50 passed
```
### replay_ui_test (exit 0)
```
  ok  before the first checkpoint resims from tick 0
  ok  back step at 0 is a no-op
  ok  backward scrub to 45 resims from checkpoint 30
  ok  commit moves the cursor
  ok  forward scrub needs no resim
  ok  forced forward scrub resims from checkpoint 60
  ok  seek clamps to duration
  ok  checkpoint hash lookup
  ok  step forward targets 11
  ok  step forward never resims
  ok  script compiles: playback_hud.gd
  ok  script compiles: replay_browser.gd
  ok  script compiles: replay_menu_button.gd
  ok  browser scene instantiates
RESULT: 53/53 passed
```
### hud_test (exit 0)
```
  ok  form timer counts down
  ok  transform slot active
  ok  ultimate callout name
  ok  round reset timer 99
  ok  round reset intro phase
  ok  round reset clears combo
  ok  round counter 2
  ok  match end timer 00
  ok  match end phase
  ok  damage pool capped
  ok  portrait auto layout
  ok  landscape auto layout
  ok  portrait lanes narrower
  ok  portrait lanes valid
RESULT: 48/48 passed
```
### ai_benchmark_test (exit 0)
```
goku vs ichigo  | ace      | 1007 |   2 |  61 |   0 |   4 |  67 |  13 |   0 |   8 |  2 |   0 |   0 | goku
jotaro vs luffy | standard | 1017 |   3 | 110 |   2 |   9 | 113 |  17 |   0 |  19 |  3 |   0 |   0 | jotaro
jotaro vs luffy | ace      | 1024 |   3 |  86 |   2 |   8 |  82 |  14 |   0 |  14 |  3 |   0 |   0 | jotaro
naruto vs goku  | standard | 1034 |   2 |  70 |   0 |   7 |  79 |  18 |   0 |   8 |  2 |   0 |   0 | naruto
naruto vs goku  | ace      | 1041 |   2 |  62 |   0 |   8 |  64 |   7 |   0 |  10 |  2 |   0 |   0 | naruto
ichigo vs jotaro | standard | 1051 |   2 |  49 |   0 |   4 |  65 |   7 |   0 |   5 |  2 |   0 |   0 | jotaro
ichigo vs jotaro | ace      | 1058 |   2 |  48 |   0 |   5 |  61 |   6 |   0 |   4 |  2 |   0 |   0 | jotaro
luffy vs naruto | standard | 1068 |   2 |  69 |   0 |   1 |  65 |   7 |   0 |   9 |  2 |   0 |   0 | naruto
luffy vs naruto | ace      | 1075 |   3 | 114 |   1 |  14 | 133 |  18 |   0 |  18 |  3 |   0 |   0 | luffy

MATCHES 10 | KO RATE 100% (gate >= 50%) | MEAN HITS 77.1 (gate >= 20)
MEAN ROUNDS 2.3 | MEAN BLOCKS 1.0 | MEAN PARRIES 6.6 | MEAN WHIFFS 85.5
MEAN SPECIALS 13.2 | MEAN ULTIMATES 0.0 | MEAN TRANSFORMS 10.6 | STUCK RUNS 0 | ILLEGAL STATES 0
GATE KO-rate>=50%: PASS | GATE mean-hits>=20: PASS | sim legality clean: YES
RESULT: 3/3 passed (0 skipped)
```
### animation_attach_test (exit 0)
```
  ok  freeze(4) also holds for exactly 4 update(ctx, 1) calls
  ok  5th single-tick update resumes motion
--- 200-tick alternating soak ---
  ok  no core bone hits the T-pose in 200 ticks (worst: spine at 2.08°, tick 4)
  ok  >= 6 of 9 arm/leg/spine bones posed (>5°) at every tick (min 8)
       min deviation from rest: upperArmR=19.6° upperArmL=20.7° lowerArmR=2.3° lowerArmL=22.6° thighR=6.7° thighL=5.4° shinR=3.5° shinL=13.5° spine=2.1°
--- 25-fighter clip compilation ---
  ok  found 25 fighter files
  ok  every fighter compiles a non-empty clip bank
  ok  every clip has duration > 0 and keys (0 bad)
  ok  every fighter owns the 16 common clips match_controller targets
  ok  total clips across 25 fighters == 775 (31 each; got 775)
       total clips: 775 | worst-case compile: vegeta 31.28 ms
  ok  compile_set is deterministic for a fixed spec
RESULT: 31/31 passed
```
### arena_fx_test (exit 0)
```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

ARENA_FX_TEST_FAILS=0
RESULT: 6/6 passed
```
### arenas_test (exit 0)
```
  ok  theme layer builds 5+ props: naruto
  ok  theme layer ticks: naruto
  ok  theme layer builds 5+ props: jojo
  ok  theme layer ticks: jojo
  ok  theme layer builds 5+ props: bleach
  ok  theme layer ticks: bleach
WARNING: [ArenaThemes] unknown theme 'unknown', building neutral dressing
     at: push_warning (core/variant/variant_utility.cpp:1034)
     GDScript backtrace (most recent call first):
         [0] build_theme (res://scripts/arenas/arena_themes.gd:121)
         [1] _test_direct_theme_build (res://tests/arenas_test.gd:229)
         [2] _run (res://tests/arenas_test.gd:50)
         [3] _test_platform (res://tests/arenas_test.gd:116)
  ok  unknown theme id builds neutral layer
RESULT: 84/84 passed
```
### audio_wire_test (exit 0)
```
  ok  announce K.O. plays ko_call
  ok  transform plays transform
  ok  ultimateStart plays ultimate_start
  ok  detach stops event -> cue mapping
  ok  battle score started
  ok  score pumps on the stream clock
  ok  set_paused(true) ducks the music (duck < 0.5)
  ok  unpause restores the music (duck > 0.8)
  ok  double dispose is safe
  ok  play after dispose is inert (returns false)
  ok  director released after dispose
  ok  fresh engine reuses the bus graph
RESULT: 37/37 passed
WARNING: 6 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
```
### battle_test (exit 0)
```
  ok  higher health wins timeout
  ok  sim state dict attached
  ok  bound dict is the sim state
  ok  sim fight phase reached
  ok  sim path lands hit
  ok  sim path applies damage
  ok  sim path applies hitstun
  ok  sim path shares used-hit set
  ok  same seed/input → identical health sequence
  ok  combat ignores presentation rng seed
  ok  scripted sequence lands hits
  ok  same seed initial state matches
  ok  battle default bus resolves
  ok  rng parity guard
RESULT: 99/99 passed (0 skipped)
```
### camera_wire_test (exit 0)
```
  ok  set_mode result
  ok  set_mode cinematic
  ok  hitstop freeze: same inputs, same transform
  ok  camera aims at fighters
  ok  letterbox beat present
  ok  impact_frame beats present
  ok  shake beats present
  ok  exactly one final damage beat
  ok  timeline completes
  ok  holds at end
  ok  emits letterbox
  ok  emits impact_frame
  ok  emits shake
  ok  letterbox before shake
RESULT: 20/20 passed (0 skipped)
```
### combat_data_test (exit 0)
```
  ok  move ids sorted count
  ok  meta name
  ok  meta universe
  ok  meta unlock cost
  ok  meta source
  ok  forms passed through
  ok  stats passed through
  ok  style passed through
  ok  synthetic fighter validates clean
  ok  short roster reports errors
  ok  every roster fighter loads and validates
  ok  roster exposes 25 fighters
  ok  multi-hit windows survive the loader
  ok  loaded fighter is cached
RESULT: 140/140 passed (0 skipped)
```
### dev_overlay_test (exit 0)
```
  ok  ring keeps newest event
  ok  ring entries are SvcEvents
  ok  input table shows held RIGHT
  ok  input table shows pressed LIGHT
  ok  frame data move id present
  ok  frame data S/A/R exposed
  ok  wide 1280x720 layout ok
  ok  narrow 390x844 layout ok
  ok  live sim teardown clean
  ok  20 toggles: overlay child count stable
  ok  20 toggles: panel child count stable
  ok  20 toggles: even count restores initial state
  ok  overlay still functional after stress
  ok  toggle teardown clean
RESULT: 32/32 passed
```
### fight_test (exit 0)
```
  ok  two sims created
  ok  battle created
      phase=intro round=1
  ok  advanced 300 ticks
      phase after ticks: fight
  ok  left intro phase
  ok  fighters simulated (moved or acted)
  ok  fighter 0 visible before KO
[fight] no ragdoll for P1 KO — rig stays visible in final pose
  ok  KO keeps fighter represented (rig or ragdoll)
  ok  rematch rebuilds sims
  ok  rematch keeps fighters visible
RESULT: 13/13 passed (0 skipped)
WARNING: 18 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
```
### hud_wire_test (exit 0)
```
  ok  hud scene root is BattleHud
  ok  fighter defs loaded
  ok  battle reached fight phase
  ok  timer reads 99 at round start
  info: real combat damage seen over 300 ticks: false (p1 hp=1000 p2 hp=980)
  ok  health bar tracks health (shown=0.551 target=0.550)
  ok  ghost lags after drop (ghost=0.669 shown=0.551)
  ok  ghost caught up (ghost=0.200 shown=0.200)
  ok  meter reflects state (60 -> 60, 100 -> 100)
  ok  ultimate-ready flag at 100 meter
  ok  combo counts increments (2 -> 5)
  ok  timer counts down 1 s per 60 ticks (94 -> 93)
  ok  1280x720 landscape layout
  ok  390x844 portrait layout
RESULT: 14/14 passed
```
### input_wire_test (exit 0)
```
  ok  merged pressed includes pad latch + both edges
  ok  merged dirX sums analog+digital and clamps
buffer window
  ok  press visible in window for exactly 8 ticks
  ok  press out of window by ticks 9-10
_to_local_point mapping
  ok  identity: untransformed node at origin
  ok  translated node: screen - position
real fight: 600-tick scripted keyboard drive
  ok  P2 health dropped (attack landed via simulated keyboard)
  ok  measured damage > 0
  info  first damage: 32.0 HP at tick 326 (intro=100, total=600)
  info  final P2 health: 806.0 / 1030.0, last frame pressed=0 held=0
  ok  hit landed within the 600-tick window
RESULT: 55/55 passed (0 skipped)
```
### ko_visibility_test (exit 0)
```
  ok  roster sanji: visible_rig() reports visible (RigBuilder)
  ok  roster sasuke: 6 meshes, all visible in tree (RigBuilder)
  ok  roster sasuke: visible_rig() reports visible (RigBuilder)
  ok  roster shanks: 6 meshes, all visible in tree (RigBuilder)
  ok  roster shanks: visible_rig() reports visible (RigBuilder)
  ok  roster vegeta: 4 meshes, all visible in tree (RigBuilder)
  ok  roster vegeta: visible_rig() reports visible (RigBuilder)
  ok  roster yamamoto: 6 meshes, all visible in tree (RigBuilder)
  ok  roster yamamoto: visible_rig() reports visible (RigBuilder)
  ok  roster zoro: 6 meshes, all visible in tree (RigBuilder)
  ok  roster zoro: visible_rig() reports visible (RigBuilder)
ROSTER_SWEEP pass=25 skip=0 fail=0
RESULT: 115/115 passed, 0 skipped
WARNING: 17 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
```
### mobile_boot_test (exit 0)
```
  ok  manager entered tree with viewport
  ok  initial is_portrait matches root geometry
  ok  1280x720 landscape
  ok  baseline flip count is 0 or 1
  ok  390x844 settles portrait
  ok  390x844 emitted exactly once
  ok  844x390 settles landscape
  ok  844x390 emitted exactly once
  ok  same-orientation settle emits nothing
  ok  flapping resize storm emits nothing
  ok  is_portrait unchanged during debounce
  ok  settled debounce emits exactly once
  ok  settled orientation is portrait
  ok  re-settled same orientation emits nothing
RESULT: 43/43 passed
```
### mobile_test (exit 0)
```
  ok  preset 0 leaves a usable viewport
  ok  preset 0 applies render scale
  ok  preset 1 leaves a usable viewport
  ok  preset 1 applies render scale
  ok  preset 2 leaves a usable viewport
  ok  preset 2 applies render scale
  ok  preset 0 disables msaa on low
  ok  mobile recommends overlay
  ok  mobile recommends low preset
  ok  desktop recommends high preset
  ok  desktop is not a mobile class
  ok  web is a mobile class
  ok  overlay enabled in effective config
  ok  override render_scale wins
RESULT: 29/29 passed
```
### modes_test (exit 0)
```
  ok  loss restores full health
  ok  save ok
  ok  restore non-null
  ok  round-trip index/lives/score/health/meter
  ok  round-trip results
  ok  round-trip ladder identical
WARNING: RunState.from_json_dict: schema mismatch, discarding run
     at: push_warning (core/variant/variant_utility.cpp:1034)
     GDScript backtrace (most recent call first):
         [0] from_json_dict (res://scripts/modes/run_state.gd:235)
         [1] load_from (res://scripts/modes/run_state.gd:228)
         [2] _test_run_state_persistence (res://tests/modes_test.gd:214)
         [3] _initialize (res://tests/modes_test.gd:22)
  ok  schema mismatch -> null
RESULT: 48/48 passed
```
### modes_wire_test (exit 0)
```
  ok  fight_config has controller key 'ai_difficulty'
  ok  fight_config has controller key 'seed'
  ok  p1_id == player id
  ok  p2_id == ladder opponent
  ok  ai_difficulty is a real AiProfiles tier (got 'standard')
  ok  cpu true
  ok  final boss difficulty maps to 'limit'
  ok  top-level seed is an int
  ok  fight_config keeps documented key 'p1'
  ok  fight_config keeps documented key 'p2'
  ok  fight_config keeps documented key 'difficulty'
  ok  fight_config keeps documented key 'stage'
  ok  fight_config keeps documented key 'mode'
  ok  fight_config keeps documented key 'modifiers'
RESULT: 64/64 passed
```
### progression_wire_test (exit 0)
```
  ok  tree ranks readable
  ok  challenges non-empty
  ok  spec challenge complete
- tick() pump + save -> reload -> disk round-trip
  ok  save pending after commit
  ok  tick too early does not write
  ok  tick writes when due
  ok  save flushed
  ok  file exists on disk
  ok  round-trip identical
  ok  reloaded currency
  ok  reloaded goku mastery
  ok  reloaded goku energyEfficiency rank
  ok  reloaded vegeta unlocked
RESULT: 94/94 passed
```
### roster_data_test (exit 0)
```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

totals: 325 moves, 74 forms, 420 hit windows across 25 files
determinism: double-load identical = true
--- ROSTER DATA VALIDATION ---
fighter files: 25 (expected 25), fighters validated: 25
ALL CHECKS PASSED
RESULT: 25/25 passed (0 skipped)
```
### save_migration_test (exit 0)
```
  ok  failed import keeps previous profile
  ok  corrupt JSON fails safely (ok=false)
  ok  corrupt JSON reports an error string
  ok  reference parse of corrupt JSON fails safely
  ok  corrupt JSON import fails without throwing
  ok  corrupt JSON does not destroy current profile
  ok  browser wrapper record parses ok
  ok  browser camelCase mapped to Godot shape
  ok  browser import keeps 25 records
  ok  store accepts browser export
  ok  store profile replaced on successful import
  ok  saving twice is idempotent
  ok  export→parse→export is stable
mode: REAL, contract-only (skipped): 0
RESULT: 41/41 passed (0 skipped)
```
### toon_material_test (exit 0)
```
  ok  hull_of(null) is null-safe
  ok  apply(null) is null-safe
  ok  set_flash drives body material
  ok  set_flash drives outline hull in sync
  ok  set_dissolve drives body material
  ok  set_dissolve drives outline hull in sync
  ok  set_flash clamps to 1.0
  ok  set_dissolve clamps to 0.0
  ok  flash/dissolve clear without error
  ok  set_flash accepts a bare ShaderMaterial
  ok  same palette returns the cached material instance
  ok  different palette returns a different template
  ok  instance_for duplicates the template (independent uniforms)
  ok  instance shares the cached Shader resource
RESULT: 23/23 passed
```
### touch_wire_test (exit 0)
```
  ok  portrait: clamped dirX is +1 (right)
  ok  portrait: release resets stick
  ok  every action button latches its BTN bit (last fail: none)
  ok  multitouch: stick + Light register simultaneously
  ok  left-handed: stick zone on right half
  ok  left-handed: button cluster mirrored to left half
  ok  left-handed: stick works in mirrored zone
  ok  safe-area: all buttons inside inner (safe) rect (fail: none)
  ok  safe-area: controls shifted by insets
  ok  safe-area: stick zone functional inside insets
  ok  landscape: stick captured in zone
  ok  landscape: dirY exceeds deadzone (down, +Y)
  ok  _to_local_point identity for untransformed origin node
  ok  _to_local_point respects node offset
RESULT: 18/18 passed
```
### ui_screens_test (exit 0)
```
  ok  stage press updates match_config
  ok  results pushed
  ok  results is a UiScreen
  ok  results shows visible children
  ok  results shows the winner
  ok  results flattens the reward payload
  ok  pause overlay open
  ok  pause overlay is a UiScreen
  ok  pause shows visible children
  ok  pause shows the round score
  ok  pause overlay closed
  ok  title boots
  ok  title is a UiScreen
  ok  title shows visible children
RESULT: 52/52 passed
```
### vfx_test (exit 0)
```
  ok  zone mirrored
  ok  projectile released
  ok  zone released
  ok  ring cap
  ok  smear cap
  ok  decal cap
  ok  quality tier low
  ok  afterimage slots low
  ok  spark emitters capped
  ok  afterimage slots high
  ok  bone trails sampled
  ok  afterimages spawned
  ok  no node leak after 100 cycles
  ok  pools empty after clear
RESULT: 21/21 passed
```
### vfx_wire_test (exit 0)
```
  ok  hit spawns rings
  ok  hit spawns smears
  ok  block handled (no error, fx alive)
  ok  parry spawns white accent
  ok  transform spawns afterimages from contract bones
  ok  ultimateStart locks screen domain
  ok  impactFrame spawns ring at last impact
  ok  ribbons sample moving contract bones
  ok  100 cycles: child count bounded (no leak)
  ok  rings/smears/decals despawn naturally
  ok  particles despawned
  ok  afterimages despawned
  ok  ribbons despawned
  ok  child count still bounded after despawn
RESULT: 24/24 passed
```
