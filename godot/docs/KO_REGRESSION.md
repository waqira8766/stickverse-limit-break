# KO Regression — the invisibility defect (W46)

The single most important visual defect this rebuild must never ship with:
**a defeated fighter turns invisible.** This document is the contract for the
regression suite that guards it.

- Suite: `godot/tests/ko_visibility_test.gd` (exit 0 = no failures; skips are
  printed and counted, never silent)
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
   and discarded) and `spawnRagdoll()` returning `null`. Either way the rig
   was already hidden with nothing replacing it.
2. **Same-sim round reuse never restored visibility.** Round resets reuse the
   same fighter sim object (`reset_for_round`), so the per-bind
   `rig.root.visible = true` restore never ran between rounds. If a round-1
   KO hid the rig (ragdoll covered it), rounds 2–3 started with the rig
   still hidden and the ragdoll already disposed. Only a full rematch
   (fresh sims) restored it — the sneakiest variant, because round 1 looks
   fine.

## The corrected rule (what the suite enforces)

- The KO handler hides the rig **only** when a ragdoll actually spawned and
  is visible; physics-not-ready and spawn-returns-null both leave the rig
  visible in its final pose, shadow included.
- No write-only dummy ragdoll handles.
- Leaving the `ko` state (round reset on the **same** sim instance) restores
  `visible = true` before clearing the KO latch.
- Rematch (fresh instances) rebuilds fully visible.

## Test procedure — six layers

All in `tests/ko_visibility_test.gd` (`extends SceneTree`, pure logic +
scene-graph visibility flags, no raster):

1. **Contract tests (always runnable, both fighters/sides).** Stub rig
   Dictionary `{root, skeleton, meshes}` + a stub view implementing the
   documented rule. KO with no ragdoll → rig stays visible, no dummy handle;
   KO with ragdoll → rig hidden AND a visible ragdoll (exactly-one
   silhouette); leaving `ko` → visibility restored on the **same** instance
   id; rematch → fresh instances visible; spawner-returns-null path visible.
2. **Detector tests.** Replays both original defects (unconditional hide;
   missing round-reset restore) and asserts the suite flags them — proof the
   test has teeth.
3. **Real `FighterSim` integration.** Builds sims from
   `data/fighters/goku.json`/`vegeta.json`, forces KO through the real
   damage path (`receive_damage`), checks the `ko` state + `ko` event, and
   drives the view contract with the real `state` Dictionary — including the
   same-object `reset_for_round` transition (root cause 2). Real rigs from
   W6's `RigBuilder` when usable (stub fallback otherwise), including W6's
   own `set_visible`/`visible_rig` KO hook, and W18's real `Ragdoll.spawn`:
   spawn from the real skeleton (hides rig, ragdoll visible), spawn from a
   bone-deficient skeleton returns null → rig **stays visible** (the exact
   TS defect path), round reset restores.
4. **Real view integration.** Instantiates the landed view (probes
   `FighterView*`/`FighterVisual` classes + paths), builds its meshes, and
   forces KO without physics via the controller's no-ragdoll path: every
   `MeshInstance3D` must be `is_visible_in_tree()`; a real ragdoll spawn may
   hide it only then; `restore_visibility()` brings it back on the same
   instance.
5. **Real scene integration.** Instantiates the landed scene
   (`FightScene`), awaits one frame for its deferred `_ready`, calls
   `start_match({p1_id, p2_id})`, forces BOTH fighters KO through the
   battle's fighter dicts, drives the controller's fixed-step tick, and
   asserts: KO branch ran for both, both rigs stay visible (no ragdoll
   answering), the round-reset restore seam (`_restore_rigs`) re-shows a
   hidden rig on the same instance, and `rematch()` rebuilds both rigs
   visible.
6. **Roster sweep.** All 25 fighter ids from `data/fighters/*.json`
   (cross-checked against `roster_manifest.json`); each must build a rig
   (real `RigBuilder` when usable, else a JSON-palette stub) with
   `meshes.size() > 0` and every mesh visible in tree. Per-fighter
   PASS/SKIP/FAIL lines + `ROSTER_SWEEP pass/skip/fail` summary.

### Engine behavior the suite depends on (Godot 4.8)

- `Node3D.is_visible_in_tree()` reflects the node's **own** `visible` flag
  immediately, but descendants update **one frame later** after an ancestor
  hide. Same-tick assertions therefore target the node the KO hook actually
  hides; mesh flags are asserted in the visible direction, where they are
  immediate.
- A scene child's `_ready` (e.g. FightScene's, which builds MatchController)
  runs deferred after `add_child` from inside `SceneTree._initialize`; the
  suite awaits one `process_frame` before scene checks.
- Workers land code concurrently. Every real-class probe goes through
  `ClassDB.class_exists` + script paths + `can_instantiate()`, so a mid-edit
  parse error **skips** that section cleanly (counted + printed) instead of
  aborting the suite. When a real class is mid-edit the suite reports fewer
  checks and more skips — never false failures.

## Running it headless

```bash
/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64 \
  --headless --path godot -s tests/ko_visibility_test.gd
```

Output ends with:

```
ROSTER_SWEEP pass=25 skip=0 fail=0
RESULT: <passed>/<passed+failed> passed, <skipped> skipped
```

Verified runs:
- **2026-12-21 (final, all real classes landed): 115/115 passed, 0 skipped,
  ROSTER_SWEEP pass=25.** All six layers active: contract + detector, real
  FighterSim KO path, real RigBuilder rigs, real W18 `Ragdoll.spawn` (success,
  null-failure keeping the rig visible, round-reset restore), real
  FighterVisual view, real FightScene+MatchController scene contract, and the
  25-fighter roster sweep on real rigs.
- During the wave, while other workers' files were mid-edit, the suite
  degraded gracefully (e.g. 80/80 + 3 skips with RigBuilder mid-edit) —
  fewer checks and more skips, never false failures.

## Related defect found by this suite (resolved)

Constructing `FighterSim` from the shipped roster JSON emitted
`Invalid call. Nonexistent 'float' constructor` at
`scripts/fighters/fighter_sim.gd` (the `"lunge": {"vertical": null}` entries).
W4 has since guarded the `vertical` parse; current runs are clean.
