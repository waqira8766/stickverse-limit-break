# Godot 4.8 Rebuild — Third-Party Repository Evaluation

Surveyed **2026-12-21** for the Godot 4.8 rebuild. Each repo was inspected through
the GitHub API and raw source reads; nothing was cloned or executed. Stars and
push dates are snapshots.

**Scope.** This file owns section A only (engine, rigging, destruction).
Section B (presentation, audio, remaining tooling) belongs to W20.

**Verdict legend**

| Verdict | Meaning |
| --- | --- |
| **ADOPT** | Use as-is; shipped or build-critical. |
| **ADAPT** | Take the algorithm/code/asset into our tree, modified. |
| **REFERENCE ONLY** | Read for technique; no code or assets copied. |
| **REJECT** | Do not use; reason recorded. |

**Hard filters** (from `godot/CONTRACTS.md` and `AGENTS.md`): MIT/Apache/CC0/
CC-BY/OFL only; no GPL in shipped code; no `@tool` or editor-plugin registration
without approval; `project.godot` is orchestrator-owned; nothing unverified on
4.8 may be required to boot. A repo that is merely *interesting* is not a
dependency.

## A. Engine, Rigging, Destruction

### A.1 NoisyChain/Sakuga-Engine — REFERENCE ONLY

- **Snapshot:** 267★, MIT, last push **2026-11-27**, 1.8k files.
- **Target:** Godot **4.7 .NET** (`Godot.NET.Sdk/4.7.2`, `net8.0`), project
  features `4.7 / C# / GL Compatibility`, 2D 1v1 only.
