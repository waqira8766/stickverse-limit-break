# REVIEW — PRESENTATION DOMAIN (SUPERVISOR 2)

Reviewer: Supervisor 2 (rendering, rigs/models, animation, VFX, UI/UX, audio, assets, build/export, evidence).
Audit window: **2026-12-21 08:19–08:36 UTC.**

> **Churn caveat:** workers were committing throughout the audit. `scripts/vfx`,
> `scripts/fight/`, `scenes/fight/fight.tscn`, 100 portraits and 42 icons all
> landed mid-review. Findings below are timestamped facts, not claims about
> later states.

## 1. Gate results (real numbers, re-run by this reviewer)

| Gate | Result |
| --- | --- |
| `--headless --import` | rc=0, **0 error lines** (08:19 and again 08:32) |
| `tools_evidence/run_checks.sh` | **rc=1** (08:20 and again 08:35). Latest: `run_tests` 5/5 PASS, `roster_data` PASS, `mobile_test` 29/29 PASS; **FAIL**: `battle_test` (2 sections), `combat_data_test`, `fight_test` (MatchController won't compile), `ko_visibility_test` **109/110** (FAIL: real-view rig-hidden-only-after-ragdoll case) |
| `tools_build/build_linux.sh` | **OK** — `builds/linux/stickverse.x86_64` **79,694,568 bytes (76 MiB)**, boot_exit=0 |
| `tools_build/build_web.sh` | **OK** — bundle **45,811,503 bytes (44 MiB)** (wasm 32,012,415 / pck 3,908,256), served HTTP 200 |
| `tools_evidence/missing_refs.gd` | **15 missing refs**: all 8 UI screen `.tscn`s, `scenes/battle/battle.tscn` ×2, `render/rig_builder.gd` ×2, `data/stages.json`, `.cache/profile.json` |
| `tools_perf/run_perf.sh` | **Does not exist.** Measured manually via external probe (`RENDER_TOTAL_DRAW_CALLS_IN_FRAME`, xvfb/llvmpipe — fps not representative): **main scene 124 draw calls** at idle (over the ≤120 mobile budget with zero gameplay), training 36, fight scene unmeasurable (parse errors at probe time). Node count ~1,500–1,700 idle. |

## 2. Visual evidence (all real captures, in `godot/docs/evidence/`)

| File | Size | What it shows |
| --- | --- | --- |
| `main_1280x720.png` | 29,768 B | **98% flat default-gray clear color + debug label only.** `main.tscn` has **no camera** and no 3D content; UI falls back to placeholder |
| `main_clip.mp4` / `main_clip_sheet.png` | 90,374 B / 13,475 B (5.0 s h264/aac) | Same static gray frame; title screen errors out at boot: `WARNING: unknown screen: title` + `SCRIPT ERROR: 'enter' not on Control` |
| `training_1280x720.png` | 120,818 B | Flat dark-purple plane + **two untextured capsules** (blue/orange) + frame-data overlay text — gray-box |
| `training_clip.mp4` / `_sheet.png` | 43,630 B / 21,434 B (4.0 s) | Static gray-box; runtime `SCRIPT ERROR` at `training_scene.gd:186` (broken battle seam) |
| `fight_1280x720.png` | 131,627 B | Dark indigo arena fallback; pixel analysis: **2.7% saturated pixels, 90% of them red/orange in the top HUD band (median y=104)** — fighters low-contrast/illegible against background |
| `fight_clip.mp4` / `fight_clip_sheet.png` | 201,484 B / 55,361 B (5.0 s) | Same; MatchController parse-broken during capture (`Cannot infer type of 'paused'`, later `SHADOW_CASTING_MODE_OFF`, `sqrtf()`) |

## 3. Asset / license audit

- `docs/ATTRIBUTION_GODOT.md` exists with 2 third-party rows (Bebas Neue, Chakra Petch — **license text only, no TTF/woff2 binaries in `godot/assets/`; UI runs a SystemFont fallback**).
- 5 generated textures have provenance rows.
- **No rows for 100 `assets/portraits/*.png` or 42 `assets/icons/*` + atlas** — docs/PORTRAITS.md and ICONS.md claim procedural generation, but the attribution table (the enforced gate) has no entries for them.
- `assets/audio/` is **empty** — no ambience/SFX files at all.

## 4. Top 10 blocking presentation defects (ranked)

1. **Main scene renders nothing** — no camera in `main.tscn`; player-facing boot is a gray screen + debug label. Fight scene exists (08:30) but is **unreachable**: `main.gd` never wires `match_requested` → FightScene.
2. **MatchController fails to compile** at audit close (inferred-type error → cascading `SHADOW_CASTING_MODE_OFF`/`sqrtf()` errors); `fight_test` FAIL — the only playable scene cannot start reliably.
3. **All 8 UI screens missing** (`title/mode/select/stage/settings/results/progression/pause.tscn`) → title boots to placeholder + script error; menu→battle flow impossible.
4. **KO-class visibility bug live**: `ko_visibility_test` 109/110, failing exactly "rig hidden only after ragdoll spawn, ragdoll visible" on the real view. FighterVisual.gd documents the right contract; enforcement fails.
5. **No RigBuilder** — SkeletonFactory/BodyMesh/HairMesh/NarutoStyle/OnePieceStyle landed as orphaned libraries (zero consumers outside `scripts/render`). Silhouette quality is therefore **unverifiable in-engine**.
6. **All 100 portraits are placeholder renders** (capsule torso + sphere head + box spikes) — the generic-humanoid risk is confirmed, not hypothetical. Distinct anime silhouettes do not exist yet.
7. **No arena module** (`scripts/arenas` absent, `CelestialArena` class never registered): every scene falls back to a flat dark plane. No sky, cloud sea, destructibles, lantern pillars.
8. **No audio module** (`scripts/audio` absent, `assets/audio/` empty): the game is completely silent; fight scene logs SFX events instead of playing them.
9. **124 draw calls at the idle title placeholder** — already over the ≤120 mobile budget before fighters, VFX, arena, or HUD gameplay layers exist.
10. **Fight frame fails the anime look**: 2.7% saturated pixels, no visible rim/bloom/toon contrast in captures; `toon_body.gdshader` exists but nothing confirms it is applied to visible fighters.

**Nonblocking polish:** `duplicate()` Dictionary churn in per-tick call paths (`match_controller.gd:991`); debug label pulses forever in `_process`; evidence `.import` files regenerate inside `docs/evidence/` (cleaned this pass); EVIDENCE_MANIFEST.md still points at `/tmp/opencode/w22_*` placeholders.

## 5. Verdict

**This is a scaffold, not a shipped-quality anime fighter — and as of this audit it does not yet look like a game.** The engineering discipline is real: import is clean, both exports build and boot, the mobile suite passes 29/29, and presentation libraries (toon shader, lighting rig, VFX pool, HUD, portraits, icons) are arriving at a fast cadence with correct contracts documented. But on screen, today, the player sees a gray clear color, a broken title screen, gray-box capsules on a flat plane, and a fight scene that cannot reliably start. Zero distinct anime silhouettes are verifiable in-engine, the game is silent, and the KO visibility contract — the exact bug class this rebuild was meant to prevent — has a live failing test. Wire the fight scene into the boot path, fix MatchController, deliver the 8 UI screens and the RigBuilder consumer, and this review should be repeated; the foundation suggests it can pass, but passing evidence does not exist yet.
