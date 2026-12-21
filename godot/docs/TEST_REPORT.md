# Test Report

- Generated: 2026-12-21 08:48:46 UTC
- Godot: 4.8.stable.official.6b1d9928d
- Import step exit: 0
- Suites: 58  Passed: 3026  Failed: 52  Skipped: 4  Crashed: 8

| suite | passed | failed | skipped | exit | duration |
| --- | --- | --- | --- | --- | --- |
| abilities_test | 76 | 0 | 0 | 0 | 13s (ok) |
| ai_test | 68 | 0 | 0 | 0 | 18s (ok) |
| animation_test | 31 | 0 | 0 | 0 | 7s (ok) |
| audio_test | 76 | 2 | 0 | 1 | 119s (fail) |
| camera_test | 40 | 0 | 0 | 0 | 5s (ok) |
| core_test | 71 | 1 | 0 | 1 | 4s (fail) |
| replay_test | 21 | 2 | 0 | 1 | 5s (fail) |
| fighter_test | 63 | 0 | 0 | 0 | 8s (ok) |
| input_test | 38 | 0 | 0 | 0 | 5s (ok) |
| ragdoll_test | 39 | 1 | 0 | 1 | 16s (fail) |
| progression_test | 228 | 0 | 0 | 0 | 5s (ok) |
| form_layer_test | 1 | 0 | 0 | 0 | 4s (ok) |
| render_test | 50 | 0 | 0 | 0 | 23s (ok) |
| replay_ui_test | 44 | 9 | 0 | 1 | 4s (fail) |
| hud_test | 48 | 0 | 0 | 0 | 6s (ok) |
| arena_fx_test | 0 | 0 | 0 | 124 | 120s (CRASH (timeout)) |
| battle_test | 99 | 0 | 0 | 0 | 9s (ok) |
| combat_data_test | 140 | 0 | 0 | 0 | 4s (ok) |
| fight_test | 3 | 1 | 0 | 1 | 51s (fail) |
| ko_visibility_test | 110 | 0 | 1 | 0 | 64s (ok) |
| mobile_boot_test | 36 | 4 | 0 | 1 | 2s (fail) |
| mobile_test | 29 | 0 | 0 | 0 | 3s (ok) |
| modes_test | 48 | 0 | 0 | 0 | 4s (ok) |
| modes_wire_test | 41 | 2 | 0 | 1 | 3s (fail) |
| progression_wire_test | 94 | 0 | 0 | 0 | 6s (ok) |
| roster_data_test | 0 | 0 | 0 | 0 | 5s (CRASH (no RESULT line)) |
| save_migration_test | 41 | 0 | 0 | 0 | 4s (ok) |
| ui_screens_test | 0 | 0 | 0 | 1 | 3s (CRASH (no RESULT line)) |
| vfx_test | 0 | 1 | 0 | 1 | 4s (fail) |
| abilities_test | 76 | 0 | 0 | 0 | 14s (ok) |
| ai_test | 68 | 0 | 0 | 0 | 20s (ok) |
| animation_test | 31 | 0 | 0 | 0 | 7s (ok) |
| audio_test | 0 | 0 | 0 | 124 | 120s (CRASH (timeout)) |
| camera_test | 40 | 0 | 0 | 0 | 5s (ok) |
| core_test | 71 | 1 | 0 | 1 | 5s (fail) |
| replay_test | 9 | 0 | 0 | 0 | 6s (ok) |
| fighter_test | 63 | 0 | 0 | 0 | 8s (ok) |
| input_test | 38 | 0 | 0 | 0 | 5s (ok) |
| ragdoll_test | 39 | 1 | 0 | 1 | 17s (fail) |
| progression_test | 228 | 0 | 0 | 0 | 6s (ok) |
| form_layer_test | 61 | 18 | 0 | 1 | 7s (fail) |
| render_test | 0 | 0 | 0 | 124 | 120s (CRASH (timeout)) |
| replay_ui_test | 44 | 9 | 0 | 1 | 5s (fail) |
| hud_test | 48 | 0 | 0 | 0 | 5s (ok) |
| arena_fx_test | 0 | 0 | 0 | 0 | 4s (CRASH (no RESULT line)) |
| battle_test | 99 | 0 | 0 | 0 | 9s (ok) |
| combat_data_test | 140 | 0 | 0 | 0 | 5s (ok) |
| fight_test | 0 | 0 | 0 | 124 | 120s (CRASH (timeout)) |
| ko_visibility_test | 80 | 0 | 3 | 0 | 115s (ok) |
| mobile_boot_test | 28 | 0 | 0 | 0 | 5s (ok) |
| mobile_test | 29 | 0 | 0 | 0 | 5s (ok) |
| modes_test | 48 | 0 | 0 | 0 | 5s (ok) |
| modes_wire_test | 43 | 0 | 0 | 0 | 6s (ok) |
| progression_wire_test | 94 | 0 | 0 | 0 | 9s (ok) |
| roster_data_test | 0 | 0 | 0 | 0 | 9s (CRASH (no RESULT line)) |
| save_migration_test | 41 | 0 | 0 | 0 | 6s (ok) |
| ui_screens_test | 52 | 0 | 0 | 0 | 24s (ok) |
| vfx_test | 21 | 0 | 0 | 0 | 9s (ok) |