- **What it actually is:** a complete game project used as a template, not an
  addon. It ships a state system, stances, projectiles, frame-data **events**
  (conditions + actions), hit notifications, integer proration math, an
  experimental AI, hitbox viewers, input remapping, and rollback netcode via a
  bundled PleaseResync + LiteNetLib adapter. Example fighters are Dummy and
  Kaede (author's own art); nothing here is a drop-in module.
- **Why not ADAPT/ADOPT:** the engine is C# and assumes you build *inside* its
  project. Our rebuild is GDScript under GL Compatibility with the combat core
  already ported from TypeScript. Adding C# would mean a second toolchain, the
  .NET Godot build, and an export constraint, in exchange for zero combat logic
  we do not already have. It is also 2D-only and owns its own project settings.
- **Integration path:** none. Read `Scripts/SakugaEngine/Components/
  AnimationViewer.cs`, `Resources/FrameDataEvents/*`, `Resources/AttackProfile.cs`,
  `Components/SakugaProrations.cs`, `Components/HitNotifications.cs`. Copy
  semantics, never files.
- **Risk:** engine-as-template, C#/.NET, 2D units/camera, no 4.8 claim. Highest
  value of the seven as a *design* reference; zero value as a dependency.

### A.2 aminRX/shoto-fighter-godot — REFERENCE ONLY

- **Snapshot:** 5★, code MIT, last push **2026-08-02**, Godot **4.4+** (tested
  4.7.1), GDScript + bundled gdUnit4.
- **What it provides:** a tested SF2-style 2D fighter: node-per-state FSM,
  `MoveData extends Resource` frame data, pure `core/` modules, 18 normals,
  directional block, chip, throws + tech, numpad motion parser + input buffer,
  cancels, damage scaling, an AI that feeds the same `InputFrame` as a human,
  and a unit/integration/e2e test taxonomy with a `FakeInput` fixture.
- **Why not ADAPT:** our sim is tick-based and in metres, theirs is 2D pixels;
  our frame data already ships as JSON and the combat arbiter is ported. The
  one transferable thing is the *shape* of the test suite (pure RefCounted core
  tested without a SceneTree, fake input source, e2e in the real scene), not
  its code.
- **Integration path:** review checklist only for W2/W22. **Never** copy
  `assets/kfm/` or `core/kfm_frames.gd`: the Kung Fu Man sprites are an Elecbyte
  M.U.G.E.N extract under **CC BY-NC** (non-commercial), added in the repo's
  most recent commit.
- **Risk:** CC BY-NC art, gdUnit4 needs `addons/` + plugin registration, test
  counts are inconsistent in the README (78/78 vs 98/98). No runtime risk
  because nothing is taken.

### A.3 Frisciaman/GodotFightingGame — REJECT

- **Snapshot:** 1★, MIT, **one commit** ("NEW PROJECT", 2026-05-31), 30 MB.
- **What it actually is:** a re-upload of `blast-harbour/Godot-Rollback-Fighter-Demo`
  (MIT, 2024). `LICENSE` still says "Copyright (c) 2024 blast-harbour"; the
  README credits BimDav's Delta Rollback and Snopek's SG Physics 2D. It bundles
  the `delta_rollback` C++ GDExtension, an `sg-physics-2d` submodule, prebuilt
  `bin/`, plus `.DS_Store` and `.sconsign.dblite`. README says Godot 4.2.2 while
  `project.godot` says 4.4.
- **Why REJECT:** no authored code, no clear fork/attribution trail, stale 2D
  rollback demo, committed build artifacts, no 4.8 claim. It is a mirror, not a
  project to depend on.
- **Integration path:** none. If rollback ever enters scope, go to the upstream
  `godot-rollback-netcode` / Delta Rollback and SG Physics 2D repos directly.
- **Risk:** provenance and maintenance, not license.

### A.4 VAST-AI-Research/UniRig — REFERENCE ONLY

- **Snapshot:** 2.7k★, MIT code **and** MIT weights (HF tag `license: mit`),
  last code change 2025, README updates through **2026-06-04**. SIGGRAPH 2025;
  successor is SkinTokens.
- **What it provides:** offline autoregressive auto-rigging — skeleton-tree
  tokenization for skeleton prediction, bone-point cross attention for
  per-vertex skin weights, a Blender VRM add-on, and the Rig-XL/VRoid datasets.
  Bone-attribute (stiffness) prediction is still unreleased.
- **Why not ADAPT:** it is Python 3.11 + PyTorch + spconv/torch_scatter/
  flash_attn, GPU-only, ~11.5 GB of checkpoints, with no Godot integration. Its
  input is a skinned-mesh candidate; our fighters are code-defined `Skeleton3D`
  silhouettes on a fixed 28-bone contract with no skin weights. Running it would
  mean authoring GLB bodies and abandoning the procedural stickman pipeline.
- **Integration path:** only if a future milestone imports an external skinned
  GLB; then run it offline and retarget in Blender to the rig contract.
- **Risk:** heavy dependencies, dataset licenses are separate from the model,
  no runtime role. Reference value is the skeleton-tokenization idea, not code.

### A.5 Bonbon-izo/rosalie-blackwood-character — ADAPT (WiggleBone only)

- **Snapshot:** 2★, MIT (root `LICENSE`, BonBon 2026), 3 commits all on
  **2026-09-19**, 33 MB, Godot **4.7+ Forward Plus**.
- **What it provides:** an anime third-person character base — skinned GLB with
  LOD, two custom shaders, blend-shape face with a pattern/blink `FaceAnimator`,
  eye-jitter `SkeletonModifier3D`, head/eye look-at, third-person controller, an
  `AnimationStateMachine` with transition resources, and a bundled **WiggleBone
  3.0.1** (MIT) for procedural hair.
- **What to take:** only the WiggleBone runtime modifier for `hair_1..4` /
  `sash_1..2`. `SkeletonModifier3D` runs after animation writes, so it layers on
  top of `FighterAnimator` instead of fighting it.
- **Why not take the rest:** wrong art direction (humanoid anime character, not
  stickman), Forward Plus shaders and 4.7-only look-at modifiers under GL
  Compatibility, and the controller/animation state machine duplicates W7's
  tick-driven animator.
- **Integration path:** vendor runtime scripts under
  `godot/third_party/wigglebone/` with the upstream `LICENSE`; skip `plugin.gd`,
  gizmos and icons so no editor plugin or `project.godot` change is needed.
  Add an `ATTRIBUTION_GODOT.md` row (W21).
- **Risk:** one-day-old repo with no follow-up; bundled deprecated
  `wiggle_bone.gd` uses `_process(delta)` and a global pose override (prefer
  `WiggleRotationModifier3D`); its README attributes copyright to "Adam Kormos"
  while `LICENSE` says **Simon Schoenenberger (2024)** — use the LICENSE text.

### A.6 seadaemon/Destronoi — ADAPT (algorithm port)

- **Snapshot:** 38★, MIT (George Power), plugin v0.5 **beta**, Godot **4.2.x**,
  code last changed 2024-08-21, last commit **2025-01-09** — effectively stale.
- **What it provides:** a 3D Voronoi Subdivision Tree (VST) fracture plugin for
  convex `ArrayMesh` props. It recursively bisects a mesh with the plane
  equidistant between two random interior sites, producing 2^n fragments with
  convex collision shapes, mass normalized to the source body, and an optional
  radial "combust" impulse. Three scripts total, MIT, small enough to audit.
- **Why ADAPT:** this is exactly the debris primitive W18 needs for lantern
  pillars, rocks and torii beams. The *algorithm* is reusable; the *plugin* is
  not: it is an `@tool` EditorPlugin (contract forbids that without approval),
  it places sites with global `randfn` (non-deterministic), it generates the
  whole tree at `_ready` on every node (load spike), it supports a single convex
  surface only, it drops UVs, and it requires the sibling to be named
  `MeshInstance3D`.
- **Integration path:** port to `godot/scripts/physics_k/fracture_vst.gd` +
  `fracture_pool.gd` (W18), seeded from `Rng`, pre-baked at arena load, spawned
  from a pool. Do **not** install `addons/destronoi` or enable the plugin.
  Add an `ATTRIBUTION_GODOT.md` row.
- **Risk:** unmaintained 4.2 code, quadratic site-rejection sampling, tree
  heights above 6 slow down sharply (author's own benchmark), no 4.8 test.
  Mitigated by porting only the geometry math and capping fragment counts.

### A.7 Sods2/godot-mcp — ADAPT (dev tooling)

- **Snapshot:** 4★, MIT, v1.3.0 released **2026-10-22**, last push
  **2026-10-25**, Node ≥18. Supports Godot **4.3–4.7**, verified on 4.6.3 and
  4.7.2.
- **What it provides:** a stdio MCP server (84 tools) plus a GDScript `@tool`
  editor plugin that opens a TCP bridge on `127.0.0.1:6008`. Useful subsets:
  `--check-only` script validation, running scenes with stdout/stderr capture,
  editor and running-game screenshots, profiler/debugger access, GUT/gdUnit4/
  built-in test discovery. File-based tools work without the editor bridge.
- **Why ADAPT, not ADOPT:** **4.8 is not in its verified matrix**, the bridge
  scrapes editor internals (the `EditorLog` dock tree changed in 4.6 and again
  in 4.7, so another 4.8 reshuffle is likely), and it writes `.tscn` /
  `project.godot` plus registers a `ClaudeBridgeGameCapture` autoload — all
  orchestrator-owned. W22 already owns `godot/tools_evidence/`.
- **Integration path:** developer-machine MCP only, never a build dependency.
  Prefer read-only/validation/screenshot tools; review any file write as a
  normal diff; no autoload in the shipped project; keep absolute paths out of
  committed config.
- **Risk:** version drift on 4.8, editor-plugin enablement per project, and a
  historical scene round-trip data-loss class bug on 4.6+ (fixed in 1.2.0 per
  the changelog — re-verify before letting it write scenes).

### A.8 Cross-cutting flags

- **No GPL** in any of the seven. The only non-commercial license is shoto's
  Kung Fu Man art (**CC BY-NC**), which is also the only ripped-asset risk here.
- **No Godot 3-only repos.** The stale ones are Godot 4.2-era (Destronoi) and a
  4.2/4.4 mirror (Frisciaman).
- **Nothing is verified on 4.8.** No repo claims it. Only dev tooling and
  presentation code may be 4.8-unverified; sim code may not depend on any of it.
- **Two code lifts are proposed**, both MIT (Destronoi algorithm, WiggleBone
  runtime). Both need attribution rows and neither may write combat state.
- **Rejected/not adopted:** Frisciaman (mirror), Sakuga (C# 2D template),
  shoto (2D, CC BY-NC art), UniRig (offline GPU rigger).

### A.9 Technique notes — actionable, keyed to workers

Even a REFERENCE ONLY repo can supply technique. Nothing below copies code; the
two code lifts are marked as such.

#### A.9.1 Sakuga → W7 animation (impact/anticipation timing), W8/W11

Sakuga does not ship an "impact frame" feature; it ships the primitives that make
one cheap. The recipe below is ours, derived from its `FrameDataEvent`,
`AnimationViewer`, `AttackProfile` and `HitNotifications` design.

- **Seek, never play (W7).** Sakuga's `AnimationViewer.ViewAnimations` computes
  `targetFrame` from the sim frame, clamps to `AnimationRange`, applies
  `FrameStepping`, then `AnimationPlayer.seek(targetFrame * Speed / 60.0)`.
  Any `AnimationPlayer`-backed clip we add (ultimate cinematics, arena props)
  must be seeked from the integer sim tick, never advanced by `delta`. Our
  `FighterAnimator` already advances on integer ticks and `freeze()` already
  holds the pose through hitstop — keep that and extend the same rule to new
  players.
- **"On twos" frame stepping (W7).** Sakuga's `FrameStepping` quantizes the
  sampled frame (`(frame - at_frame) % frame_stepping`). Expose a
  presentation-only `pose_step` (1/2/3 ticks) per clip: hitboxes stay at 60 Hz,
  poses update every 2 ticks for anime cadence. Quantize only the pose sample,
  never the sim.
- **Impact-frame recipe (W7 + W8).** At contact tick `c` the arbiter already
  emits `hit` with `hitstop`; add presentation beats around it:
  1. `c-1`: anticipation hold — 1 tick with the wind-up pose at 90% blend.
  2. `c`: contact pose held for the full hitstop (`freeze`), plus one smear
     afterimage of the striking limb (2–3 ticks, ~30% alpha) and a 1-tick
     white flash quad (presentation layer, skipped on low preset).
  3. `c+1..c+3`: character shake — 0.02–0.04 m decaying offset on `chest`/`head`
     bones, never on the sim transform.
  4. first 6 ticks after hitstop: set `pose_step = 2`, then back to 1.
  5. audio: duck the music bus by ~-6 dB for 2 ticks at `c` (W14).
- **Data-driven frame events (W7/W8/W17).** Sakuga's `FrameDataEvent` is just
  `conditions[] + actions[]`; conditions include `AtFrameCondition` (frame or
  modulo) and `OnHitstopCondition`; actions include spawn VFX, play sound,
  camera shake, character shake, super flash, spawn actor. Implement the same
  as a **sidecar** table keyed by move id (e.g.
  `godot/data/move_events/<move_id>.json`) so the W5 fighter schema does not
  change: `{tick, when: "always|on_hit|on_block|on_hitstop", do: "vfx|sfx|shake|
  flash|notify", args}`. Consumers emit/read through `SvcEvents`; no consumer
  may touch `FighterSim`.
- **Hit notifications (W11).** Sakuga pools notification strings with a tick
  timer (`HitNotifications.Notify` finds a free slot, sets
  `NotificationDuration`, clears on expiry). Copy the pooling pattern for
  `COUNTER` / `PARRY` / `PERFECT` labels in the HUD; tick-based expiry only.
- **Proration reference (W3/BALANCE, read-only).** `SakugaProrations` is
  integer-only (`ushort` base/corner damage scaling, same-move, gravity and
  hitstun proration, min clamps). Useful as an integer-math cross-check if
  balance work revisits our scaling; do not replace the ported arbiter.

#### A.9.2 Destronoi → W18 physics (fracture/debris)

Port target: `godot/scripts/physics_k/fracture_vst.gd` plus a small pool. The
algorithm is MIT; the plugin wrapper is not used.

- **Pre-bake, don't generate on hit.** Build the VST at arena load for each
  destructible and cache fragment meshes + `ConvexPolygonShape3D`. On break,
  hide the source and activate pooled bodies; zero mesh work in the hit frame.
- **Seeded sites (determinism).** Replace `randfn(avg, 0.1)` with
  `Rng.derive("fracture:" + prop_id)`; rejection-sample a point pair and accept
  only points inside the convex hull (ray-parity test against the faces, as
  Destronoi does with upward rays). Same match seed ⇒ same shards.
- **Bisection math.** `normal = (b - a).normalized()`, plane through the
  midpoint; per triangle classify 0/1/2/3 vertices above; split crossed edges
  with `Plane.intersects_segment`; fan-cap the cut polygon around its centroid;
  emit the cap for both halves with opposite winding and an inner vertex colour
  for interior faces.
- **Fragment bodies.** `RigidBody3D` + `CollisionShape3D` with
  `mesh.create_convex_shape(false, false)`; mass ∝ AABB volume, rescaled so
  Σmass equals the source mass; inherit the source linear/angular velocity, then
  add a radial impulse `(frag_centroid - source_center).normalized() *
  combust_velocity`.
- **Determinism boundary.** Fracture is cosmetic: run it on a presentation RNG
  stream derived per match/prop, never `randf()`, and never feed fragment
  collisions back into fighter health or positions.
- **Budget.** 8 fragments per prop (`tree_height = 3`), at most 2 props
  fracturing per tick, sleep after ~90 ticks, free after ~180. Destronoi's own
  benchmark shows height >6 is slow; mobile budget is the binding constraint.
- **Limits to respect.** Convex single-surface `ArrayMesh` only; UVs are lost,
  so pillars/lanterns use vertex-colour or triplanar materials (W21/W8); the
  source body is freed by `destroy()` — reparent fragments to the arena, not to
  the destroyed prop.

#### A.9.3 Rosalie/WiggleBone → W6/W7 (secondary motion)

- **Vendor only runtime scripts** (`wiggle_properties.gd`,
  `wiggle_rotation_modifier_3d.gd`, `wiggle_position_modifier_3d.gd` and their
  property resources) into `godot/third_party/wigglebone/` with the LICENSE.
  Skip `plugin.gd`, `*_gizmo_plugin.gd` and icons: no editor registration, no
  `project.godot` edit.
- **Attach as `SkeletonModifier3D`** under `Skeleton3D` for `hair_2..4` and
  `sash_1..2` only. It runs after animation poses are written, so it layers on
  top of `FighterAnimator` rather than overwriting it (the deprecated
  `WiggleBone` node uses `_process(delta)` and a global pose override — avoid
  it).
- **Tuning:** stiffness high / damping mid on the short hair chain, softer on
  sash; clamp max angle 15–25°; no collision. This is flavour, not simulation:
  it must never be read by combat, AI or input.
- **Frame-rate guard:** clamp incoming `delta` to ≤1/30 s and substep at most
  twice; a hitch must not blow the chain up. Hitstop may let hair keep moving
  (VFX continue) — if that reads wrong, freeze it with the animator instead.
- **Fallback:** if the modifier fights the animator or fails to parse on 4.8,
  implement a ~30-line critically damped spring on two bones inside
  `FighterAnimator` at a fixed 1/60 step. That is cheaper than debugging a
  third-party plugin for a stickman.
- **Attribution:** use the LICENSE copyright (Simon Schoenenberger, 2024), not
  the README's conflicting "Adam Kormos" line.

#### A.9.4 godot-mcp → W22 evidence/tooling

- Run it on a developer machine over stdio; point `GODOT_PATH` at the 4.8
  binary. Use `godot_validate_script` (`--check-only`), `godot_run_scene` with
  stdout capture, and screenshots. These complement, not replace,
  `godot/tools_evidence/`.
- **Do not enable the editor bridge in CI** and do not commit a `.mcp.json`
  containing absolute paths. If the bridge is used locally, expect 4.8 dock
  scraping to be unverified.
- Never let it rewrite `.tscn` or `project.godot` (orchestrator-owned), and
  never keep the `ClaudeBridgeGameCapture` autoload in the shipped project.

#### A.9.5 Not adapted, and why

- **shoto-fighter-godot:** only the test taxonomy is worth reading (pure core
  tested without a SceneTree, fake input source, e2e in the real scene). Its
  2D pixel units, Resource-based frame data and CC BY-NC art do not fit.
- **UniRig:** relevant only if a milestone imports an external skinned GLB;
  then run it offline and retarget in Blender. No runtime or pipeline role now.
- **Frisciaman:** rejected as a mirror. If rollback netcode is ever scheduled,
  evaluate the upstream Snopek/BimDav repos directly.

## B. Presentation, Audio, Tools

Section B covers shaders, cameras, VFX, AI authoring, audio, touch input, dialogue
and the video toolchain. Sources were read through the GitHub and GitLab APIs
(license file, `plugin.cfg`, `.gdextension` platform matrix, releases, issues);
nothing was cloned, installed or executed.

**Engine baseline:** Godot **4.8.stable.official.6b1d9928d** (4.8 released
2026-12-10), renderer **GL Compatibility**, shipping targets **web + Android +
Linux** (`godot/tools_build/`). Any addon must cover all three.

**Snapshot:** all ten checked **2026-12-21**. Stars/push dates are snapshots.

### B.1 AzPepoze/godot-vrm — REFERENCE ONLY

- **Snapshot:** 31★, MIT (root `LICENSE`; VRM sample models carry separate
  licenses in `docs/LICENSE_SAMPLES.txt`), plugin `2.6.1`, last push
  **2026-12-17**, declared "Godot 4.3+". Two addons: `addons/vrm` and
  `addons/mtoon`.
- **What it provides:** VRM 0.x/1.0 import and export, the **MToon** toon shader
  (light ramp, outline, rim, matcap, emission), runtime spring-bone physics via a
  native `vrm_physics` GDExtension, and humanoid retarget helpers.
- **Why REFERENCE ONLY:** the spring-bone GDExtension is
  `compatibility_minimum=4.3` with libraries for **linux, windows, macos only** —
  no web, no Android, i.e. two of our three targets cannot load it. The importer
  itself is pointless for us: fighters are code-defined 28-bone silhouettes, not
  VRM avatars, and the sample models are separately licensed. The valuable part
  is MToon, which is a `.gdshader` we can read.
- **Integration path:** none. Mine ramp/outline/rim math for
  `godot/shaders/toon_body.gdshader` and `scripts/render_ext/toon_material.gd`
  (W8). Hair/sash secondary motion is already covered by the WiggleBone lift in
  §A.5.
- **Risk:** adding a skinned-avatar pipeline and a native dependency we cannot
  build for web would trade a working procedural rig for a licensing surface.

### B.2 hiinaspace/liltoon-godot — REFERENCE ONLY

- **Snapshot:** 3★, MIT, `0.0.1` **alpha**, `compatibility_minimum=4.6`, last
  push **2026-05-27**. Author tested **4.6+ with the Vulkan Mobile renderer
  only**; front-cull parity is explicitly not implemented.
- **What it provides:** Unity lilToon `.mat` → Godot `ShaderMaterial` import plus
  lilToon-style shader variants (opaque/cutout/transparent, cull-off, rim,
  matcap, emission, HSV shift, texture scroll).
- **Why REFERENCE ONLY:** alpha, single author, one renderer path (we render GL
  Compatibility), and the import story assumes Unity materials — assets we
  cannot ship. Our toon look is already procedural and tested.
- **Integration path:** read only — outline width normalization, matcap fallback,
  emission masking for W8. Copy no files; a `compatibility_minimum=4.6` addon
  that has never seen GLES3 is not a boot dependency.
- **Risk:** low (nothing taken). Do not mistake "4.6+ declared" for "4.8
  verified"; it also cannot help with our shaders' mobile budget.

### B.3 ramokz/phantom-camera — REFERENCE ONLY (fallback ADOPT)

- **Snapshot:** 3.7k★, MIT, `v0.12.1.1` released **2026-12-02**, requires
  **Godot 4.4+**. The 4.8-beta1 editor-load failure (issue #694) was fixed in
  0.12 by removing `EditorInterface.restart_editor()`.
- **What it provides:** Cinemachine-style `PhantomCamera3D/2D` nodes — follow,
  look-at, damping, priority/weight blending between camera shots, reframe to
  fit multiple targets, dead zones, editor dock. Pure GDScript, no native code,
  so web/Android export is safe.
- **Why not ADOPT now:** W17 already ships a deterministic port —
  `scripts/camera/fight_camera.gd` (314 lines), `camera_modes.gd`,
  `cinematic_director.gd`, `shot_rig.gd` — advanced by one `tick_fight()` call
  per sim tick, with shake drawn from a derived `Rng` and asserted by
  `camera_test.gd`. PhantomCamera damps on frame `delta` and physics
  interpolation, so identical inputs would yield different camera paths at
  different frame rates and break those tests. It also registers a
  `PhantomCameraManager` autoload and an editor plugin, both orchestrator-owned.
- **Integration path:** keep the port. If a free-roam/spectator or replay camera
  is scheduled, adopt `addons/phantom_camera` (`version="0.12.1.1"`) behind a
  presentation-only adapter and leave `FightCamera` for combat framing.
- **Risk:** v0.12 breaking change `dead_zone_width/height` float→`Vector2`
  (scene values reset) only matters if we import; 62 open issues, actively
  maintained.

### B.4 effekseer/EffekseerForGodot4 — REJECT

- **Snapshot:** 133★, MIT runtime, plugin `1.80.7` released **2026-08-09**,
  GDExtension `compatibility_minimum=4.2`, binaries for windows/linux/macos/ios/
  android/web. Effects are authored in the external Effekseer tool.
- **What it provides:** `EffekseerEmitter3D` nodes that play `.efk`/`.efkefc`
  effect files, an importer, and a large authored-effect ecosystem.
- **Why REJECT:** (a) effects are **binary authored assets**, which conflicts
  with "generated assets reproducible via `tools/`" and with W8's code-driven,
  pooled, tick-emitted VFX (`vfx/layers.gd`, `particles.gd`, 24 shaders);
  (b) it adds native `.so`/`.wasm` per platform to a web+Android build and to
  headless CI; (c) evidence of drift: open 4.7 spotlight/shadow bug
  (2026-07-16), prebuilt Linux binary requiring glibc ≥ 2.38 (breaks older CI
  images), "sound files not working" open since 2025-02; (d) pooling/budget rules in W8 would have to be
  re-implemented around it anyway.
- **Integration path:** none. If a future cinematic needs flipbook effects,
  re-evaluate on a branch; do not add it to the shipped project.
- **Risk:** native ABI + authored-asset provenance, for no capability W8 lacks.

### B.5 limbonaut/limboai — REFERENCE ONLY (best-in-class, wrong fit)

- **Snapshot:** 3.2k★, MIT, `v1.9.0` released **2026-12-12** — this release
  **requires Godot 4.8** (`compatibility_minimum=@GODOT_CPP_API_VERSION@`).
  Ships editor builds, GDExtension with web wasm32 (threads + nothreads) and
  Android arm32/arm64/x86_64, plus export templates.
- **What it provides:** behavior trees + hierarchical state machines, a BT
  editor and runtime debugger, blackboards, `BTPlayer` with process/physics/
  manual update modes, and a large task library.
- **Why REFERENCE ONLY:** W9 already ships a 2,132-line deterministic port
  (`adaptive_ai.gd`, `habit_tracker.gd`, `move_knowledge.gd`, `profiles.gd`)
  whose behavior mirrors the TS profiles; `CONTRACTS.md` says port, do not
  redesign. Adopting LimboAI means a native ABI pinned to 4.8 (rebuild on every
  engine bump), an editor plugin, and forcing float task timers/agent deltas
  into the fixed 60 Hz tick. The transferable value is the architecture —
  composites, decorators, blackboard-scoped data — not the runtime.
- **Integration path:** none as a dependency. If AI authoring outgrows
  hand-written profiles (shared arena hazards, multi-phase bosses), evaluate
  `addons/limboai` with `BTPlayer` in manual mode ticked from `FixedStep`, seeded
  RNG injected through the blackboard.
- **Risk:** 4.8-only (no 4.7 fallback), 58 open issues; would be our first native
  gameplay dependency and the hardest to keep deterministic.

### B.6 Wesley-Source/versatile-mobile-joystick — REFERENCE ONLY

- **Snapshot:** 26★, MIT, `0.8`, last push **2025-10-15** (~14 months), Godot
  4.x, pure GDScript `Control` + `@tool` EditorPlugin (prints on load).
- **What it provides:** one virtual joystick with fixed or dynamic origin,
  dead-zone/visibility options, input-zone configuration, inspector tuning.
- **Why REFERENCE ONLY:** W15 already ships `input/touch_source.gd`,
  `input/touch_layout.gd` and `ui/touch_controls.gd` (334 lines) with a move
  stick plus four action buttons sampled into an immutable `InputFrame`. The
  plugin offers a single stick and no buttons, so it would either conflict with
  or duplicate the touch overlay, and it has no 4.7/4.8 testing.
- **Integration path:** none. Mine the dynamic-origin recentring + deadzone
  curve for `touch_controls.gd` if the stick feel needs tuning.
- **Risk:** stale addon with an editor plugin; multitouch fix is recent (2025-06)
  and unverified by us.

### B.7 GitLab widgitgaming/godot/resonate — ADAPT (SFX pool only)

- **Snapshot:** MIT (WidgitLabs; originally I.A. Jones & T. Strathearn), repo
  moved from `hugemenace/resonate`. Tag `2.4.1` (2026-01-14) but
  `addons/resonate/plugin.cfg` still says `version="2.4.0"`; last activity
  **2026-03-28** (an issue). 6★, Godot 4.3+.
- **What it provides:** `SoundManager` pools 1D/2D/3D `AudioStreamPlayer`s
  (16 per pool and 32 polyphony when project settings are absent), `SoundBank`
  nodes holding `SoundEventResource`s with variation lists, volume/pitch,
  auto 2D/3D detection, `play`, `play_varied`, `play_at_position`, `play_on_node`,
  `instance*`; `MusicManager` adds stemmed tracks and crossfades.
- **Why ADAPT, not ADOPT:** voice pooling, 3D falloff and polyphony caps are
  exactly the boilerplate W14 would hand-roll, and it is pure GDScript (safe for
  web/Android). But `MusicManager` assumes authored stems and does not fit
  procedural music, and `SoundManager._process()` housekeeping is frame-based —
  it may serve presentation only, never the sim.
- **Integration path:** see B.12.1. Vendor the sound pool; drop the music
  manager; rebuild `SoundEventResource`s at runtime from generated
  `AudioStreamWAV`s.
- **Risk:** 11 months since the last release, one open design issue (banks are
  Nodes, not Resources, so they are discovered at startup), demo audio under
  `audio/` is **not** covered by the MIT grant, no 4.8 claim. Time-box the
  spike; fall back to a ~80-line pooled player if headless import complains.

### B.8 Northforge-Interactive/adaptive-music-godot — REFERENCE ONLY

- **Snapshot:** 4★, MIT, `v0.1.1` released **2026-07-20** (`plugin.cfg` at HEAD
  still says `0.1.0`), "Godot 4.x". The repo root **is** the addon →
  `addons/adaptive_music/`.
- **What it provides:** tempo-locked vertical layer blending from a single
  `intensity` value (0..1), bar-quantised `transition_to()` section crossfades,
  and a `AdaptiveMusicPlayer` global class with a limiter warning.
- **Why REFERENCE ONLY:** it needs pre-rendered stems that share tempo, length
  and phase; our score is procedural (TS WebAudio port) and generated in-engine,
  so no stems exist. v0.1.x, one author, four stars, no tests.
- **Integration path:** none. Borrow the bar bookkeeping — bar length in ticks,
  pending transition applied on the bar boundary — for W14's music director,
  using integer ticks rather than `AudioStream` time.
- **Risk:** low; nothing taken.

### B.9 nathanhoad/godot_dialogue_manager — REFERENCE ONLY

- **Snapshot:** 4k★, MIT, `4.3.0`, requires **Godot 4.6+**; the "Update project
  to Godot 4.8" PR merged **2026-12-19**; very active.
- **What it provides:** a `.dialogue` DSL with conditions/mutations, an editor
  with syntax highlighting and error checking, translations, response balloons,
  and a runtime that needs an autoload.
- **Why REFERENCE ONLY:** the game has no branching dialogue. Challenge
  descriptions, intros and win quotes are static JSON strings already rendered
  by W10/W11 (`round_intro.gd`, roster/challenge data); a 4k★ editor plugin,
  autoload and `.dialogue` resources is a large surface for static text and a
  second text pipeline.
- **Integration path:** none now. If a story/tutorial script with variables and
  branches is scheduled, revisit (`addons/dialogue_manager`, version `4.3.0`)
  and keep it out of the sim.
- **Risk:** low; editor-plugin enablement and autoload are orchestrator-owned,
  which is another reason not to add it speculatively.

### B.10 FFmpeg 6.1.1 (installed) — ADOPT (tooling only)

- **Snapshot:** `ffmpeg 6.1.1-3ubuntu5`, built `--enable-gpl` (libx264,
  libx265), with libvpx/VP9, aac and libopus. Not a Godot addon; already used by
  `godot/tools_evidence/record_clip.sh` (`-c:v libx264 -preset fast -crf 20`)
  and `capture_frame.sh`.
- **Why ADOPT:** Godot's Movie Maker writes AVI/MJPEG; FFmpeg is the only step
  that produces reviewable MP4/WebM evidence, and it is already wired into W22.
- **Integration path:** see B.12.2. Keep it a system/CI tool, never a game
  dependency.
- **Risk:** the installed binary is **GPL-3.0-or-later** because of
  `--enable-gpl` + x264/x265 — CI/desktop tooling only, never shipped or linked
  into the product. 6.1.1 is a 2023 release: fine for H.264/VP9/Opus, but pin
  the version and note it in the evidence manifest.

### B.11 Cross-cutting flags

- **Verdicts:** 1 ADOPT (FFmpeg), 1 ADAPT (Resonate), 7 REFERENCE ONLY,
  1 REJECT (Effekseer).
- **4.8 is 11 days old.** Only LimboAI v1.9.0, Dialogue Manager (4.8 PR) and
  Phantom Camera (0.12 hotfix) explicitly addressed it. Everything else predates
  4.8; none of the pure-GDScript addons uses a removed 4.8 API as far as
  inspected, but none is tested on it either.
- **Native code is the real hazard.** Effekseer declares a 4.2 ABI floor and
  has not been rebuilt for 4.8; godot-vrm's spring bones ship no web/Android
  libraries; LimboAI is 4.8-only. Our matrix is web + Android + Linux, so a native addon must ship all
  three or it cannot be a dependency.
- **Editor plugins and autoloads collide with orchestrator ownership.**
  `project.godot` is orchestrator-owned; Resonate is the only ADAPT and needs
  exactly one autoload decision (B.12.1).
- **Determinism:** no addon may tick combat, AI or camera state. Phantom Camera,
  LimboAI and Resonate all advance on frame time and would break the fixed-step
  contracts if placed inside the sim loop.

### B.12 Integration notes — ADOPT / ADAPT

#### B.12.1 Resonate → W14 audio (`godot/scripts/audio/`)

- **Vendor:** `godot/addons/resonate/` from tag `2.4.1`, copying only the
  `addons/resonate/` subtree. Exclude `examples/`, `audio/`, `assets/` (demo
  audio has its own, non-MIT terms) and `.gitlab-ci.yml`.
- **`plugin.cfg` patch:** `addons/resonate/plugin.cfg` currently reads
  `version="2.4.0"` on `main` while the tag is `2.4.1`. Change that line to
  `version="2.4.1-sv1"` and add `compatibility_minimum="4.8"` (asset-library
  metadata only, not enforcement). Keep the upstream `LICENSE`; add an
  `ATTRIBUTION_GODOT.md` row (W21) with URL, tag and "version string patched".
- **Ownership:** `SoundManager` is a `Node`, not an autoload. The orchestrator
  wires `SvcSound="*res://addons/resonate/sound_manager/sound_manager.gd"` (or a
  `scenes/audio/audio_root.tscn` holding SoundManager + SoundBank nodes). W14
  must not edit `project.godot`.
- **Project settings:** `audio/manager/sound/pool_3D_size=24`,
  `audio/manager/sound/pool_1D_size=8`, `audio/manager/sound/max_polyphony=48`,
  `audio/manager/sound/bus="SFX"`; add `SFX`, `Music`, `UI` buses in a
  `default_bus_layout.tres` with a limiter on `Music`.
- **Data path:** W14 builds `SoundEventResource`s at runtime (`streams:
  Array[AudioStream]` accepts generated `AudioStreamWAV`), one per sim event
  (`hit`, `block`, `parry`, `ko`, whoosh, footstep), and calls
  `SvcSound.play_on_node_varied("combat", event_name, emitter, pitch, 0.0)`.
  Only presentation listeners on `SvcEvents` call it — never the arbiter, AI or
  abilities.
- **Drop `MusicManager`:** the procedural score stays W14-owned
  (`AudioStreamGenerator` or tool-baked WAVs from `tools_asset/`).
- **Verify:** headless boot has no missing-bank errors; web/Android/Linux export;
  match exit leaves zero `AudioStreamPlayer` nodes behind.

#### B.12.2 FFmpeg → W22 `tools_evidence/`

- **Pin and report:** record `ffmpeg -version` in
  `EVIDENCE_MANIFEST.md`; require ≥ 6.1 with libx264, libvpx, libopus.
- **MP4:** `-c:v libx264 -preset fast -crf 20 -pix_fmt yuv420p
  -movflags +faststart` plus `-vf "scale=trunc(iw/2)*2:trunc(ih/2)*2"` and
  `-r 60` to normalize CFR (Godot writes MJPEG AVI).
- **WebM for docs:** `-c:v libvpx-vp9 -b:v 0 -crf 32 -row-mt 1 -c:a libopus
  -b:a 96k`.
- **Audio gap:** `ffprobe` the captured AVI — Movie Maker output may be silent.
  If so, mux a separately captured WAV:
  `-i audio.wav -c:a aac -b:a 192k -shortest`.
- **Never ship it:** GPL build, tooling only; do not link it, do not add a
  runtime dependency, and keep it out of `export_presets.cfg`.

### B.13 Asset licensing verification (checked 2026-12-21)

| Source | Verified terms | Shippable here? | Conditions |
| --- | --- | --- | --- |
| **Quaternius** | **CC0 or QAL v1.0 per kit** (FAQ + kit pages; Universal Animation Library = CC0) | Yes | Per-kit license must be recorded; QAL permits commercial use without credit but forbids reselling the assets themselves — not every kit is CC0 |
| **Kenney** | **CC0** (support FAQ: all asset pages public domain, no attribution) | Yes | Attribution optional; do not use the Kenney logo as a mark |
| **Poly Haven** | **CC0** (license page: HDRIs, textures, models) | Yes | No attribution required; HDRIs are large — downsample for mobile |
| **ambientCG** | **CC0** (license/FAQ: "free for any purpose") | Yes | 4K PNGs are heavy; prefer 1K/2K JPG |
| **Mixamo** | **Adobe terms, not CC** — royalty-free use embedded in a project; no standalone redistribution/resale of animation or character assets | **No** | Excluded by `CONTRACTS.md` (MIT/Apache/CC0/CC-BY/OFL only) and by AGENTS "no unmodified Mixamo clips"; do not commit |
| **Freesound** | **Per sound: CC0, CC-BY 4.0, CC-BY-NC 4.0, Sampling+ (retired)** | CC0/CC-BY only | Attribution = author, sound title, URL, license, changes; NC/Sampling+ excluded (blocks a later commercial rebrand) |
| **OpenGameArt** | **Per asset** (site accepts CC0/CC-BY/CC-BY-SA/GPL/LGPL/OGA-BY) | CC0/CC-BY only | Read the "Copyright/Attribution Notice" field; skip NC, SA, GPL, OGA-BY |

- **CC0 and CC-BY are both shippable** in a non-commercial fan prototype. CC0
  needs no credit; CC-BY needs author + source URL + license + a note of
  modifications. Non-commercial status does **not** relax attribution.
- **Avoid NC everywhere.** It would fit today but blocks the original-name
  commercial rebrand that `AGENTS.md` requires before any public release.
- **Every row still needs an `ATTRIBUTION_GODOT.md` entry** (name, author,
  license, URL, modifications) — recorded even for CC0 so provenance is
  reproducible.
- **Asset licenses do not cover character names.** The fan-prototype trademark
  note in `AGENTS.md` is a separate risk from Quaternius/Kenney/CC0 art.

### B.14 Verdict counts and next actions

- **ADOPT 1** (FFmpeg), **ADAPT 1** (Resonate), **REFERENCE ONLY 7**
  (godot-vrm, liltoon-godot, Phantom Camera, LimboAI, versatile joystick,
  adaptive music, Dialogue Manager), **REJECT 1** (Effekseer).
- **Orchestrator:** decide the Resonate autoload + `default_bus_layout.tres`
  before W14 lands audio.
- **W14:** time-box the Resonate spike; generate `SoundEventResource`s at
  runtime; no `AudioStreamPlayer` outside the pool.
- **W22:** pin FFmpeg in the evidence manifest; document the GPL-tooling
  boundary.
- **W8:** mine MToon/lilToon math only; no addon import.
- **W17:** keep `FightCamera`; Phantom Camera stays the fallback for a future
  free-roam camera.
- **W21:** record per-kit Quaternius licenses (CC0 vs QAL) and every CC-BY
  attribution string.
