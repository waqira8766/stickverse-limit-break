# KO Regression — the invisibility defect (W46)

The single most important visual defect this rebuild must never ship with:
**a defeated fighter turns invisible.** This document is the contract for the
regression suite that guards it.

- Suite: `godot/tests/ko_visibility_test.gd`
- Original browser fix: commit `a38bff4` (`src/fighters/FighterView.ts`,
  `src/core/Game.ts`) — the authoritative behavior reference.
- Godot contract: `godot/CONTRACTS.md`, "KO/ragdoll rule".

## The invariant

> A defeated fighter is always visually represented by **exactly one of**:
> its rig, or a ragdoll.

At any instant, for any fighter in the `ko` state, a viewer at the fight camera
must see either the fighter's rig meshes or a live ragdoll node — never both,
never neither.

## Defect description

On KO the view hid `rig.root` unconditionally and delegated the silhouette to a
ragdoll callback. The defeated fighter's meshes, shadow and (with forms) aura
all disappeared. When the ragdoll never actually appeared, the fighter was
gone: no body on the ground, no shadow, nothing to camera-pan to. It survived
round transitions, so a KO in round 1 could leave a "ghost corner" for the
rest of the match.

## The two root causes

1. **Unconditional hide + silent spawn failure.** The view hid the rig
   before knowing whether a ragdoll had taken over. The spawner had two
   silent failure paths: physics not ready (a dummy no-op handle was pushed
   and discarded) and `spawn_ragdoll()` returning `null`. Either way the rig
   was already hidden with nothing replacing it.
2. **Same-sim round reuse never restored visibility.** Round resets reuse the
   same fighter sim object (`reset_for_round`), so the per-bind
   `rig.root.visible = true` restore never ran between rounds. If a round-1
   KO hid the rig (ragdoll covered it), rounds 2–3 started with the rig
   still hidden and the ragdoll already disposed. Only a full rematch
   (fresh sims) restored it — the sneakiest variant, because round 1 looks
   fine.

## The corrected rule (what "fixed" means here)

- The KO handler returns `true` **only** when a physical ragdoll actually took
  over the silhouette; the rig hides only then (`root.visible = not replaced`).
- Physics-not-ready and ragdoll-null both return `false` and push **no**
  dummy handle; the fighter stays visible in its final pose, shadow included.
- The shadow blob follows the rig (`shadow.visible == rig.root.visible`).
- Leaving the `ko` state (round reset on the **same** sim instance) restores
  `rig.root.visible = true` before clearing the KO latch.

## Test procedure

The suite has five layers, all in `tests/ko_visibility_test.gd`
(`extends SceneTree`, pure logic + scene-graph visibility flags, no raster):

1. **Contract tests (always runnable, both fighters/sides).** A stub rig
   Dictionary `{root: Node3D, skeleton: Skeleton3D, meshes: Array[MeshInstance3D]}`
   plus a stub view implementing the documented rule. Asserts: KO with no
   ragdoll → rig stays visible, no dummy handle; KO with ragdoll → rig hidden
   AND a visible ragdoll exists (exactly-one silhouette); leaving `ko` →
   visibility restored on the **same** instance id; rematch → fresh instances
   visible; the spawner-returns-null path stays visible.
2. **Detector tests.** Replays both original defects (unconditional hide;
   missing round-reset restore) and asserts the suite flags them — the test
   proves it has teeth.
3. **Real `FighterSim` integration.** Loads `scripts/fighters/fighter_sim.gd`
   by path (guarded), builds sims from `data/fighters/goku.json` /
   `vegeta.json`, forces KO through the real damage path
   (`receive_damage`), checks the `ko` state and `ko` event, then drives the
   documented view contract with the sim's real `state` Dictionary — including
   the same-object `reset_for_round` transition (root cause 2).
4. **Real view/scene/ragdoll integration (auto-activates).** Probes
   `ClassDB.class_exists` and script paths for the real view, scene and
   ragdoll classes (several name candidates, since owning workers choose
   names). When found: instantiate, force KO without physics, assert every
   `MeshInstance3D` in the rig `is_visible_in_tree()`, then spawn a ragdoll
   and assert rig hidden + ragdoll visible. Until the classes land, these
   assertions are **SKIP**ped (counted and printed, never silently dropped).
5. **Roster sweep.** All 25 fighter ids from `data/fighters/*.json` (cross-
   checked against `roster_manifest.json`); each must build a rig (real
   `RigBuilder` when W6 lands it, else a JSON-palette stub) with
   `meshes.size() > 0` and every mesh visible in tree. Per-fighter
   PASS/SKIP/FAIL lines + `ROSTER_SWEEP pass/skip/fail` summary.

Exit code is `0` when nothing fails; skips never fail the suite.

## Running it headless

```bash
/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64 \
  --headless --path godot -s tests/ko_visibility_test.gd
```

Expected output ends with:

```
ROSTER_SWEEP pass=25 skip=0 fail=0
RESULT: <passed>/<passed+failed> passed, <skipped> skipped
```

Current verified state (2026-12-21): **73/73 passed, 3 skipped** — the three
skips are the real `FighterView`/`FightScene` integration assertions, waiting
on the view/scene workers to land their classes.

## Known related defect (found by this suite, owned by W4)

Constructing `FighterSim` from the shipped roster JSON emits
`Invalid call. Nonexistent 'float' constructor` at
`scripts/fighters/fighter_sim.gd:647`: the exported moves contain
`"lunge": {"vertical": null}` and the parser calls `float(null)`, aborting
`_normalize_move` for those moves (goku n3/n4/n5/s1, vegeta n0–n5/s3). It does
not affect the KO assertions, but lunge normalization for those moves is
silently dropped. Suggested fix: guard `if lunge_in.get("vertical") != null:`
before the `float()` conversion.