## Suite output tails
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
### audio_test (exit 1)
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
RESULT: 76/78 passed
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
### core_test (exit 1)
```
     GDScript backtrace (most recent call first):
         [0] call_command (res://scripts/core/debug_api.gd:162)
         [1] _test_debug_api (res://scripts/core/core_test.gd:249)
         [2] _initialize (res://scripts/core/core_test.gd:26)
  ok  unknown command returns null
  ok  log stamps the sim tick
  ok  disabled surface drops entries
ERROR: Parameter "data.tree" is null.
   at: get_tree (scene/main/node.h:559)
   GDScript backtrace (most recent call first):
       [0] attach (res://scripts/core/debug_api.gd:42)
       [1] _test_debug_api (res://scripts/core/core_test.gd:268)
       [2] _initialize (res://scripts/core/core_test.gd:26)
FAIL  attach registers root meta
RESULT: 71/72 passed
```
### replay_test (exit 1)
```
  ok  recorded duration matches frames
  ok  recorded a checkpoint per interval
  ok  save returns OK
  ok  load returns a Replay
  ok  metadata round-trips
  ok  checkpoints round-trip
FAIL  clean replay verifies ok
  ok  next_frame yields exactly duration ticks
  ok  next_frame empty when exhausted
  ok  frames round-trip losslessly
  ok  corrupted replay loads
  ok  corrupted replay fails verify
FAIL  divergence at first checkpoint after corruption (60)
  ok  divergence reports differing hashes
RESULT: 21/23 passed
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
### ragdoll_test (exit 1)
```
   GDScript backtrace (most recent call first):
       [0] _sync_burst (res://scripts/physics_k/debris_system.gd:264)
       [1] spawn_burst (res://scripts/physics_k/debris_system.gd:210)
       [2] spawn_debris (res://scripts/physics_k/physics_world.gd:124)
       [3] _test_clear_and_dispose (res://scripts/physics_k/ragdoll_test.gd:177)
       [4] _initialize (res://scripts/physics_k/ragdoll_test.gd:27)
  ok  effects tracked before clear
  ok  clear removes debris and ragdolls
  ok  clear keeps arena colliders
  ok  clear resets the step accumulator
  ok  dispose tears down the arena
  ok  post-dispose calls are no-ops
RESULT: 39/40 passed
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
### form_layer_test (exit 0)
```
          GDScript backtrace (most recent call first):
              [0] _test_fade_and_stand (res://scripts/render_ext/form_layer_test.gd:342)
              [1] _initialize (res://scripts/render_ext/form_layer_test.gd:29)
SCRIPT ERROR: Invalid call. Nonexistent function 'new' in base 'GDScript'.
          at: _test_lightning_seeded (res://scripts/render_ext/form_layer_test.gd:370)
          GDScript backtrace (most recent call first):
              [0] _test_lightning_seeded (res://scripts/render_ext/form_layer_test.gd:370)
              [1] _initialize (res://scripts/render_ext/form_layer_test.gd:30)
  ok  goku has forms
SCRIPT ERROR: Invalid call. Nonexistent function 'new' in base 'GDScript'.
          at: _test_real_form_json (res://scripts/render_ext/form_layer_test.gd:405)
          GDScript backtrace (most recent call first):
              [0] _test_real_form_json (res://scripts/render_ext/form_layer_test.gd:405)
              [1] _initialize (res://scripts/render_ext/form_layer_test.gd:31)
RESULT: 1/1 passed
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
### replay_ui_test (exit 1)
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
RESULT: 44/53 passed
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
### arena_fx_test (exit 124)
```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

SCRIPT ERROR: Parse Error: Cannot infer the type of "budget" variable because the value doesn't have a set type.
          at: GDScript::reload (res://scripts/vfx/arena_fx.gd:273)
          GDScript backtrace (most recent call first):
              [0] _init (res://tests/arena_fx_test.gd:12)
ERROR: Failed to load script "res://scripts/vfx/arena_fx.gd" with error "Parse error".
   at: load (modules/gdscript/gdscript_resource_format.cpp:50)
   GDScript backtrace (most recent call first):
       [0] _init (res://tests/arena_fx_test.gd:12)
SCRIPT ERROR: Invalid call. Nonexistent function 'new' in base 'GDScript'.
          at: _init (res://tests/arena_fx_test.gd:12)
          GDScript backtrace (most recent call first):
              [0] _init (res://tests/arena_fx_test.gd:12)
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
### fight_test (exit 1)
```
  ok  fight scene instantiates
FAIL  controller present
RESULT: 3/4 passed (0 skipped)
[fight] DEBUG touch check
[fight] DEBUG touch building
ERROR: Pages in use exist at exit in PagedAllocator: N20RasterizerSceneDummy21GeometryInstanceDummyE
   at: ~PagedAllocator (./core/templates/paged_allocator.h:170)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: 3 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
ERROR: 1 RID allocations of type 'N13RendererDummy15MaterialStorage13DummyMaterialE' were leaked at exit.
ERROR: 1 RID allocations of type 'N13RendererDummy15MaterialStorage11DummyShaderE' were leaked at exit.
ERROR: 1 RID allocations of type 'N13RendererDummy9DummyMeshE' were leaked at exit.
ERROR: 1 RID allocations of type 'N17RendererSceneCull8InstanceE' were leaked at exit.
```
### ko_visibility_test (exit 0)
```
       [0] _ready (res://scripts/vfx/impact.gd:62)
       [1] _build_vfx (res://scripts/fight/fight_scene.gd:287)
       [2] _ready (res://scripts/fight/fight_scene.gd:123)
[fight] DEBUG touch check
[fight] DEBUG touch building
ERROR: Pages in use exist at exit in PagedAllocator: N20RasterizerSceneDummy21GeometryInstanceDummyE
   at: ~PagedAllocator (./core/templates/paged_allocator.h:170)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: 3 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
ERROR: 1 RID allocations of type 'N13RendererDummy15MaterialStorage13DummyMaterialE' were leaked at exit.
ERROR: 1 RID allocations of type 'N13RendererDummy15MaterialStorage11DummyShaderE' were leaked at exit.
ERROR: 1 RID allocations of type 'N13RendererDummy9DummyMeshE' were leaked at exit.
ERROR: 1 RID allocations of type 'N17RendererSceneCull8InstanceE' were leaked at exit.
```
### mobile_boot_test (exit 1)
```
          GDScript backtrace (most recent call first):
              [0] _on_size_changed (res://scripts/mobile/orientation_manager.gd:28)
              [1] _test_orientation_detection_and_debounce (res://tests/mobile_boot_test.gd:114)
              [2] _initialize (res://tests/mobile_boot_test.gd:17)
FAIL  settled debounce emits exactly once
  ok  settled orientation is landscape
  ok  simulated android is a mobile class
  ok  android profile selects low preset (0)
  ok  android profile enables touch overlay
  ok  android profile caps target fps at 60
  ok  android profile uses reduced render scale
  ok  android preset leaves Engine.max_fps at 60
  ok  android preset keeps SimConst.FIXED_HZ == 60
  ok  android 390x844 classifies portrait
RESULT: 36/40 passed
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
         [0] from_json_dict (res://scripts/modes/run_state.gd:212)
         [1] load_from (res://scripts/modes/run_state.gd:205)
         [2] _test_run_state_persistence (res://tests/modes_test.gd:214)
         [3] _initialize (res://tests/modes_test.gd:22)
  ok  schema mismatch -> null
RESULT: 48/48 passed
```
### modes_wire_test (exit 1)
```
      perfect=2082 sloppy=1332 (same 2000 ticks)
  ok  S at exactly 0.9 ideal (2025)
  ok  A at 0.7 ideal (1575)
  ok  B at 0.5 ideal (1125)
  ok  C below 0.5 (1124)
  ok  A just below S (2024)
  ok  zero score -> C
  ok  start_match_config has controller keys
  ok  p1/p2 flattened to ids
  ok  modifiers is a 2-entry per-fighter Array
  ok  boss difficulty maps to 'limit' tier
  ok  early fight maps to a valid AiProfiles tier
  ok  empty config past ladder end
  ok  raw fight_config nested p1/p2 (documented mismatch source)
RESULT: 41/43 passed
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
### ui_screens_test (exit 1)
```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

SCRIPT ERROR: Parse Error: Function "_visible_child_count()" not found in base self.
          at: GDScript::reload (res://tests/ui_screens_test.gd:74)
SCRIPT ERROR: Parse Error: Function "_visible_child_count()" not found in base self.
          at: GDScript::reload (res://tests/ui_screens_test.gd:129)
SCRIPT ERROR: Parse Error: Function "_visible_child_count()" not found in base self.
          at: GDScript::reload (res://tests/ui_screens_test.gd:143)
SCRIPT ERROR: Parse Error: Function "_visible_child_count()" not found in base self.
          at: GDScript::reload (res://tests/ui_screens_test.gd:157)
ERROR: Failed to load script "res://tests/ui_screens_test.gd" with error "Parse error".
   at: load (modules/gdscript/gdscript_resource_format.cpp:50)
```
### vfx_test (exit 1)
```
              [0] _run (res://tests/vfx_test.gd:49)
SCRIPT ERROR: Parse Error: Cannot infer the type of "battle" variable because the value doesn't have a set type.
          at: GDScript::reload (res://scripts/vfx/vfx_manager.gd:164)
          GDScript backtrace (most recent call first):
              [0] _run (res://tests/vfx_test.gd:49)
SCRIPT ERROR: Parse Error: Function "_sims_from()" not found in base self.
          at: GDScript::reload (res://scripts/vfx/vfx_manager.gd:165)
          GDScript backtrace (most recent call first):
              [0] _run (res://tests/vfx_test.gd:49)
ERROR: Failed to load script "res://scripts/vfx/vfx_manager.gd" with error "Parse error".
   at: load (modules/gdscript/gdscript_resource_format.cpp:50)
   GDScript backtrace (most recent call first):
       [0] _run (res://tests/vfx_test.gd:49)
FAIL  vfx manager compiles
RESULT: 0/1 passed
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
### audio_test (exit 124)
```
       [1] play_sfx_ratio (res://scripts/audio/audio_engine.gd:403)
       [2] _on_transform (res://scripts/audio/audio_attach.gd:128)
       [3] emit_event (res://scripts/core/event_bus.gd:17)
       [4] _test_attach_wiring (res://scripts/audio/audio_test.gd:340)
       [5] _initialize (res://scripts/audio/audio_test.gd:27)
  ok  transform -> transform
  ok  fighterEvent chargeStart opens the bed
  ok  every second chargeTick plays charge_tick
  ok  fighterEvent transformEnd -> transform_end
  ok  fighterEvent formEnd -> form_end
  ok  detach stops event handling
  ok  start_music creates the director
  ok  menu mode selected
  ok  menu is playing
  ok  menu caps effective intensity at 0.36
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
### core_test (exit 1)
```
     GDScript backtrace (most recent call first):
         [0] call_command (res://scripts/core/debug_api.gd:162)
         [1] _test_debug_api (res://scripts/core/core_test.gd:249)
         [2] _initialize (res://scripts/core/core_test.gd:26)
  ok  unknown command returns null
  ok  log stamps the sim tick
  ok  disabled surface drops entries
ERROR: Parameter "data.tree" is null.
   at: get_tree (scene/main/node.h:559)
   GDScript backtrace (most recent call first):
       [0] attach (res://scripts/core/debug_api.gd:42)
       [1] _test_debug_api (res://scripts/core/core_test.gd:268)
       [2] _initialize (res://scripts/core/core_test.gd:26)
FAIL  attach registers root meta
RESULT: 71/72 passed
```
### replay_test (exit 0)
```
  ok  battle and fighter domains differ
  ok  nested containers order-independent
  ok  hash stable across key insertion order
  ok  battle hash stable across key insertion order
SCRIPT ERROR: Invalid call. Nonexistent function 'new' in base 'GDScript'.
          at: _test_record_save_load_verify (res://scripts/core/replay_test.gd:126)
          GDScript backtrace (most recent call first):
              [0] _test_record_save_load_verify (res://scripts/core/replay_test.gd:126)
              [1] _initialize (res://scripts/core/replay_test.gd:59)
SCRIPT ERROR: Invalid call. Nonexistent function 'load' in base 'GDScript'.
          at: _test_corrupt_frame_divergence (res://scripts/core/replay_test.gd:199)
          GDScript backtrace (most recent call first):
              [0] _test_corrupt_frame_divergence (res://scripts/core/replay_test.gd:199)
              [1] _initialize (res://scripts/core/replay_test.gd:60)
RESULT: 9/9 passed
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
### ragdoll_test (exit 1)
```
   GDScript backtrace (most recent call first):
       [0] _sync_burst (res://scripts/physics_k/debris_system.gd:264)
       [1] spawn_burst (res://scripts/physics_k/debris_system.gd:210)
       [2] spawn_debris (res://scripts/physics_k/physics_world.gd:124)
       [3] _test_clear_and_dispose (res://scripts/physics_k/ragdoll_test.gd:177)
       [4] _initialize (res://scripts/physics_k/ragdoll_test.gd:27)
  ok  effects tracked before clear
  ok  clear removes debris and ragdolls
  ok  clear keeps arena colliders
  ok  clear resets the step accumulator
  ok  dispose tears down the arena
  ok  post-dispose calls are no-ops
RESULT: 39/40 passed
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
### form_layer_test (exit 1)
```
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: 504 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
ERROR: 168 RID allocations of type 'N13RendererDummy15MaterialStorage13DummyMaterialE' were leaked at exit.
ERROR: 2 RID allocations of type 'N13RendererDummy15MaterialStorage11DummyShaderE' were leaked at exit.
ERROR: 168 RID allocations of type 'N13RendererDummy9DummyMeshE' were leaked at exit.
ERROR: 168 RID allocations of type 'N17RendererSceneCull8InstanceE' were leaked at exit.
```
### render_test (exit 124)
```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

SCRIPT ERROR: Parse Error: Identifier "style" not declared in the current scope.
          at: GDScript::reload (res://scripts/render/rig_builder.gd:66)
SCRIPT ERROR: Parse Error: Identifier "rig" not declared in the current scope.
          at: GDScript::reload (res://scripts/render/rig_builder.gd:124)
SCRIPT ERROR: Compile Error: Failed to compile depended scripts.
          at: GDScript::reload (res://scripts/render/render_test.gd:0)
ERROR: Failed to load script "res://scripts/render/render_test.gd" with error "Compilation failed".
   at: load (modules/gdscript/gdscript_resource_format.cpp:50)
=== stickverse godot rig render test ===
SCRIPT ERROR: Invalid call. Nonexistent function 'new' in base 'GDScript'.
          at: _initialize (res://scripts/render/render_test.gd:30)
          GDScript backtrace (most recent call first):
              [0] _initialize (res://scripts/render/render_test.gd:30)
```
### replay_ui_test (exit 1)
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
RESULT: 44/53 passed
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
### arena_fx_test (exit 0)
```
   32 |  vec2 cell_uv = rp / dot_size;
   33 |  vec2 cell = floor(cell_uv);
SHADER ERROR: Invalid arguments for the built-in function: "mat2(float,float,float,float)".
          at: (null) (:31)
          GDScript backtrace (most recent call first):
              [0] build_panels (res://scripts/vfx/arena_fx.gd:215)
              [1] build_for_stage (res://scripts/vfx/arena_fx.gd:289)
              [2] _init (res://tests/arena_fx_test.gd:20)
ERROR: Shader compilation failed.
   at: shader_set_code (servers/rendering/dummy/storage/material_storage.cpp:192)
   GDScript backtrace (most recent call first):
       [0] build_panels (res://scripts/vfx/arena_fx.gd:215)
       [1] build_for_stage (res://scripts/vfx/arena_fx.gd:289)
       [2] _init (res://tests/arena_fx_test.gd:20)
ARENA_FX_TEST_FAILS=0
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
### fight_test (exit 124)
```
   GDScript backtrace (most recent call first):
       [0] _safe_instance (res://scripts/fight/fight_scene.gd:778)
       [1] _try_make (res://scripts/fight/fight_scene.gd:765)
       [2] _build_skeleton (res://scripts/fight/fight_scene.gd:461)
       [3] create_fighter_view (res://scripts/fight/fight_scene.gd:436)
       [4] _duck_call (res://scripts/fight/match_controller.gd:1058)
       [5] _rebuild_views (res://scripts/fight/match_controller.gd:656)
       [6] start_match (res://scripts/fight/match_controller.gd:169)
       [7] start_match (res://scripts/fight/fight_scene.gd:155)
       [8] _ready (res://scripts/fight/fight_scene.gd:129)
[fight] optional subsystem missing, using fallback: RigBuilder (script at res://scripts/render/rig_builder.gd)
  ok  controller present
  ok  two sims created
  ok  battle created
      phase=intro round=1
```
### ko_visibility_test (exit 0)
```
  ok  roster vegeta: 2 meshes, all visible in tree (stub rig from JSON)
  ok  roster yamamoto: 2 meshes, all visible in tree (stub rig from JSON)
  ok  roster zoro: 2 meshes, all visible in tree (stub rig from JSON)
ROSTER_SWEEP pass=25 skip=0 fail=0
RESULT: 80/80 passed, 3 skipped
ERROR: Pages in use exist at exit in PagedAllocator: N20RasterizerSceneDummy21GeometryInstanceDummyE
   at: ~PagedAllocator (./core/templates/paged_allocator.h:170)
WARNING: Leaked instance dependency: Bug - did not call instance_notify_deleted when freeing.
   at: ~Dependency (servers/rendering/storage/utilities.cpp:56)
WARNING: 3 ObjectDB instances were leaked at exit (run with `--verbose` for details).
   at: cleanup (core/object/object.cpp:2609)
ERROR: 1 RID allocations of type 'N13RendererDummy15MaterialStorage13DummyMaterialE' were leaked at exit.
ERROR: 1 RID allocations of type 'N13RendererDummy15MaterialStorage11DummyShaderE' were leaked at exit.
ERROR: 1 RID allocations of type 'N13RendererDummy9DummyMeshE' were leaked at exit.
ERROR: 1 RID allocations of type 'N17RendererSceneCull8InstanceE' were leaked at exit.
```
### mobile_boot_test (exit 0)
```
  ok  preset 2 preserves SimConst.FIXED_HZ == 60
  ok  preset 2 sim_hz_preserved()
  ok  max_fps actually changes across levels (60/60/0)
  ok  sim fixed_hz still 60 after budget freed
=== orientation manager: one emission per real rotation ===
  ok  844x390 settles landscape
  ok  landscape flip emitted exactly once
  ok  390x844 settles portrait
  ok  portrait flip emitted exactly once
  ok  same-orientation re-settle emits nothing
  ok  simulated android selects low preset (0)
  ok  simulated android enables touch overlay
  ok  simulated android caps target fps at 60
  ok  simulated android uses 0.75 render scale
RESULT: 28/28 passed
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
         [0] from_json_dict (res://scripts/modes/run_state.gd:212)
         [1] load_from (res://scripts/modes/run_state.gd:205)
         [2] _test_run_state_persistence (res://tests/modes_test.gd:214)
         [3] _initialize (res://tests/modes_test.gd:22)
  ok  schema mismatch -> null
RESULT: 48/48 passed
```
### modes_wire_test (exit 0)
```
      perfect=2082 sloppy=1332 (same 2000 ticks)
  ok  S at exactly 0.9 ideal (2025)
  ok  A at 0.7 ideal (1575)
  ok  B at 0.5 ideal (1125)
  ok  C below 0.5 (1124)
  ok  A just below S (2024)
  ok  zero score -> C
  ok  start_match_config has controller keys
  ok  p1/p2 flattened to ids
  ok  modifiers is a 2-entry per-fighter Array
  ok  boss difficulty maps to 'limit' tier
  ok  early fight maps to a valid AiProfiles tier
  ok  empty config past ladder end
  ok  raw fight_config nested p1/p2 (documented mismatch source)
RESULT: 43/43 passed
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
